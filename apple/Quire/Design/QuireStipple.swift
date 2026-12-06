//
//  QuireStipple.swift
//  Quire
//
//  Stipple's own pieces (app only; the widget never draws them): the reader's
//  details row and the dithered picture band at the head of an entry, with
//  the few dots that drift over it.
//
//  The band is made from the entry's first picture: its grey levels, stretched
//  to the full range, re-thresholded against the 8×8 Bayer matrix on a grid of
//  `dither_dot`-point cells, so it is always crisp dots in `band_ink` on
//  `band`. By day the dots are the picture's darks; at night they are its
//  lights (cream dots on dark slate). The foot (`band_fade`) and the edges thin
//  into the page. Made off the main thread and kept per picture, theme and size.
//

#if os(iOS)

import SwiftUI
import UIKit
import ImageIO

// MARK: - Details row

/// Date │ Time │ Words │ Status, one line under the title (it replaces the
/// date line). Date and Time change the date and time, as the line did.
struct QDetailsRow: View {
    @Environment(\.quire) private var q
    let entry: Entry
    let isDraft: Bool
    var onRetime: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) { cells }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 0) { date; divider; time }
                HStack(alignment: .firstTextBaseline, spacing: 0) { words; divider; status }
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var cells: some View {
        date; divider; time; divider; words; divider; status
    }

    private var date: some View {
        Button(action: onRetime) { cell("Date", QDate.fullDay(entry.date), tappable: true) }
            .buttonStyle(.plain)
            .accessibilityHint("Changes the date and time")
    }
    private var time: some View {
        Button(action: onRetime) { cell("Time", QDate.time(entry.ts), tappable: true) }
            .buttonStyle(.plain)
            .accessibilityHint("Changes the date and time")
    }
    private var words: some View { cell("Words", "\(entry.wordCount)") }
    private var status: some View { cell("Status", isDraft ? "Draft" : "Filed") }

    private var divider: some View {
        Rectangle().fill(q.lineColor).frame(width: 1, height: 14)
            .padding(.horizontal, 7)
            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 3 }
            .accessibilityHidden(true)
    }

    private func cell(_ label: String, _ value: String, tappable: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(q.ui(11)).foregroundStyle(q.mutedColor)
            // Figures in Plex Mono, as Quire sets times and counts.
            Text(value).font(label == "Status" ? q.ui(12.5) : q.mono(12)).foregroundStyle(q.inkColor)
                .underline(tappable, pattern: .dot, color: q.lineColor)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minHeight: 32)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The band

/// A dithered picture and where its lights are, for the drift.
final class StippleBandImage {
    let mask: CGImage
    /// Grid cells (x, y) among the picture's brightest, where drift starts.
    let seeds: [CGPoint]
    let columns: Int, rows: Int
    init(mask: CGImage, seeds: [CGPoint], columns: Int, rows: Int) {
        self.mask = mask; self.seeds = seeds; self.columns = columns; self.rows = rows
    }
}

enum StippleDither {
    private static let cache: NSCache<NSString, StippleBandImage> = {
        let c = NSCache<NSString, StippleBandImage>()
        c.countLimit = 40
        return c
    }()

    static func key(_ url: URL, dark: Bool, columns: Int, rows: Int, fade: CGFloat) -> NSString {
        "\(url.path)#\(dark ? "n" : "d")#\(columns)x\(rows)#\(fade)" as NSString
    }

    static func cached(_ url: URL, dark: Bool, columns: Int, rows: Int, fade: CGFloat) -> StippleBandImage? {
        cache.object(forKey: key(url, dark: dark, columns: columns, rows: rows, fade: fade))
    }

    /// The picture at `url` dithered onto `columns` × `rows` cells. Nil when it
    /// won't decode.
    static func make(_ url: URL, dark: Bool, columns: Int, rows: Int, fade: CGFloat) -> StippleBandImage? {
        let k = key(url, dark: dark, columns: columns, rows: rows, fade: fade)
        if let hit = cache.object(forKey: k) { return hit }
        guard columns > 0, rows > 0, let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(columns, rows) * 3,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              let grey = luminance(cg, columns: columns, rows: rows) else { return nil }
        let result = dither(grey, columns: columns, rows: rows, dark: dark, fade: fade)
        cache.setObject(result, forKey: k)
        return result
    }

    /// The picture's grey levels, 0 (black) to 1, filling `columns` × `rows`
    /// (cropped to fill, centred).
    static func luminance(_ cg: CGImage, columns: Int, rows: Int) -> [Double]? {
        guard let ctx = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: columns, height: rows))
        ctx.interpolationQuality = .high
        let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
        let scale = max(CGFloat(columns) / iw, CGFloat(rows) / ih)
        let w = iw * scale, h = ih * scale
        ctx.draw(cg, in: CGRect(x: (CGFloat(columns) - w) / 2, y: (CGFloat(rows) - h) / 2, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: columns * rows)
        // Row 0 of the bitmap is the top of the picture.
        return (0..<(columns * rows)).map { Double(bytes[$0]) / 255 }
    }

    /// Grey levels to dots: stretched between the 2nd and 98th percentiles, the
    /// darks (day) or the lights (night) as ink, thinned at the foot and the
    /// edges, then thresholded on Bayer 8×8.
    static func dither(_ grey: [Double], columns: Int, rows: Int, dark: Bool, fade: CGFloat) -> StippleBandImage {
        let sorted = grey.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.02)], hi = sorted[Int(Double(sorted.count - 1) * 0.98)]
        let span = max(0.05, hi - lo)
        var coverage = [UInt8](repeating: 0, count: columns * rows)
        var lights: [(Double, Int)] = []
        for y in 0..<rows {
            let fy = (Double(y) + 0.5) / Double(rows)
            let foot = fade > 0 ? min(1, max(0, (1 - fy) / Double(fade))) : 1
            for x in 0..<columns {
                let fx = (Double(x) + 0.5) / Double(columns)
                let side = min(1, min(fx, 1 - fx) / 0.06)
                let v = min(1, max(0, (grey[y * columns + x] - lo) / span))
                let tone = (dark ? v : 1 - v) * foot * side
                if tone > Double(QDither.threshold(x, y)) { coverage[y * columns + x] = 255 }
                if fy < 0.8 { lights.append((v, y * columns + x)) }
            }
        }
        // A dozen starting points among the brightest cells, spread out.
        let bright = lights.sorted { $0.0 > $1.0 }.prefix(max(12, lights.count / 40))
        var seeds: [CGPoint] = []
        for (_, i) in bright where seeds.count < 12 {
            let p = CGPoint(x: i % columns, y: i / columns)
            if seeds.allSatisfy({ abs($0.x - p.x) + abs($0.y - p.y) > 4 }) { seeds.append(p) }
        }
        return StippleBandImage(mask: QDither.mask(coverage, width: columns, height: rows), seeds: seeds,
                                columns: columns, rows: rows)
    }
}

/// The band: the full width of the column, `band_h` of it tall.
struct QStippleBand: View {
    @Environment(\.quire) private var q
    let url: URL
    /// The picture's own size, centred on a band the full width (the monitor);
    /// nil fills the width at `band_h`.
    var imageSize: CGSize? = nil
    /// The dot, in points (the monitor scales it up with its type).
    var dot: CGFloat? = nil
    @State private var image: StippleBandImage?
    @State private var measured: CGFloat = 0

    private var width: CGFloat { imageSize?.width ?? measured }

    var body: some View {
        let ratio = q.bandH ?? 0.56
        frame
            .background { background }
            .overlay {
                if let image {
                    ZStack {
                        Image(decorative: image.mask, scale: 1)
                            .renderingMode(.template).interpolation(.none).resizable()
                            .foregroundStyle(q.bandInkColor)
                        QStippleDrift(seeds: image.seeds, columns: image.columns, rows: image.rows, rising: q.dark)
                    }
                    .frame(width: imageSize?.width, height: imageSize?.height)
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                // Night: the dark band runs into the page rather than stopping.
                if q.dark {
                    LinearGradient(colors: [q.pageColor.opacity(0), q.pageColor], startPoint: .top, endPoint: .bottom)
                        .frame(height: (imageSize?.height ?? measured * ratio) * 0.2)
                }
            }
            .clipped()
            .task(id: TaskKey(url: url, dark: q.dark, width: Int(width), fade: q.bandFade ?? 0.3, dot: dotSize)) {
                await load()
            }
            .accessibilityElement()
            .accessibilityLabel("The entry's first picture, in dots")
            .accessibilityAddTraits(.isImage)
    }

    @ViewBuilder private var frame: some View {
        if let imageSize {
            Color.clear.frame(maxWidth: .infinity).frame(height: imageSize.height)
        } else {
            Color.clear
                .aspectRatio(1 / (q.bandH ?? 0.56), contentMode: .fit)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measured = $0 }
        }
    }

    private var dotSize: CGFloat { dot ?? q.ditherDot ?? 2 }

    private struct TaskKey: Equatable { let url: URL; let dark: Bool; let width: Int; let fade: CGFloat; let dot: CGFloat }

    @ViewBuilder private var background: some View {
        if q.dark {
            LinearGradient(stops: [.init(color: q.bandColor, location: 0), .init(color: q.bandColor, location: 0.7),
                                   .init(color: q.pageColor, location: 1)], startPoint: .top, endPoint: .bottom)
        } else {
            q.bandColor
        }
    }

    private func load() async {
        guard width > 0 else { return }
        let dot = dotSize
        let columns = Int((width / dot).rounded(.down))
        let rows = Int(((imageSize?.height ?? width * (q.bandH ?? 0.56)) / dot).rounded(.down))
        let dark = q.dark, fade = q.bandFade ?? 0.3, url = url
        if let hit = StippleDither.cached(url, dark: dark, columns: columns, rows: rows, fade: fade) {
            image = hit
            return
        }
        let made = await Task.detached(priority: .userInitiated) {
            StippleDither.make(url, dark: dark, columns: columns, rows: rows, fade: fade)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.4)) { image = made }
    }
}

/// A dozen dots that leave the picture's bright spots, snapped to the band's
/// grid and moved in steps, ten a second: sparks rise at night, mist drifts by
/// day. Still under Reduce Motion, Low Power or `motion: "none"`.
struct QStippleDrift: View {
    @Environment(\.quire) private var q
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let seeds: [CGPoint]
    let columns: Int
    let rows: Int
    let rising: Bool
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var start = Date()

    static let stepsPerSecond = 10.0

    private var moving: Bool { q.motion == "drift" && !reduceMotion && !lowPower && !seeds.isEmpty }

    var body: some View {
        Group {
            if moving {
                TimelineView(.periodic(from: start, by: 1 / Self.stepsPerSecond)) { context in
                    Canvas { ctx, size in
                        let cell = size.width / CGFloat(max(1, columns))
                        let t = context.date.timeIntervalSince(start)
                        for (i, seed) in seeds.enumerated() {
                            guard let (dx, dy, alpha) = Self.offset(i, t: t, rising: rising) else { continue }
                            let x = (seed.x + dx).rounded(), y = (seed.y + dy).rounded()
                            guard x >= 0, y >= 0, x < CGFloat(columns), y < CGFloat(rows) else { continue }
                            ctx.fill(Path(CGRect(x: x * cell, y: y * cell, width: cell, height: cell)),
                                     with: .color(q.bandInkColor.opacity(alpha)))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    /// Where particle `i` is `t` seconds in, in grid cells from its seed, and how
    /// visible: each runs its own loop (3.6 s rising, 6 s drifting), staggered.
    static func offset(_ i: Int, t: TimeInterval, rising: Bool) -> (CGFloat, CGFloat, Double)? {
        let life = rising ? 3.6 : 6.0
        let phase = (t + Double(i) * life / 12).truncatingRemainder(dividingBy: life) / life
        // Snapped to whole steps, so it moves like the dots it is made of.
        let steps = rising ? 18.0 : 30.0
        let p = (phase * steps).rounded(.down) / steps
        let alpha = p < 0.15 ? p / 0.15 : p > 0.8 ? max(0, (1 - p) / 0.2) : 1
        if rising {
            return (CGFloat(p * 3 + sin(Double(i) * 1.7) * p * 2), CGFloat(-p * 30), alpha)
        }
        return (CGFloat(p * 20), CGFloat(-p * 2), alpha)
    }
}

#endif

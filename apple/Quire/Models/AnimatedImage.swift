//
//  AnimatedImage.swift
//  Quire
//
//  Animated GIFs (and animated PNGs) in an entry: telling one from a still,
//  decoding its frames at the size the page shows them, and working out which
//  frame is up at a given moment. ImageIO only, the same on iOS and macOS, and
//  no UI, so the hostless tests compile it. The view that plays the frames is
//  Views/AnimatedImageView.swift.
//
//  `UIImage(data:)` and `Image(uiImage:)` show a GIF's first frame only, which
//  is why entry images went still: a GIF was always stored byte for byte (the
//  Data Saver never re-encodes one), it just wasn't played.
//

import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

/// An animation's frames, decoded and ready to draw, with how long each stays up.
struct AnimatedFrames: @unchecked Sendable {   // CGImage is immutable
    let frames: [CGImage]
    /// Seconds each frame stays up, one per frame.
    let delays: [TimeInterval]
    /// Times the animation plays through; 0 is for ever.
    let loopCount: Int

    /// One pass through every frame, in seconds.
    var duration: TimeInterval { delays.reduce(0, +) }

    /// How often the page needs redrawing: the shortest frame.
    var shortestDelay: TimeInterval { delays.min() ?? AnimatedImage.defaultDelay }

    /// Played through all its loops by `elapsed` seconds in. Never, for one that loops for ever.
    func isFinished(at elapsed: TimeInterval) -> Bool {
        loopCount > 0 && duration > 0 && elapsed >= duration * Double(loopCount)
    }

    /// The frame showing `elapsed` seconds after it started. Once a finite
    /// animation has played out it rests on its last frame, as a browser does.
    func frameIndex(at elapsed: TimeInterval) -> Int {
        guard frames.count > 1, duration > 0 else { return 0 }
        if isFinished(at: elapsed) { return frames.count - 1 }
        var t = max(0, elapsed).truncatingRemainder(dividingBy: duration)
        for (i, d) in delays.enumerated() {
            if t < d { return i }
            t -= d
        }
        return frames.count - 1
    }
}

enum AnimatedImage {
    /// What a frame with no delay, or a too-short one, is shown for. Browsers
    /// treat 10 ms or less as 100 ms (a GIF saying 0 means "as fast as you
    /// like", which in practice is far too fast).
    static let defaultDelay: TimeInterval = 0.1
    static let shortestAllowedDelay: TimeInterval = 0.011

    /// Decoded frames may take this much memory, all frames together. A big or
    /// long GIF is decoded smaller to fit, rather than at the screen's size.
    static let defaultByteBudget = 48 * 1024 * 1024

    /// GIF's own signature, whatever the file is called.
    static func isGIF(_ data: Data) -> Bool {
        data.count >= 6 && (data.prefix(6) == Data("GIF89a".utf8) || data.prefix(6) == Data("GIF87a".utf8))
    }

    /// More than one frame in a GIF or PNG: something to play. A one-frame GIF,
    /// a multi-page TIFF or a HEIC burst stays a still.
    static func isAnimated(_ source: CGImageSource) -> Bool {
        guard CGImageSourceGetCount(source) > 1, let type = CGImageSourceGetType(source) as String?,
              let ut = UTType(type) else { return false }
        return ut.conforms(to: .gif) || ut.conforms(to: .png)
    }

    static func isAnimated(url: URL) -> Bool {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return isAnimated(src)
    }

    static func isAnimated(data: Data) -> Bool {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return isAnimated(src)
    }

    /// One frame's delay from its ImageIO properties: the unclamped figure
    /// when the file has one, too-short delays raised to `defaultDelay`.
    static func delay(frameProperties props: [CFString: Any]) -> TimeInterval {
        let dict = (props[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            ?? (props[kCGImagePropertyPNGDictionary] as? [CFString: Any]) ?? [:]
        let raw = (dict[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (dict[kCGImagePropertyAPNGUnclampedDelayTime] as? Double)
            ?? (dict[kCGImagePropertyGIFDelayTime] as? Double)
            ?? (dict[kCGImagePropertyAPNGDelayTime] as? Double)
            ?? 0
        return raw < shortestAllowedDelay ? defaultDelay : raw
    }

    /// Plays through from the file's own properties. A GIF with no loop count
    /// (no NETSCAPE block) plays once, as browsers play it; 0 is for ever.
    static func loopCount(sourceProperties props: [CFString: Any]) -> Int {
        if let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            return max(0, gif[kCGImagePropertyGIFLoopCount] as? Int ?? 1)
        }
        if let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any] {
            return max(0, png[kCGImagePropertyAPNGLoopCount] as? Int ?? 0)
        }
        return 0
    }

    /// The longest edge, in pixels, to decode `frameCount` frames of a
    /// `width` × `height` image at: no bigger than `maxPixel` (the page) or the
    /// image itself, and smaller still when every frame at that size would
    /// overrun `byteBudget`.
    static func decodeEdge(width: Int, height: Int, frameCount: Int, maxPixel: Int,
                           byteBudget: Int = defaultByteBudget) -> Int {
        let long = max(width, height), short = max(1, min(width, height))
        guard long > 0, frameCount > 0 else { return 0 }
        var edge = min(long, max(1, maxPixel))
        let scaledShort = Double(short) * Double(edge) / Double(long)
        let bytes = Double(edge) * scaledShort * 4 * Double(frameCount)
        if bytes > Double(byteBudget) {
            edge = max(1, Int(Double(edge) * (Double(byteBudget) / bytes).squareRoot()))
        }
        return edge
    }

    /// Every frame, decoded no larger than `maxPixel` on the longest edge (and
    /// smaller if the whole animation would overrun `byteBudget`). Nil for a
    /// still or something that won't decode — callers show it as a still.
    static func decode(url: URL, maxPixel: Int, byteBudget: Int = defaultByteBudget) -> AnimatedFrames? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return decode(src, maxPixel: maxPixel, byteBudget: byteBudget)
    }

    static func decode(data: Data, maxPixel: Int, byteBudget: Int = defaultByteBudget) -> AnimatedFrames? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return decode(src, maxPixel: maxPixel, byteBudget: byteBudget)
    }

    static func decode(_ src: CGImageSource, maxPixel: Int, byteBudget: Int = defaultByteBudget) -> AnimatedFrames? {
        guard isAnimated(src) else { return nil }
        let count = CGImageSourceGetCount(src)
        let first = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let width = first[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = first[kCGImagePropertyPixelHeight] as? Int ?? 0
        let edge = decodeEdge(width: width, height: height, frameCount: count,
                              maxPixel: maxPixel, byteBudget: byteBudget)
        guard edge > 0 else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        var frames: [CGImage] = [], delays: [TimeInterval] = []
        frames.reserveCapacity(count); delays.reserveCapacity(count)
        for i in 0..<count {
            // A frame that won't decode is skipped rather than failing the lot.
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, i, opts as CFDictionary) else { continue }
            frames.append(cg)
            let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any] ?? [:]
            delays.append(delay(frameProperties: props))
        }
        guard !frames.isEmpty else { return nil }
        let container = CGImageSourceCopyProperties(src, nil) as? [CFString: Any] ?? [:]
        return AnimatedFrames(frames: frames, delays: delays, loopCount: loopCount(sourceProperties: container))
    }
}

/// Which of the clipboard's image types a paste should keep. The types are
/// the ones the copying app declared, in its own order of preference (not
/// the conversions iOS offers on top), so a PNG stays a PNG and a photo isn't
/// blown up into one. A GIF wins whenever it is there: it is the only one
/// that keeps the animation.
enum PastedImageType {
    /// Image types a paste can store as they are.
    static let storable: [UTType] = [.gif, .png, .jpeg, .heic, .heif, .webP, .tiff, .bmp]

    static func best(of declared: [String]) -> UTType? {
        let types = declared.compactMap(UTType.init)
        if types.contains(where: { $0.conforms(to: .gif) }) { return .gif }
        for type in types {
            if let match = storable.first(where: { type.conforms(to: $0) }) { return match }
        }
        return nil
    }
}

/// "Ink only" images: two-colour pictures exported (by BestShot) as ink on a
/// fully transparent paper, an alpha mask, to be drawn in the theme's own ink
/// so they swap with light and dark. Marked in the file itself, so the mark
/// travels with it: a PNG `tEXt` chunk `quire-ink` = `1`, a GIF comment
/// holding `quire-ink=1`, or failing both a name ending `.ink.png` / `.ink.gif`.
/// These files are never re-encoded (that would strip the mark): stored and
/// exported byte for byte.
enum InkImage {
    static let keyword = "quire-ink"
    static let gifComment = "quire-ink=1"

    /// The `.ink.png` / `.ink.gif` name, whatever the case.
    static func hasInkSuffix(_ name: String) -> Bool {
        let lower = (name as NSString).lastPathComponent.lowercased()
        return lower.hasSuffix(".ink.png") || lower.hasSuffix(".ink.gif")
    }

    /// Marked as ink only, by its bytes or (`name`) its file name.
    static func isInkOnly(data: Data, name: String? = nil) -> Bool {
        if let name, hasInkSuffix(name) { return true }
        return pngHasMarker(data) || gifHasMarker(data)
    }

    /// The file at `url`, read mapped (a GIF's comment can sit after its frames).
    static func isInkOnly(url: URL) -> Bool {
        if hasInkSuffix(url.lastPathComponent) { return true }
        let ext = url.pathExtension.lowercased()
        guard ext == "png" || ext == "gif" || ext == "apng",
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return false }
        return isInkOnly(data: data)
    }

    private static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    /// Walks the PNG's chunks for `tEXt` `quire-ink\0 1`. ImageIO's PNG
    /// dictionary doesn't reliably hand back custom text keywords, so the
    /// chunks are read directly; the walk stops at IEND or a broken length.
    static func pngHasMarker(_ data: Data) -> Bool {
        guard data.count > 8, data.prefix(8) == pngSignature else { return false }
        let bytes = [UInt8](data)
        var i = 8
        while i + 8 <= bytes.count {
            let len = Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            let type = String(bytes: bytes[(i + 4)..<(i + 8)], encoding: .ascii) ?? ""
            let start = i + 8, end = start + len
            guard len >= 0, end + 4 <= bytes.count else { return false }
            if type == "tEXt" {
                let body = bytes[start..<end]
                if let nul = body.firstIndex(of: 0) {
                    let key = String(bytes: body[body.startIndex..<nul], encoding: .isoLatin1)
                    let value = String(bytes: body[(nul + 1)..<body.endIndex], encoding: .isoLatin1)?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if key == keyword, value == "1" { return true }
                }
            }
            if type == "IEND" { return false }
            i = end + 4   // past the CRC
        }
        return false
    }

    /// Looks through the GIF's comment extensions (0x21 0xFE, then sub-blocks)
    /// for `quire-ink=1`.
    static func gifHasMarker(_ data: Data) -> Bool {
        guard AnimatedImage.isGIF(data) else { return false }
        let bytes = [UInt8](data)
        let needle = Array(gifComment.utf8)
        var i = 6
        while i + 1 < bytes.count {
            if bytes[i] == 0x21 && bytes[i + 1] == 0xFE {
                var j = i + 2, text: [UInt8] = []
                while j < bytes.count {
                    let n = Int(bytes[j])
                    if n == 0 { break }
                    guard j + 1 + n <= bytes.count else { break }
                    text += bytes[(j + 1)..<(j + 1 + n)]
                    j += 1 + n
                }
                if text.count >= needle.count,
                   (0...(text.count - needle.count)).contains(where: { Array(text[$0..<($0 + needle.count)]) == needle }) {
                    return true
                }
                i = j + 1
            } else {
                i += 1
            }
        }
        return false
    }
}

/// Whether an asset animates and whether it is ink only, worked out once per
/// file and remembered: views ask while drawing. Assets are named once and
/// never rewritten in another format, so the path is the key.
enum MediaTraits {
    struct Traits: Equatable { var animated: Bool; var ink: Bool }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Traits] = [:]

    static func of(_ url: URL) -> Traits {
        lock.lock(); let hit = known[url.path]; lock.unlock()
        if let hit { return hit }
        let traits = Traits(animated: AnimatedImage.isAnimated(url: url), ink: InkImage.isInkOnly(url: url))
        // Only a file that is there is remembered: a missing one may yet arrive (iCloud).
        if FileManager.default.fileExists(atPath: url.path) {
            lock.lock(); known[url.path] = traits; lock.unlock()
        }
        return traits
    }
}

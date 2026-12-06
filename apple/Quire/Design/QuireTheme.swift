//
//  QuireTheme.swift
//  Quire
//
//  Quire's look, set like a book: rules and margins instead of boxes. The
//  colours come from the repo's one themes.json (shared with the Linux app and
//  the terminal); the type is Newsreader for anything that reads as writing,
//  IBM Plex Sans for the apparatus around it, Plex Mono for times and counts.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// One look from themes.json. Tokens carry the Linux CSS's names.
struct QuireTheme: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let dark: Bool
    let page: String
    let ground: String
    let chrome: String
    let card: String
    let ink: String
    let muted: String
    let faint: String
    let line: String
    let line2: String
    let accent: String
    let accentSoft: String
    let accentInk: String
    let onAccent: String
    let headWeight: Double
    let ruleH: CGFloat
    /// Only the Marathon family uses these: a fill colour, the text on it, and a warning colour.
    let signal: String?
    let onSignal: String?
    let flag: String?
    /// The family the writing is set in ("Newsreader", "DM Mono", "Inter").
    var writingFont: String? = nil
    /// The headings' family when it isn't the writing's: "Zilla Slab" (Press), "Inter" (Stipple).
    var displayFont: String? = nil
    /// Press: the paper ("fibre") laid over the page, multiplied (light) or
    /// screened (dark) at `textureOpacity`.
    var texture: String? = nil
    var textureOpacity: Double? = nil
    /// Press: the dot screen. A `dotPitch` cell with a dot at each corner and the
    /// centre (a 45° screen); `dotS`/`dotM`/`dotL` are diameters in points.
    var dotPitch: CGFloat? = nil
    var dotAngle: Double? = nil
    var dotS: CGFloat? = nil
    var dotM: CGFloat? = nil
    var dotL: CGFloat? = nil
    var inkPhotos: String? = nil
    /// Stipple: the dithered picture band at the head of an entry. `band` behind,
    /// dots in `bandInk`; `ditherDot` points a dot; `bandH` the band's height as a
    /// share of the column's width; `bandFade` the share at its foot that thins
    /// into the page; `motion` "drift" or "none".
    var band: String? = nil
    var bandInk: String? = nil
    var dither: String? = nil
    var ditherDot: CGFloat? = nil
    var bandH: CGFloat? = nil
    var bandFade: CGFloat? = nil
    var motion: String? = nil
    /// The monitor's layout: "broadsheet" (Press), "columns" (Stipple), else the usual desk.
    var desk: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, dark, page, ground, chrome, card, ink, muted, faint, line, line2, accent
        case accentSoft = "accent_soft", accentInk = "accent_ink", onAccent = "on_accent"
        case headWeight = "head_weight", ruleH = "rule_h"
        case signal, onSignal = "on_signal", flag
        case writingFont = "writing_font", displayFont = "display_font"
        case texture, textureOpacity = "texture_opacity"
        case dotPitch = "dot_pitch", dotAngle = "dot_angle", dotS = "dot_s", dotM = "dot_m", dotL = "dot_l"
        case inkPhotos = "ink_photos"
        case band, bandInk = "band_ink", dither, ditherDot = "dither_dot", bandH = "band_h", bandFade = "band_fade", motion, desk
    }

    static let storageKey = "quireTheme"
    /// "auto" follows the system appearance: the chosen light look by day and
    /// the chosen dark one by night (Almanac and Cinema until chosen).
    static let auto = "auto"
    /// Auto's two looks. They live in the App Group, not the app's own
    /// defaults, so the widgets and the Live Activity resolve "auto" (the id
    /// `QuireSnapshot` carries) to the same pair.
    static let autoLightKey = "quireAutoLight"
    static let autoDarkKey = "quireAutoDark"
    static let defaultAutoLight = "almanac"
    static let defaultAutoDark = "cinema"
    static let sharedDefaults: UserDefaults = UserDefaults(suiteName: QuireSnapshot.suiteName) ?? .standard

    /// The look auto uses by day (`dark` false) or by night: the one chosen, if
    /// themes.json still has it and it is the right kind, else the default.
    static func autoID(dark: Bool) -> String {
        let chosen = sharedDefaults.string(forKey: dark ? autoDarkKey : autoLightKey)
        if let chosen, all.contains(where: { $0.id == chosen && $0.dark == dark }) { return chosen }
        return dark ? defaultAutoDark : defaultAutoLight
    }

    static let all: [QuireTheme] = {
        struct Catalog: Decodable { let themes: [QuireTheme] }
        guard let url = Bundle.main.url(forResource: "themes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data),
              !catalog.themes.isEmpty else { return [fallback] }
        return catalog.themes
    }()

    /// Used only if the bundled catalogue can't be read.
    private static let fallback = QuireTheme(
        id: "almanac", name: "Almanac", dark: false, page: "#F7F1E4", ground: "#F5F0E6",
        chrome: "#EFE8DB", card: "#FFFDF8", ink: "#1F1A14", muted: "#6B6257", faint: "#756C61",
        line: "#E3DACB", line2: "#EFE8DB", accent: "#8E2F1C", accentSoft: "#F1E0D6",
        accentInk: "#6E2414", onAccent: "#FFFDF8", headWeight: 500, ruleH: 2,
        signal: nil, onSignal: nil, flag: nil)

    static func resolve(_ id: String, scheme: ColorScheme) -> QuireTheme {
        if id != auto, let theme = all.first(where: { $0.id == id }) { return theme }
        let wanted = autoID(dark: scheme == .dark)
        return all.first { $0.id == wanted } ?? all[0]
    }

    /// The same font is used by the native editor and its monitor mirror.
    var editorFontName: String {
        if isMarathon { return "ArchivoRoman-Regular" }
        return writingFont == "Inter" ? "Inter-Regular" : "Newsreader16pt-Regular"
    }
    var accentInkColor: Color { Color(hex: accentInk) }

    var pageColor: Color { Color(hex: page) }
    var groundColor: Color { Color(hex: ground) }
    var chromeColor: Color { Color(hex: chrome) }
    var inkColor: Color { Color(hex: ink) }
    var mutedColor: Color { Color(hex: muted) }
    var faintColor: Color { Color(hex: faint) }
    var lineColor: Color { Color(hex: line) }
    var line2Color: Color { Color(hex: line2) }
    /// What takes the accent: links, tags, the selected tab, chips, the tint. In
    /// Press that is the ink, and the accent proper is the spot (`spotColor`).
    var accentColor: Color { Color(hex: isPress ? ink : accent) }
    /// Stars and the new-entry +: the theme's accent, Press's one spot colour.
    var spotColor: Color { Color(hex: accent) }
    var onAccentColor: Color { Color(hex: onAccent) }
    var accentSoftColor: Color { Color(hex: accentSoft) }
    var colorScheme: ColorScheme { dark ? .dark : .light }

    /// Marathon is a look, not a palette: wide heavy type, mono readouts, square
    /// edges, numbered chrome and a signal colour. Everything that differs
    /// asks this.
    var isMarathon: Bool { id.hasPrefix("marathon") }
    var signalColor: Color { Color(hex: signal ?? accent) }
    var onSignalColor: Color { Color(hex: onSignal ?? onAccent) }
    /// For a mark drawn on the page (a rule, a square, a progress bar, tape). The
    /// signal is a fill, with `onSignalColor` over it: Marathon Day's lime on its
    /// pale paper is 1.04:1 and can't be seen as a mark, so marks are the accent.
    /// The two are the same colour in every other theme.
    var markColor: Color { accentColor }
    var flagColor: Color { Color(hex: flag ?? accent) }

    /// Press is a look too: one ink, a paper texture, and every tint done as a
    /// dot screen (rules, quote bars, the selected row, today, pressed buttons).
    /// The spot colour (the accent) marks only stars and the new-entry +.
    var isPress: Bool { dotPitch != nil }
    /// Stipple: Inter throughout, hairlines, a details row in the reader, the
    /// dithered picture band and the On this day timeline.
    var isStipple: Bool { band != nil }
    /// Colour for what other themes put in the accent (selected tabs, tags,
    /// links): Press keeps those in ink and saves its spot colour.
    var emphasisColor: Color { accentColor }
    var bandColor: Color { Color(hex: band ?? page) }
    var bandInkColor: Color { Color(hex: bandInk ?? ink) }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255,
                  green: Double((value >> 8) & 255) / 255,
                  blue: Double(value & 255) / 255)
    }
}

private struct QuireThemeKey: EnvironmentKey {
    static let defaultValue = QuireTheme.resolve(QuireTheme.auto, scheme: .light)
}

extension EnvironmentValues {
    var quire: QuireTheme {
        get { self[QuireThemeKey.self] }
        set { self[QuireThemeKey.self] = newValue }
    }
}

/// Puts the chosen theme in the environment and paints the page. The system
/// appearance is forced to the theme's own, so system controls (the keyboard,
/// the share sheet) agree with it.
struct QuireThemed<Content: View>: View {
    @AppStorage(QuireTheme.storageKey) private var themeID = QuireTheme.auto
    // Read by `resolve`; here so choosing auto's looks redraws the app.
    @AppStorage(QuireTheme.autoLightKey, store: QuireTheme.sharedDefaults) private var autoLight = QuireTheme.defaultAutoLight
    @AppStorage(QuireTheme.autoDarkKey, store: QuireTheme.sharedDefaults) private var autoDark = QuireTheme.defaultAutoDark
    @Environment(\.colorScheme) private var systemScheme
    @ViewBuilder var content: Content

    var body: some View {
        // `QUIRE_THEME=marathon` in the launch environment forces a look (screenshots).
        let id = ProcessInfo.processInfo.environment["QUIRE_THEME"] ?? themeID
        let theme = QuireTheme.resolve(id, scheme: systemScheme)
        content
            // Press's paper, over everything and never in the way.
            .overlay { QPaper().ignoresSafeArea() }
            .environment(\.quire, theme)
            .tint(theme.accentColor)
            .foregroundStyle(theme.inkColor)
            .background(theme.pageColor.ignoresSafeArea())
            .preferredColorScheme(id == QuireTheme.auto ? nil : theme.colorScheme)
            .onChange(of: themeID) { _, id in QuireSnapshot.updateTheme(id) }
            // The widgets read the pair from the App Group themselves; they only
            // need telling to draw again.
            .onChange(of: autoLight) { _, _ in QuireSnapshot.reloadWidgets() }
            .onChange(of: autoDark) { _, _ in QuireSnapshot.reloadWidgets() }
    }
}

// MARK: - Type

/// Newsreader reads as writing, Plex Sans as apparatus, Plex Mono as a figure.
/// Each weight is a named instance of the bundled variable font, asked for by
/// its PostScript name; all of them scale with Dynamic Type.
enum QuireFont {
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        let name: String
        switch (weight, italic) {
        case (.bold, false), (.heavy, false), (.black, false): name = "NewsreaderRoman-Bold"
        case (.semibold, false): name = "NewsreaderRoman-SemiBold"
        case (.medium, false): name = "NewsreaderRoman-Medium"
        case (.light, false), (.thin, false), (.ultraLight, false): name = "NewsreaderRoman-Light"
        case (_, false): name = "Newsreader16pt-Regular"
        case (.bold, true), (.heavy, true), (.black, true): name = "NewsreaderItalic-Bold"
        case (.semibold, true): name = "NewsreaderItalic-SemiBold"
        case (.medium, true): name = "NewsreaderItalic-Medium"
        case (_, true): name = "Newsreader16pt-Italic"
        }
        return .custom(name, size: size)
    }
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "IBMPlexSans-Bold"
        case .semibold: name = "IBMPlexSans-SemiBold"
        case .medium: name = "IBMPlexSans-Medium"
        case .light, .thin, .ultraLight: name = "IBMPlexSans-Light"
        default: name = "IBMPlexSans-Regular"
        }
        return .custom(name, size: size)
    }
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(weight == .regular ? "IBMPlexMono-Regular" : "IBMPlexMono-Medium", size: size)
    }
}

extension QuireFont {
    /// Zilla Slab, Press's headings: static instances, asked for by name.
    static func zilla(_ size: CGFloat, weight: Font.Weight = .bold, italic: Bool = false) -> Font {
        let w: String
        switch weight {
        case .bold, .heavy, .black: w = italic ? "SemiBold" : "Bold"   // no bold italic is bundled
        case .semibold: w = "SemiBold"
        default: w = "Medium"
        }
        return .custom("ZillaSlab-\(w)\(italic ? "Italic" : "")", size: size)
    }

    /// Inter, Stipple's one family: a variable font, its weight set on the
    /// `wght` axis (the optical size follows the point size by itself).
    static func inter(_ size: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        #if canImport(UIKit)
        return Font(uiInter(size, weight: axisValue(weight), italic: italic))
        #elseif canImport(AppKit)
        let wght = NSNumber(value: 2003265652)
        let descriptor = NSFontDescriptor(fontAttributes: [
            .name: italic ? "Inter-Italic" : "Inter-Regular",
            .variation: [wght: axisValue(weight)],
        ])
        return Font(NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size))
        #else
        return .system(size: size, weight: weight)
        #endif
    }
    #if canImport(UIKit)
    static func uiInter(_ size: CGFloat, weight: CGFloat = 400, italic: Bool = false) -> UIFont {
        let wght = NSNumber(value: 2003265652)   // 'wght'
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: italic ? "Inter-Italic" : "Inter-Regular",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight],
        ])
        return UIFontMetrics.default.scaledFont(for: UIFont(descriptor: descriptor, size: size))
    }
    #endif

    static func axisValue(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight: return 200
        case .thin: return 100
        case .light: return 300
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        default: return 400
        }
    }

    /// Archivo is a variable font with width and weight axes; Marathon's display
    /// face is its 125% width at weight 800.
    static func archivo(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100) -> Font {
        #if canImport(UIKit)
        return Font(uiArchivo(size, weight: weight, width: width))
        #else
        return .system(size: size, weight: weight >= 700 ? .heavy : weight >= 500 ? .medium : .regular)
        #endif
    }
    #if canImport(UIKit)
    /// The same Archivo instance as a UIFont, scaled with Dynamic Type.
    static func uiArchivo(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100) -> UIFont {
        let wght = NSNumber(value: 2003265652), wdth = NSNumber(value: 2003072104)   // 'wght', 'wdth'
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: "ArchivoRoman-Regular",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight, wdth: width],
        ])
        return UIFontMetrics.default.scaledFont(for: UIFont(descriptor: descriptor, size: size))
    }
    #endif
    static func dmMono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(weight == .regular || weight == .light ? "DMMono-Regular" : "DMMono-Medium", size: size)
    }
}

/// The type of a theme: what reads as writing, as apparatus, as a readout.
extension QuireTheme {
    /// Writing and list titles: Newsreader, Archivo in Marathon, Inter in Stipple.
    func writing(_ size: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        if isMarathon { return QuireFont.archivo(size, weight: Self.axis(weight)) }
        if writingFont == "Inter" { return QuireFont.inter(size, weight: weight, italic: italic) }
        return QuireFont.serif(size, weight: weight, italic: italic)
    }
    /// The weight `head_weight` asks for.
    var headFontWeight: Font.Weight {
        headWeight >= 650 ? .bold : headWeight >= 600 ? .semibold : headWeight >= 500 ? .medium : .regular
    }
    /// Big titles and figures: Newsreader, Archivo Expanded Extra-Bold in
    /// Marathon, Zilla Slab in Press, Inter in Stipple.
    func display(_ size: CGFloat) -> Font {
        if isMarathon { return QuireFont.archivo(size, weight: 800, width: 125) }
        switch displayFont {
        case "Zilla Slab": return QuireFont.zilla(size, weight: headFontWeight)
        case "Inter": return QuireFont.inter(size, weight: headFontWeight)
        default: return QuireFont.serif(size, weight: headFontWeight)
        }
    }
    /// A heading below the page title (a month, an entry's title): the display
    /// family at `weight` where the theme has one, else the writing's.
    func heading(_ size: CGFloat, weight: Font.Weight = .medium, italic: Bool = false) -> Font {
        switch displayFont {
        case "Zilla Slab": return QuireFont.zilla(size, weight: weight, italic: italic)
        case "Inter": return QuireFont.inter(size, weight: weight, italic: italic)
        default: return writing(size, weight: weight, italic: italic)
        }
    }
    /// "Quire" beside the mark: Newsreader italic, Zilla Slab semibold italic
    /// in Press, Inter semibold in Stipple.
    func wordmark(_ size: CGFloat) -> Font {
        if isPress { return QuireFont.zilla(size * 1.12, weight: .semibold, italic: true) }
        if isStipple { return QuireFont.inter(size * 0.7, weight: .semibold) }
        return writing(size, italic: true)
    }
    /// Words around the writing: Plex Sans, Archivo in Marathon, Inter in Stipple.
    func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if isMarathon { return QuireFont.archivo(size, weight: Self.axis(weight)) }
        if isStipple { return QuireFont.inter(size, weight: weight) }
        return QuireFont.sans(size, weight: weight)
    }
    /// Small tracked labels and readouts: Plex Sans, DM Mono in Marathon, Inter in Stipple.
    func label(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if isMarathon { return QuireFont.dmMono(size, weight: weight) }
        if isStipple { return QuireFont.inter(size, weight: weight) }
        return QuireFont.sans(size, weight: weight)
    }
    /// Times, counts, paths. Stipple has one family: Inter's tabular figures.
    func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if isMarathon { return QuireFont.dmMono(size, weight: weight) }
        if isStipple { return QuireFont.inter(size, weight: weight).monospacedDigit() }
        return QuireFont.mono(size, weight: weight)
    }
    /// Text that Marathon sets in capitals (titles, labels); others keep its case.
    func caps(_ text: String) -> String { isMarathon ? text.uppercased() : text }
    /// Letter-spacing for labels, in points. Stipple's labels are barely tracked.
    func tracking(_ size: CGFloat) -> CGFloat { isMarathon ? size * 0.16 : isStipple ? size * 0.055 : size * 0.15 }

    private static func axis(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight: return 200
        case .thin: return 100
        case .light: return 300
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        default: return 400
        }
    }
}

// MARK: - Building blocks

/// A small label: "ON THIS DAY". Marathon sets it in tracked mono with a square
/// bullet, as a readout.
struct QLabel: View {
    @Environment(\.quire) private var q
    let text: String
    var trailing: String? = nil

    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 8) {
            if q.isMarathon { Text("■").foregroundStyle(q.markColor) }
            Text(text.uppercased()).tracking(q.tracking(size))
            if let trailing {
                Spacer()
                Text(q.caps(trailing)).tracking(q.isMarathon ? 1.2 : 1.0)
            }
        }
        .font(q.label(size, weight: q.isMarathon ? .regular : .semibold))
        .foregroundStyle(q.mutedColor)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var size: CGFloat { q.isMarathon ? 10.5 : 11 }
}

/// A hairline in the theme's line colour; in Press a row of dots.
struct QRule: View {
    @Environment(\.quire) private var q
    var body: some View {
        if q.isPress {
            QDotRule()
        } else {
            Rectangle().fill(q.lineColor).frame(height: 1)
                .accessibilityHidden(true)
        }
    }
}

/// A text-only action: coloured words, no chrome, a 44pt target.
struct QLink: View {
    @Environment(\.quire) private var q
    let title: String
    var emphasised = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(q.caps(title))
                .tracking(q.isMarathon ? 1.2 : 0)
                .font(q.isMarathon ? q.label(12, weight: emphasised ? .medium : .regular)
                                   : q.ui(14, weight: emphasised ? .semibold : .regular))
                .foregroundStyle(emphasised ? q.accentColor : q.inkColor)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Marks and textures

/// The Quire mark: three nested sheets on one spine, the tail making a Q.
struct QMark: Shape {
    func path(in rect: CGRect) -> Path {
        // Drawn in the logo's own box (x 22–84, y 18–88), then fitted.
        let scale = min(rect.width / 62, rect.height / 70)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (x - 22) * scale, y: rect.minY + (y - 18) * scale)
        }
        var path = Path()
        path.move(to: p(36, 24)); path.addCurve(to: p(36, 76), control1: p(76, 24), control2: p(76, 76))
        path.move(to: p(36, 34)); path.addCurve(to: p(36, 66), control1: p(64, 34), control2: p(64, 66))
        path.move(to: p(36, 44)); path.addCurve(to: p(36, 56), control1: p(52, 44), control2: p(52, 56))
        path.move(to: p(36, 24)); path.addLine(to: p(36, 76))
        path.move(to: p(58, 66)); path.addLine(to: p(76, 82))
        return path
    }
}

/// The short rule under a title: a solid bar, or in Marathon a segmented one.
struct QTitleRule: View {
    @Environment(\.quire) private var q
    var body: some View {
        if q.isPress || q.isStipple {
            // Press and Stipple set the title straight above the text.
            EmptyView()
        } else if q.isMarathon {
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { _ in Rectangle().fill(q.markColor).frame(width: 14, height: 6) }
            }
            .accessibilityHidden(true)
        } else {
            Rectangle().fill(q.accentColor).frame(width: 56, height: q.ruleH)
                .accessibilityHidden(true)
        }
    }
}

/// Quire's mark as each theme draws it: the stroke (`lineWidth` points in the
/// older themes); in Press a crisp stroke, beaded with dots like the screen at
/// 48pt and up; in Stipple ordered-dithered dots in `band_ink` from 24pt up
/// (1pt dots, 2pt from 48pt) and the crisp stroke below.
struct QLogo: View {
    @Environment(\.quire) private var q
    var width: CGFloat
    var height: CGFloat
    var color: Color? = nil
    var lineWidth: CGFloat = 4

    var body: some View {
        let scale = min(width / 62, height / 70)
        Group {
            if q.isStipple && height >= 24 {
                Image(decorative: QDitheredMark.image(width: width, height: height), scale: 1)
                    .renderingMode(.template).interpolation(.none).resizable()
                    .foregroundStyle(color ?? q.bandInkColor)
            } else if q.isPress && height >= 48 {
                QMark().stroke(color ?? q.inkColor, style: StrokeStyle(lineWidth: 4.6 * scale, lineCap: .round,
                                                                    dash: [0, 3.3 * scale]))
            } else if q.isPress || q.isStipple {
                QMark().stroke(color ?? q.inkColor, style: StrokeStyle(lineWidth: (q.isPress ? 5.5 : 6) * scale,
                                                                    lineCap: .round, lineJoin: .round))
            } else {
                QMark().stroke(color ?? q.inkColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

/// The mark ordered-dithered (Bayer 8×8), as Stipple's design draws it: the
/// stroke's soft-edged tone re-thresholded on a grid of `dot`-point cells.
/// Made once per size and kept.
enum QDitheredMark {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: CGImage] = [:]

    /// The mark's centre line, sampled: the three curves, the spine, the tail.
    private static let points: [CGPoint] = {
        func bez(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, n: Int = 120) -> [CGPoint] {
            (0...n).map { i in
                let t = CGFloat(i) / CGFloat(n), u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
            }
        }
        func line(_ a: CGPoint, _ b: CGPoint, n: Int = 60) -> [CGPoint] {
            (0...n).map { i in let t = CGFloat(i) / CGFloat(n); return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        }
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        return bez(P(36, 24), P(76, 24), P(76, 76), P(36, 76)) + bez(P(36, 34), P(64, 34), P(64, 66), P(36, 66))
            + bez(P(36, 44), P(52, 44), P(52, 56), P(36, 56)) + line(P(36, 24), P(36, 76)) + line(P(58, 66), P(76, 82))
    }()

    static func image(width: CGFloat, height: CGFloat) -> CGImage {
        let dot: CGFloat = height >= 48 ? 2 : 1
        let gw = max(8, Int((width / dot).rounded())), gh = max(8, Int((height / dot).rounded()))
        let key = "\(gw)x\(gh)"
        lock.lock(); let hit = made[key]; lock.unlock()
        if let hit { return hit }
        let soft: CGFloat = gh >= 56 ? 1.2 : gh >= 36 ? 0.8 : 0.7
        let pad: CGFloat = 2, strokeW: CGFloat = 4.4
        let x0 = 22 - pad, y0 = 18 - pad, w = 62 + 2 * pad, h = 70 + 2 * pad
        var pixels = [UInt8](repeating: 0, count: gw * gh)
        for j in 0..<gh {
            for i in 0..<gw {
                let x = x0 + (CGFloat(i) + 0.5) / CGFloat(gw) * w
                let y = y0 + (CGFloat(j) + 0.5) / CGFloat(gh) * h
                var d = CGFloat.greatestFiniteMagnitude
                for p in points { d = min(d, hypot(x - p.x, y - p.y)) }
                let tone = min(1, max(0, (strokeW / 2 + soft - d) / (2 * soft))) * 0.97
                if tone > QDither.threshold(i, j) { pixels[j * gw + i] = 255 }
            }
        }
        let image = QDither.mask(pixels, width: gw, height: gh)
        lock.lock(); made[key] = image; lock.unlock()
        return image
    }
}

/// Ordered dithering on the 8×8 Bayer matrix, shared by the mark and Stipple's band.
enum QDither {
    static let bayer8: [[Double]] = {
        var m: [[Int]] = [[0, 2], [3, 1]]
        while m.count < 8 {
            let n = m.count
            var next = [[Int]](repeating: [Int](repeating: 0, count: n * 2), count: n * 2)
            for y in 0..<n {
                for x in 0..<n {
                    let v = 4 * m[y][x]
                    next[y][x] = v; next[y][x + n] = v + 2; next[y + n][x] = v + 3; next[y + n][x + n] = v + 1
                }
            }
            m = next
        }
        return m.map { $0.map { (Double($0) + 0.5) / 64 } }
    }()

    static func threshold(_ x: Int, _ y: Int) -> CGFloat { CGFloat(bayer8[y & 7][x & 7]) }

    /// White dots on clear (an alpha mask) from 0/255 coverage, `width` × `height`.
    static func mask(_ coverage: [UInt8], width: Int, height: Int) -> CGImage {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for k in 0..<(width * height) where coverage[k] > 0 {
            let a = coverage[k]
            rgba[k * 4] = a; rgba[k * 4 + 1] = a; rgba[k * 4 + 2] = a; rgba[k * 4 + 3] = a
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

// MARK: Press: the dot screen and the paper

enum QDotSize { case s, m, l }

extension QuireTheme {
    /// A dot's diameter in points: `dot_s` (5%: the selected row), `dot_m`
    /// (14%: rules, today) or `dot_l` (34%: quote bars, pressed).
    func dotDiameter(_ size: QDotSize) -> CGFloat {
        switch size {
        case .s: return dotS ?? 1.1
        case .m: return dotM ?? 1.8
        case .l: return dotL ?? 2.8
        }
    }
    var screenPitch: CGFloat { dotPitch ?? 6 }
}

/// A field of Press's dot screen: a `dot_pitch` cell with a dot at each corner
/// and one in the centre, so the rows run at 45°. Sizes are points and don't
/// grow with the text.
struct QDotScreen: View {
    @Environment(\.quire) private var q
    var size: QDotSize = .m
    var color: Color? = nil

    var body: some View {
        let pitch = q.screenPitch, d = q.dotDiameter(size), ink = color ?? q.inkColor
        Canvas { context, area in
            var path = Path()
            var j = 0
            while CGFloat(j) * pitch / 2 <= area.height + d {
                let y = CGFloat(j) * pitch / 2
                var x: CGFloat = j % 2 == 0 ? 0 : pitch / 2
                while x <= area.width + d {
                    path.addEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d))
                    x += pitch
                }
                j += 1
            }
            context.fill(path, with: .color(ink))
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Press's rule: one row of `dot_m` dots on the screen's pitch.
struct QDotRule: View {
    @Environment(\.quire) private var q
    var size: QDotSize = .m
    var height: CGFloat = 6
    /// Down the page instead of across it (`height` is then its width).
    var vertical = false

    var body: some View {
        let pitch = q.screenPitch, d = q.dotDiameter(size), ink = q.inkColor, vertical = vertical
        Canvas { context, area in
            var path = Path()
            var t = pitch / 2
            while t <= (vertical ? area.height : area.width) {
                let c = vertical ? CGPoint(x: area.width / 2, y: t) : CGPoint(x: t, y: area.height / 2)
                path.addEllipse(in: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))
                t += pitch
            }
            context.fill(path, with: .color(ink))
        }
        .frame(width: vertical ? height : nil, height: vertical ? nil : height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A figure on a disc of the dot screen, knocked out to the paper: today on
/// Press's calendar and lists.
struct QDotDisc: View {
    @Environment(\.quire) private var q
    let text: String
    var diameter: CGFloat = 30
    var font: Font? = nil

    var body: some View {
        ZStack {
            QDotScreen(size: .m).clipShape(Circle())
            Text(text).font(font ?? q.mono(13, weight: .medium)).foregroundStyle(q.inkColor)
                .padding(.horizontal, 2)
                .background(q.pageColor)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// The paper over a Press page: grain and long fibres, multiplied into the
/// light sheet or screened onto the dark one at `texture_opacity`. Never
/// takes a touch.
struct QPaper: View {
    @Environment(\.quire) private var q
    var body: some View {
        if q.texture != nil, let opacity = q.textureOpacity {
            Image(decorative: QPaperTexture.image, scale: 1)
                .resizable(resizingMode: .tile)
                .blendMode(q.dark ? .screen : .multiply)
                .opacity(opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A tile of grey noise with alpha, made once: per-point grain and, at 0.6 over
/// it, fibres long across and short down (the mockup's two feTurbulence
/// layers, base frequencies 0.85 and 0.006 × 0.12). It repeats seamlessly.
enum QPaperTexture {
    static let width = 512, height = 256

    static let image: CGImage = {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        /// Smooth noise on a lattice that wraps, `cx` × `cy` cells over the tile.
        func lattice(_ cx: Int, _ cy: Int) -> (Int, Int) -> Double {
            let grid = (0..<(cx * cy)).map { _ in rnd() }
            return { x, y in
                let fx = Double(x) / Double(width) * Double(cx), fy = Double(y) / Double(height) * Double(cy)
                let ix = Int(fx), iy = Int(fy)
                let tx = fx - Double(ix), ty = fy - Double(iy)
                let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
                func g(_ i: Int, _ j: Int) -> Double { grid[(j % cy) * cx + (i % cx)] }
                let a = g(ix, iy) + (g(ix + 1, iy) - g(ix, iy)) * sx
                let b = g(ix, iy + 1) + (g(ix + 1, iy + 1) - g(ix, iy + 1)) * sx
                return a + (b - a) * sy
            }
        }
        let f1 = lattice(3, 32), f2 = lattice(6, 64)
        let a1 = lattice(3, 32), a2 = lattice(6, 64)
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // Grain: a grey and an alpha per point, both about a half.
                let g = 0.5 + (rnd() - 0.5) * 0.9, ga = 0.5 + (rnd() - 0.5) * 0.8
                // Fibre: two octaves of the stretched lattice, at 0.6.
                let f = 0.5 + ((f1(x, y) - 0.5) * 0.7 + (f2(x, y) - 0.5) * 0.35)
                let fa = (0.5 + ((a1(x, y) - 0.5) * 0.7 + (a2(x, y) - 0.5) * 0.35)) * 0.6
                let a = fa + ga * (1 - fa)
                let c = a > 0 ? (f * fa + g * ga * (1 - fa)) / a : 0
                let k = (y * width + x) * 4
                let v = UInt8(max(0, min(255, c * a * 255)))
                rgba[k] = v; rgba[k + 1] = v; rgba[k + 2] = v
                rgba[k + 3] = UInt8(max(0, min(255, a * 255)))
            }
        }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }()
}

/// Press's pressed state: the control fills with `dot_l` and its label sits on
/// a paper knock-out, so it still reads at full contrast. Plain elsewhere.
struct QPressButtonStyle: ButtonStyle {
    @Environment(\.quire) private var q
    func makeBody(configuration: Configuration) -> some View {
        if q.isPress && configuration.isPressed {
            configuration.label
                .background(q.pageColor.padding(-2))
                .background(QDotScreen(size: .l))
        } else {
            configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

extension ButtonStyle where Self == QPressButtonStyle {
    /// `.plain` with Press's dotted pressed state.
    static var quire: QPressButtonStyle { QPressButtonStyle() }
}

/// A rectangle with its top-right corner cut off.
struct QChamfer: Shape {
    var cut: CGFloat = 22
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// A field of dots that thins out toward one corner.
struct QDotField: View {
    let color: Color
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 2
            while y < size.height {
                var x: CGFloat = 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.2, height: 2.2)), with: .color(color))
                    x += 5
                }
                y += 5
            }
        }
        .mask(LinearGradient(colors: [.black, .black.opacity(0.5), .clear],
                             startPoint: .topTrailing, endPoint: .bottomLeading))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Diagonal bands, like hazard tape.
struct QHazard: View {
    let color: Color
    var body: some View {
        Canvas { context, size in
            var x = -size.height
            while x < size.width {
                var band = Path()
                band.move(to: CGPoint(x: x, y: size.height))
                band.addLine(to: CGPoint(x: x + 6, y: size.height))
                band.addLine(to: CGPoint(x: x + 6 + size.height, y: 0))
                band.addLine(to: CGPoint(x: x + size.height, y: 0))
                band.closeSubpath()
                context.fill(band, with: .color(color))
                x += 12
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

// MARK: - Settings skin

extension View {
    /// The settings form on the page: flat rows ruled with hairlines, in the
    /// theme's type and colours (iPhone only; the grouped look stays on Mac).
    func qFormSkin() -> some View { modifier(QFormSkin()) }
    /// The theme's page colour behind a section's rows (iPhone only).
    func qRowBackground() -> some View { modifier(QRowBackground()) }
}

private struct QRowBackground: ViewModifier {
    @Environment(\.quire) private var q
    func body(content: Content) -> some View {
        #if os(iOS)
        content.listRowBackground(q.pageColor)
        #else
        content
        #endif
    }
}

/// The settings container: a flat plain list on iPhone (a Form forces rounded
/// grouped cards there), the usual Form on Mac.
struct QSettingsContainer<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if os(iOS)
        List { content }.listStyle(.plain)
        #else
        Form { content }
        #endif
    }
}

private struct QFormSkin: ViewModifier {
    @Environment(\.quire) private var q
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .scrollContentBackground(.hidden)
            .background(q.pageColor.ignoresSafeArea())
            .listRowSeparatorTint(q.lineColor)
            .font(q.ui(16))
            .foregroundStyle(q.inkColor)
            .tint(q.accentColor)
        #else
        content
        #endif
    }
}

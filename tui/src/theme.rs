//! Quire's themes on a terminal: the tokens from `themes.json` as ratatui
//! colours, 24-bit where the terminal says it can, else the nearest of the
//! 256.

use quire_core::themes::{mix, rgb, Theme};
use ratatui::style::{Color, Modifier, Style};

/// The looks that draw differently, not only in other colours.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Look {
    Plain,
    /// Press: dotted rules, shaded quote bars and a shaded gutter; the spot
    /// colour only on stars and the new-entry +.
    Press,
    /// Stipple: hairlines, │ between figures, the details row and the
    /// On this day timeline; the braille mark on Today.
    Stipple,
}

#[derive(Clone, Debug)]
pub struct Palette {
    pub id: String,
    pub name: String,
    pub dark: bool,
    pub bg: Color,
    pub fg: Color,
    pub muted: Color,
    pub faint: Color,
    pub line: Color,
    pub card: Color,
    pub accent: Color,
    pub on_accent: Color,
    /// Text that is dimmed out of focus.
    pub dim: Color,
    /// The heat strip's five levels.
    pub heat: [Color; 5],
    /// Bars that are not the highlighted one.
    pub bar: Color,
    pub look: Look,
    /// Stars and the new-entry +: the theme's accent. In Press it is the one
    /// spot colour, so `accent` there is the ink.
    pub spot: Color,
    /// The selected row's background.
    pub sel: Color,
    /// Stipple's dots (the braille mark).
    pub band_ink: Color,
}

impl Palette {
    pub fn from_theme(t: &Theme, truecolor: bool) -> Palette {
        let c = |hex: &str| color(rgb(hex).unwrap_or((128, 128, 128)), truecolor);
        let page = rgb(&t.page).unwrap_or((0, 0, 0));
        let ink = rgb(&t.ink).unwrap_or((255, 255, 255));
        let card = rgb(&t.card).unwrap_or(page);
        let accent = rgb(&t.accent).unwrap_or(ink);
        let line = rgb(&t.line).unwrap_or(card);
        let look = if t.is_press() {
            Look::Press
        } else if t.is_stipple() {
            Look::Stipple
        } else {
            Look::Plain
        };
        let spot = accent;
        // Press keeps its spot colour for stars and the +; everything else
        // that takes the accent elsewhere is in ink.
        let accent = if look == Look::Press { ink } else { accent };
        // In 256 colours a card close to its page can land on the page's own
        // index (Broadsheet), and the selected row then has no background at
        // all. It takes the nearest index of its own on the ink's side of the
        // page instead (lighter on a dark page, darker on a light one), by the
        // same measure, so a tinted card stays tinted (Stipple Night).
        let page_idx = nearest_256(page);
        let page_l = oklch(xterm_rgb(page_idx)).l;
        let side = if oklch(ink).l > page_l { 1.0 } else { -1.0 };
        let off_page = |c: (u8, u8, u8)| -> Color {
            if truecolor {
                return Color::Rgb(c.0, c.1, c.2);
            }
            let n = nearest_256(c);
            if n != page_idx {
                return Color::Indexed(n);
            }
            Color::Indexed(nearest_256_where(c, |i, l| i != page_idx && (l.l - page_l) * side > 0.0).unwrap_or(n))
        };
        let card_c = off_page(card);
        // Press shades the selected row 10% towards the ink; Stipple uses its
        // accent_soft; the rest the card.
        let sel = match look {
            Look::Press => off_page(mix(page, ink, 0.1)),
            Look::Stipple => off_page(rgb(&t.accent_soft).unwrap_or(card)),
            Look::Plain => card_c,
        };
        let band_ink = t.band_ink.as_deref().and_then(rgb).unwrap_or(ink);
        Palette {
            id: t.id.clone(),
            name: t.name.clone(),
            dark: t.dark,
            bg: c(&t.page),
            fg: c(&t.ink),
            muted: c(&t.muted),
            faint: c(&t.faint),
            line: c(&t.line),
            card: card_c,
            accent: color(accent, truecolor),
            on_accent: c(&t.on_accent),
            dim: color(mix(page, ink, 0.38), truecolor),
            heat: [
                color(mix(card, line, 0.6), truecolor),
                color(mix(card, accent, 0.28), truecolor),
                color(mix(card, accent, 0.5), truecolor),
                color(mix(card, accent, 0.74), truecolor),
                color(accent, truecolor),
            ],
            bar: color(mix(card, accent, 0.55), truecolor),
            look,
            spot: color(spot, truecolor),
            sel,
            band_ink: color(band_ink, truecolor),
        }
    }

    pub fn base(&self) -> Style {
        Style::default().fg(self.fg).bg(self.bg)
    }
    pub fn ink(&self) -> Style {
        Style::default().fg(self.fg)
    }
    pub fn bold(&self) -> Style {
        Style::default().fg(self.fg).add_modifier(Modifier::BOLD)
    }
    pub fn italic(&self) -> Style {
        Style::default().fg(self.fg).add_modifier(Modifier::ITALIC)
    }
    pub fn muted(&self) -> Style {
        Style::default().fg(self.muted)
    }
    pub fn muted_italic(&self) -> Style {
        Style::default().fg(self.muted).add_modifier(Modifier::ITALIC)
    }
    pub fn faint(&self) -> Style {
        Style::default().fg(self.faint)
    }
    pub fn line(&self) -> Style {
        Style::default().fg(self.line)
    }
    pub fn accent(&self) -> Style {
        Style::default().fg(self.accent)
    }
    pub fn key(&self) -> Style {
        Style::default().fg(self.accent).add_modifier(Modifier::BOLD)
    }
    pub fn brand(&self) -> Style {
        Style::default().fg(self.accent).add_modifier(Modifier::BOLD)
    }
    pub fn selected(&self) -> Style {
        Style::default().fg(self.fg).bg(self.sel).add_modifier(Modifier::BOLD)
    }
    pub fn selected_bg(&self) -> Style {
        Style::default().bg(self.sel)
    }
    /// The selected row of the column (or pane) the keys act on: a solid
    /// block in the accent with the text in `on_accent`. The colours are given
    /// the other way round under REVERSED, so a terminal that drops the
    /// colours (16-colour, monochrome) still draws it in reverse video.
    pub fn focused(&self) -> Style {
        Style::default().fg(self.accent).bg(self.on_accent).add_modifier(Modifier::REVERSED)
    }
    /// Selected text: the cell's own style in reverse video (or out of it,
    /// where it already was), so a selection shows in every theme, in plain
    /// and in 16-colour terminals, as the focused row does.
    pub fn selection(&self, st: Style) -> Style {
        if st.add_modifier.contains(Modifier::REVERSED) {
            st.remove_modifier(Modifier::REVERSED)
        } else {
            st.add_modifier(Modifier::REVERSED)
        }
    }
    /// The bar at the head of the focused selection, on the page.
    pub fn focus_bar(&self) -> (&'static str, Style) {
        ("▌", Style::default().fg(self.accent).bg(self.bg))
    }
    /// The selection in a column without focus: the same bar in the ink
    /// colour, with no fill behind the row (Dan, 8 Dec: a bar reads better
    /// than `›`). Focus is still the accent bar plus the solid block.
    pub fn unfocused_mark(&self) -> (&'static str, Style) {
        ("▌", Style::default().fg(self.fg))
    }
    /// A column's header when it has focus: `▸ ` and the name, in the accent,
    /// bold and underlined, so it reads without colour too.
    pub fn header_focused(&self) -> (Style, Style) {
        (Style::default().fg(self.accent).add_modifier(Modifier::BOLD), Style::default().fg(self.accent).add_modifier(Modifier::BOLD | Modifier::UNDERLINED))
    }
    /// A column's header without focus: dim.
    pub fn header_idle(&self) -> Style {
        Style::default().fg(self.dim)
    }
    /// A star (and Press's new-entry +): the spot colour.
    pub fn star(&self) -> Style {
        Style::default().fg(self.spot)
    }
    /// The mark at the head of the selected row: `▌` in the accent, or in
    /// Press a `░` shade in the line colour on the shaded row.
    pub fn gutter(&self) -> (&'static str, Style) {
        match self.look {
            Look::Press => ("░", Style::default().fg(self.line).bg(self.sel)),
            _ => ("▌", Style::default().fg(self.accent).bg(self.sel)),
        }
    }
    /// A horizontal rule `width` cells wide: `┄` in Press, spaced dots in
    /// Press Night, a hairline `─` otherwise.
    pub fn rule(&self, width: usize) -> String {
        match self.look {
            Look::Press if self.dark => (0..width).map(|i| if i % 2 == 0 { '·' } else { ' ' }).collect(),
            Look::Press => "┄".repeat(width),
            _ => "─".repeat(width),
        }
    }
    /// The break between columns: `┆` in Press, `│` otherwise.
    pub fn vbar(&self) -> &'static str {
        if self.look == Look::Press {
            "┆"
        } else {
            "│"
        }
    }
    pub fn caret(&self) -> Style {
        Style::default().fg(self.on_accent).bg(self.accent)
    }
    pub fn dimmed(&self) -> Style {
        Style::default().fg(self.dim)
    }
    pub fn code(&self) -> Style {
        Style::default().fg(self.fg).bg(self.card)
    }
}

/// Does this terminal take 24-bit colour?
pub fn truecolor() -> bool {
    let ct = std::env::var("COLORTERM").unwrap_or_default().to_lowercase();
    if ct.contains("truecolor") || ct.contains("24bit") {
        return true;
    }
    let tp = std::env::var("TERM_PROGRAM").unwrap_or_default().to_lowercase();
    ["iterm", "wezterm", "ghostty", "kitty", "vscode", "hyper", "alacritty", "rio"].iter().any(|p| tp.contains(p))
        || std::env::var("KITTY_WINDOW_ID").is_ok()
        || std::env::var("WT_SESSION").is_ok()
}

/// Settings › Colours (`terminalColours` in settings.json): what the terminal
/// is told to draw. Automatic asks the terminal (`truecolor`); over SSH,
/// where COLORTERM isn't passed on, that says 256 even when the terminal at
/// the far end takes full colour.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Colours {
    Auto,
    Full,
    Indexed,
}

impl Colours {
    pub const ALL: [Colours; 3] = [Colours::Auto, Colours::Full, Colours::Indexed];

    /// From the saved value; anything else is Automatic.
    pub fn from_setting(v: Option<&str>) -> Colours {
        match v {
            Some("full") => Colours::Full,
            Some("256") => Colours::Indexed,
            _ => Colours::Auto,
        }
    }

    pub fn key(self) -> &'static str {
        match self {
            Colours::Auto => "auto",
            Colours::Full => "full",
            Colours::Indexed => "256",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Colours::Auto => "Automatic",
            Colours::Full => "Full colour",
            Colours::Indexed => "256 colours",
        }
    }

    /// Draw in 24-bit colour?
    pub fn truecolor(self) -> bool {
        match self {
            Colours::Auto => truecolor(),
            Colours::Full => true,
            Colours::Indexed => false,
        }
    }

    /// The next (or, `dir` < 0, the previous) choice, round the end.
    pub fn step(self, dir: i64) -> Colours {
        let i = Colours::ALL.iter().position(|c| *c == self).unwrap_or(0) as i64;
        Colours::ALL[(i + dir).rem_euclid(3) as usize]
    }
}

fn color(c: (u8, u8, u8), truecolor: bool) -> Color {
    if truecolor {
        Color::Rgb(c.0, c.1, c.2)
    } else {
        Color::Indexed(nearest_256(c))
    }
}

/// A colour in OKLab's polar form: lightness 0–1, chroma, hue in radians.
#[derive(Clone, Copy, Debug)]
pub struct Lch {
    pub l: f32,
    pub c: f32,
    pub h: f32,
}

/// sRGB to OKLCh (Björn Ottosson's OKLab, in polar form).
pub fn oklch((r, g, b): (u8, u8, u8)) -> Lch {
    let lin = |v: u8| {
        let v = v as f32 / 255.0;
        if v <= 0.04045 {
            v / 12.92
        } else {
            ((v + 0.055) / 1.055).powf(2.4)
        }
    };
    let (r, g, b) = (lin(r), lin(g), lin(b));
    let l = (0.412_221_46 * r + 0.536_332_55 * g + 0.051_445_995 * b).cbrt();
    let m = (0.211_903_5 * r + 0.680_699_5 * g + 0.107_396_96 * b).cbrt();
    let s = (0.088_302_46 * r + 0.281_718_85 * g + 0.629_978_7 * b).cbrt();
    let ll = 0.210_454_26 * l + 0.793_617_8 * m - 0.004_072_047 * s;
    let a = 1.977_998_5 * l - 2.428_592_2 * m + 0.450_593_7 * s;
    let bb = 0.025_904_037 * l + 0.782_771_77 * m - 0.808_675_77 * s;
    Lch { l: ll, c: a.hypot(bb), h: bb.atan2(a) }
}

/// The colour xterm gives index `i` (16–255): the 6×6×6 cube, then the
/// 24-step grey ramp. 0–15 are left out: each terminal sets its own.
pub fn xterm_rgb(i: u8) -> (u8, u8, u8) {
    const STEPS: [u8; 6] = [0, 95, 135, 175, 215, 255];
    if i >= 232 {
        let v = 8 + 10 * (i - 232);
        (v, v, v)
    } else {
        let n = i.max(16) - 16;
        (STEPS[(n / 36) as usize], STEPS[(n / 6 % 6) as usize], STEPS[(n % 6) as usize])
    }
}

/// A grey: the ramp, or the cube's own greys (16, 59, 102, 145, 188, 231).
fn is_grey((r, g, b): (u8, u8, u8)) -> bool {
    r == g && g == b
}

/// Below this chroma a colour reads as grey and is drawn in a grey index; at
/// or above it the colour has a tint worth keeping (Stipple Night's page,
/// #1C2728, is 0.015; Broadsheet's, #FBFAF7, 0.004).
pub const TINT: f32 = 0.012;
/// A candidate index this colourful counts as tinted when a tint is kept.
const TINTED_CANDIDATE: f32 = 0.02;
/// …and its hue must be within this many degrees of the colour's.
const HUE_GATE: f32 = 40.0;

/// An xterm index, its colour and that colour in OKLCh.
type Swatch = (u8, (u8, u8, u8), Lch);

fn palette() -> &'static [Swatch] {
    static P: std::sync::OnceLock<Vec<Swatch>> = std::sync::OnceLock::new();
    P.get_or_init(|| (16..=255u8).map(|i| (i, xterm_rgb(i), oklch(xterm_rgb(i)))).collect())
}

fn hue_gap(a: f32, b: f32) -> f32 {
    let d = (a - b).abs() % std::f32::consts::TAU;
    d.min(std::f32::consts::TAU - d).to_degrees()
}

/// The closest xterm-256 index (16–255) by eye: distance in OKLCh, not RGB.
/// See `nearest_256_where`.
pub fn nearest_256(c: (u8, u8, u8)) -> u8 {
    nearest_256_where(c, |_, _| true).unwrap_or(16)
}

/// The closest xterm-256 index that `ok` allows, by perceptual distance:
/// ΔL² + ΔC² + k·ΔH² in OKLCh, with the hue weighted up (k to 4) for dark
/// tinted colours, where the eye reads the tint more than the depth.
///
/// A colour below `TINT` is drawn in a grey, so a plain theme stays neutral.
/// A tinted one whose nearest index is a grey takes the nearest tinted index
/// of a like hue instead, if that is within a small extra distance: 0.035,
/// growing to 0.2 for dark colours, because the cube's darkest tinted step is
/// 95 of 255 and a dark tint has no tinted neighbour any closer. Without
/// this, Stipple Night's #1C2728 page drew as #262626 grey over SSH.
pub fn nearest_256_where(c: (u8, u8, u8), ok: impl Fn(u8, &Lch) -> bool) -> Option<u8> {
    let s = oklch(c);
    let tinted = s.c >= TINT;
    let dark = ((0.5 - s.l) / 0.25).clamp(0.0, 1.0);
    let k_hue = if tinted { 1.0 + 3.0 * dark } else { 1.0 };
    let dist = |p: &Lch| {
        let dl = p.l - s.l;
        let dc = p.c - s.c;
        let dh = 2.0 * (p.c * s.c).sqrt() * ((p.h - s.h) / 2.0).sin();
        (dl * dl + dc * dc + k_hue * dh * dh).sqrt()
    };
    let near = |filter: &dyn Fn(&Swatch) -> bool| {
        palette()
            .iter()
            .filter(|e| ok(e.0, &e.2) && filter(e))
            .map(|e| (dist(&e.2), e))
            .min_by(|a, b| a.0.total_cmp(&b.0))
    };
    let (d, best) = near(&|e| tinted || is_grey(e.1))?;
    if tinted && is_grey(best.1) {
        let tint = near(&|e| e.2.c >= TINTED_CANDIDATE && hue_gap(e.2.h, s.h) <= HUE_GATE);
        if let Some((dt, t)) = tint {
            if dt <= d + 0.035 + 0.165 * dark {
                return Some(t.0);
            }
        }
    }
    Some(best.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The selected row is drawn on the card: it must not be the page.
    #[test]
    fn the_selection_has_a_background_in_256_colours() {
        for t in quire_core::themes::themes() {
            let p = Palette::from_theme(&t, false);
            assert_ne!(p.card, p.bg, "{}", t.id);
            // With 24-bit colour the card is the theme's own, untouched.
            let (r, g, b) = rgb(&t.card).unwrap();
            assert_eq!(Palette::from_theme(&t, true).card, Color::Rgb(r, g, b), "{}", t.id);
        }
    }

    /// Press keeps the spot colour for stars; Stipple selects on accent_soft.
    #[test]
    fn press_and_stipple_palettes() {
        let t = quire_core::themes::theme("press");
        let p = Palette::from_theme(&t, true);
        assert_eq!(p.look, Look::Press);
        assert_eq!(p.spot, Color::Rgb(0xB5, 0x32, 0x1A));
        assert_eq!(p.accent, p.fg);
        // 10% towards the ink, as the artboard's #DFD8C8 (within rounding).
        assert_eq!(p.sel, Color::Rgb(0xDD, 0xD6, 0xC6));
        assert_eq!(p.rule(3), "┄┄┄");
        assert_eq!(p.vbar(), "┆");
        let n = Palette::from_theme(&quire_core::themes::theme("press-night"), true);
        assert_eq!(n.rule(5), "· · ·");
        let s = Palette::from_theme(&quire_core::themes::theme("stipple"), true);
        assert_eq!(s.look, Look::Stipple);
        assert_eq!(s.sel, Color::Rgb(0xE1, 0xDE, 0xD8));
        assert_eq!(s.band_ink, Color::Rgb(0x2A, 0x36, 0x37));
        assert_eq!(s.rule(2), "──");
        let a = Palette::from_theme(&quire_core::themes::theme("almanac"), true);
        assert_eq!((a.look, a.spot), (Look::Plain, a.accent));
        for t in quire_core::themes::themes() {
            let p = Palette::from_theme(&t, false);
            assert_ne!(p.sel, p.bg, "{}: the selected row needs a background in 256 colours", t.id);
        }
    }

    #[test]
    fn nearest_colours() {
        assert_eq!(nearest_256((0, 0, 0)), 16);
        assert_eq!(nearest_256((255, 255, 255)), 231);
        assert_eq!(nearest_256((128, 128, 128)), 244);
        assert_eq!(nearest_256((255, 0, 0)), 196);
        for i in 16..=255u8 {
            assert_eq!(nearest_256(xterm_rgb(i)), i, "an xterm colour is its own nearest");
        }
    }

    fn grey_index(c: Color) -> bool {
        match c {
            Color::Indexed(i) => {
                let (r, g, b) = xterm_rgb(i);
                r == g && g == b
            }
            _ => panic!("not an index: {c:?}"),
        }
    }

    /// Over SSH (256 colours) Stipple Night stays slate-teal, not grey: its
    /// page and card are tinted indexes, of a cool hue, and apart.
    #[test]
    fn stipple_night_keeps_its_tint_in_256_colours() {
        let p = Palette::from_theme(&quire_core::themes::theme("stipple-night"), false);
        for (what, c) in [("page", p.bg), ("card", p.card), ("selection", p.sel)] {
            assert!(!grey_index(c), "{what} is a grey: {c:?}");
            let Color::Indexed(i) = c else { unreachable!() };
            let (r, g, b) = xterm_rgb(i);
            assert!(b >= r && g >= r && r < g.max(b), "{what} {c:?} is cool (teal or blue), as #1C2728 is");
        }
        assert_ne!(p.card, p.bg);
        // A tinted colour with nothing tinted near it in a light hue keeps the
        // nearest grey: the tint is kept only within the extra distance.
        assert!(grey_index(Color::Indexed(nearest_256((0xEC, 0xE8, 0xE2)))), "Stipple's paper is below the tint line");
    }

    /// Every theme in 256 colours: the card, the selected row and the accent
    /// each have an index of their own, apart from the page, and the accent
    /// shows on the selected row and the card.
    #[test]
    fn every_theme_keeps_page_card_selection_and_accent_apart() {
        for t in quire_core::themes::themes() {
            let p = Palette::from_theme(&t, false);
            assert_ne!(p.card, p.bg, "{}: card on page", t.id);
            assert_ne!(p.sel, p.bg, "{}: selection on page", t.id);
            assert_ne!(p.accent, p.bg, "{}: accent on page", t.id);
            assert_ne!(p.accent, p.sel, "{}: accent on the selection", t.id);
            assert_ne!(p.accent, p.card, "{}: accent on the card", t.id);
        }
    }

    /// A theme whose page and card are plain (below `TINT`) draws them in
    /// greys: keeping tints does not colour the plain themes.
    #[test]
    fn plain_themes_stay_neutral_in_256_colours() {
        let mut plain = Vec::new();
        for t in quire_core::themes::themes() {
            let tint = |hex: &str| oklch(rgb(hex).unwrap()).c >= TINT;
            if tint(&t.page) || tint(&t.card) {
                continue;
            }
            let p = Palette::from_theme(&t, false);
            assert!(grey_index(p.bg), "{}: page {:?}", t.id, p.bg);
            assert!(grey_index(p.card), "{}: card {:?}", t.id, p.card);
            plain.push(t.id.clone());
        }
        for id in ["broadsheet", "linen", "night", "marathon", "marathon-day"] {
            assert!(plain.contains(&id.to_string()), "{id} should count as plain");
        }
    }

    #[test]
    fn colours_setting() {
        assert_eq!(Colours::from_setting(None), Colours::Auto);
        assert_eq!(Colours::from_setting(Some("bogus")), Colours::Auto);
        for c in Colours::ALL {
            assert_eq!(Colours::from_setting(Some(c.key())), c);
        }
        assert!(Colours::Full.truecolor());
        assert!(!Colours::Indexed.truecolor());
        assert_eq!(Colours::Auto.step(1), Colours::Full);
        assert_eq!(Colours::Auto.step(-1), Colours::Indexed);
        assert_eq!(Colours::Indexed.step(1), Colours::Auto);
    }
}

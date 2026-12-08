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
        // In 256 colours a card close to its page can land on the page's own
        // index (Broadsheet), and the selected row then has no background at
        // all. Step it towards the ink until it is a colour of its own.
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
        let off_page = |c: (u8, u8, u8)| {
            if truecolor {
                c
            } else {
                (0..=10).map(|k| mix(c, ink, k as f32 * 0.04)).find(|c| nearest_256(*c) != nearest_256(page)).unwrap_or(c)
            }
        };
        // In 256 colours a card close to its page can land on the page's own
        // index (Broadsheet), and the selected row then has no background at
        // all. Step it towards the ink until it is a colour of its own.
        let card = off_page(card);
        // Press shades the selected row 10% towards the ink; Stipple uses its
        // accent_soft; the rest the card.
        let sel = match look {
            Look::Press => off_page(mix(page, ink, 0.1)),
            Look::Stipple => off_page(rgb(&t.accent_soft).unwrap_or(card)),
            Look::Plain => card,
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
            card: color(card, truecolor),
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
            sel: color(sel, truecolor),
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

fn color(c: (u8, u8, u8), truecolor: bool) -> Color {
    if truecolor {
        Color::Rgb(c.0, c.1, c.2)
    } else {
        Color::Indexed(nearest_256(c))
    }
}

/// The closest xterm-256 index: the 6×6×6 cube or the 24-step grey ramp,
/// whichever is nearer.
pub fn nearest_256((r, g, b): (u8, u8, u8)) -> u8 {
    let steps = [0u8, 95, 135, 175, 215, 255];
    let near = |v: u8| steps.iter().enumerate().min_by_key(|(_, s)| (**s as i32 - v as i32).abs()).map(|(i, _)| i).unwrap_or(0);
    let (ri, gi, bi) = (near(r), near(g), near(b));
    let cube = (16 + 36 * ri + 6 * gi + bi) as u8;
    let (cr, cg, cb) = (steps[ri] as i32, steps[gi] as i32, steps[bi] as i32);
    let d_cube = (cr - r as i32).pow(2) + (cg - g as i32).pow(2) + (cb - b as i32).pow(2);
    let avg = (r as i32 + g as i32 + b as i32) / 3;
    let gi2 = ((avg - 8).max(0) / 10).min(23);
    let gv = 8 + 10 * gi2;
    let d_grey = 3 * (gv - avg).pow(2) + ((r as i32 - avg).pow(2) + (g as i32 - avg).pow(2) + (b as i32 - avg).pow(2));
    if d_grey < d_cube {
        (232 + gi2) as u8
    } else {
        cube
    }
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
    }
}

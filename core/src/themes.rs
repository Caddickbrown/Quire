//! The looks, read from `themes.json` at the repository root (compiled in).
//! Every shell draws from the same tokens; the terminal uses the subset it
//! can show.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Theme {
    pub id: String,
    pub name: String,
    pub dark: bool,
    pub writing_font: String,
    pub page: String,
    pub ground: String,
    pub chrome: String,
    pub card: String,
    pub ink: String,
    pub muted: String,
    pub faint: String,
    pub line: String,
    pub line2: String,
    pub accent: String,
    pub accent_soft: String,
    pub accent_ink: String,
    pub on_accent: String,
    pub head_weight: u32,
    pub rule_h: u32,
    /// Marathon's extras: a fill colour, the text on it, a warning colour.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub signal: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub on_signal: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub flag: Option<String>,
    /// The headings' family when it isn't the writing font (Press, Stipple).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub display_font: Option<String>,
    /// Press: the paper ("fibre") and how strongly it shows.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub texture: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub texture_opacity: Option<f32>,
    /// Press: the dot screen. A `dot_pitch` cell with a dot at each corner and
    /// the centre, at `dot_angle`; `dot_s`/`dot_m`/`dot_l` are diameters in pt.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dot_pitch: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dot_angle: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dot_s: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dot_m: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dot_l: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ink_photos: Option<String>,
    /// Stipple: the dithered picture band at the head of an entry.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub band: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub band_ink: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dither: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dither_dot: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub band_h: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub band_fade: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub motion: Option<String>,
    /// The monitor's layout on Apple: "broadsheet" (Press), "columns" (Stipple).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub desk: Option<String>,
}

impl Theme {
    /// Press's look: rules, quote bars and fills as a dot screen.
    pub fn is_press(&self) -> bool {
        self.dot_pitch.is_some()
    }
    /// Stipple's look: hairlines, a details row, the dithered band.
    pub fn is_stipple(&self) -> bool {
        self.band.is_some()
    }
}

#[derive(Deserialize)]
struct File {
    themes: Vec<Theme>,
}

const SOURCE: &str = include_str!("../../themes.json");

/// Every theme, in the order the pickers show them.
pub fn themes() -> Vec<Theme> {
    serde_json::from_str::<File>(SOURCE).map(|f| f.themes).unwrap_or_default()
}

/// A theme by id, else the first (Almanac).
pub fn theme(id: &str) -> Theme {
    let all = themes();
    all.iter().find(|t| t.id == id).cloned().unwrap_or_else(|| all[0].clone())
}

/// The dark partner a light theme switches to when the system goes dark.
pub fn dark_partner(id: &str) -> &'static str {
    match id {
        "marathon-day" => "marathon",
        "press" => "press-night",
        "stipple" => "stipple-night",
        _ => "cinema",
    }
}

/// `#RRGGBB` → (r, g, b).
pub fn rgb(hex: &str) -> Option<(u8, u8, u8)> {
    let h = hex.trim().trim_start_matches('#');
    if h.len() != 6 {
        return None;
    }
    let p = |i: usize| u8::from_str_radix(&h[i..i + 2], 16).ok();
    Some((p(0)?, p(2)?, p(4)?))
}

/// Linear blend of two colours, `t` from `a` (0) to `b` (1).
pub fn mix(a: (u8, u8, u8), b: (u8, u8, u8), t: f32) -> (u8, u8, u8) {
    let t = t.clamp(0.0, 1.0);
    let f = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t).round() as u8;
    (f(a.0, b.0), f(a.1, b.1), f(a.2, b.2))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn file_parses_and_has_every_theme() {
        let t = themes();
        let ids: Vec<&str> = t.iter().map(|t| t.id.as_str()).collect();
        assert_eq!(
            ids,
            vec![
                "almanac", "broadsheet", "linen", "cinema", "night", "marathon", "marathon-day",
                "press", "press-night", "stipple", "stipple-night"
            ]
        );
        for th in &t {
            for c in [&th.page, &th.ink, &th.muted, &th.faint, &th.line, &th.card, &th.accent] {
                assert!(rgb(c).is_some(), "{} has a bad colour {}", th.id, c);
            }
        }
        assert_eq!(theme("nope").id, "almanac");
        assert!(theme("cinema").dark);
        assert_eq!(mix((0, 0, 0), (255, 255, 255), 0.5), (128, 128, 128));
        assert_eq!(dark_partner("marathon-day"), "marathon");
        assert_eq!(dark_partner("press"), "press-night");
        assert_eq!(dark_partner("stipple"), "stipple-night");
    }

    #[test]
    fn press_and_stipple_carry_their_fields() {
        for id in ["press", "press-night"] {
            let t = theme(id);
            assert!(t.is_press() && !t.is_stipple());
            assert_eq!(t.display_font.as_deref(), Some("Zilla Slab"));
            assert_eq!((t.dot_pitch, t.dot_s, t.dot_m, t.dot_l), (Some(6.0), Some(1.1), Some(1.8), Some(2.8)));
            assert_eq!(t.texture.as_deref(), Some("fibre"));
        }
        assert_eq!(theme("press").texture_opacity, Some(0.09));
        assert_eq!(theme("press-night").texture_opacity, Some(0.07));
        for id in ["stipple", "stipple-night"] {
            let t = theme(id);
            assert!(t.is_stipple() && !t.is_press());
            assert_eq!((t.writing_font.as_str(), t.display_font.as_deref(), t.head_weight), ("Newsreader", None, 400));
            assert_eq!(t.dither.as_deref(), Some("bayer8"));
            assert_eq!((t.dither_dot, t.band_h, t.band_fade), (Some(2.0), Some(0.56), Some(0.3)));
            assert!(rgb(t.band.as_deref().unwrap()).is_some() && rgb(t.band_ink.as_deref().unwrap()).is_some());
        }
        assert_eq!(theme("stipple-night").band.as_deref(), Some("#212D2E"));
        assert_eq!(theme("press-night").desk.as_deref(), Some("broadsheet"));
        assert_eq!(theme("stipple").desk.as_deref(), Some("columns"));
        // The older looks have none of them.
        let a = theme("almanac");
        assert!(!a.is_press() && !a.is_stipple() && a.display_font.is_none());
        assert_eq!(theme("marathon").signal.as_deref(), Some("#C8FF00"));
    }
}

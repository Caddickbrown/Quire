//! Drawing the seven screens. One typeface, one accent, one rule under the
//! masthead; hairline section rules with a left label; keys in the accent
//! with muted labels, in the same order on every screen.

use crate::app::{day_label, noun, App, Hit, Modal, Pick, Screen};
use crate::editor::Pos;
use crate::md;
use crate::theme::{Look, Palette};
use quire_core::stats;
use quire_core::{unguard_body, Entry};
use ratatui::layout::Rect;
use ratatui::style::{Modifier, Style};
use ratatui::text::{Line, Span};
use ratatui::widgets::{Block, Clear, Paragraph};
use crossterm::event::{KeyCode, KeyEvent, KeyModifiers};
use ratatui::Frame;
use unicode_width::{UnicodeWidthChar, UnicodeWidthStr};

const WEEKDAYS: [&str; 7] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
const MONTHS_SHORT: [&str; 12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

pub fn draw(f: &mut Frame, app: &mut App) {
    app.hits.borrow_mut().clear();
    let area = f.area();
    // What is drawn and what the keys assume are the same window.
    app.width = area.width;
    app.height = area.height;
    let p = app.pal.clone();
    f.render_widget(Block::default().style(p.base()), area);
    if app.too_small() {
        // No key acts here either (`App::handle_key`), but ^c.
        put(f, Rect::new(0, 0, area.width, 1), Line::from(Span::styled("Quire needs a bigger window", p.muted())));
        return;
    }
    if app.screen == Screen::Write && !app.composer_fits() {
        // No room for the text and its caret: typing is not taken either.
        put(f, Rect::new(0, 0, area.width, 1), Line::from(Span::styled("Quire needs a bigger window to write in", p.muted())));
        put(f, Rect::new(0, 1, area.width, 1), Line::from(Span::styled("Your text is kept. esc goes back.", p.faint())));
        return;
    }
    let pad: u16 = 2;
    let inner = Rect::new(pad, 0, area.width.saturating_sub(pad * 2), area.height);
    let head = Rect::new(inner.x, 0, inner.width, 1);
    let rule_row = Rect::new(inner.x, 1, inner.width, 1);
    let body = Rect::new(inner.x, 3, inner.width, area.height.saturating_sub(5));
    let hint_row = Rect::new(inner.x, area.height - 1, inner.width, 1);

    match app.screen {
        Screen::Today => {
            let date = plain(Line::from(Span::styled(stats::long_date(&app.today), p.muted())));
            if shows_braille_mark(&p, area.width, area.height) {
                // Stipple: the mark in braille beside the masthead and the
                // figures, and the rule under them all.
                braille_mark(f, Rect::new(inner.x, 0, BRAILLE_W, BRAILLE_MARK.len() as u16), &p);
                masthead(f, app, Rect::new(inner.x + BRAILLE_W + 2, 0, inner.width.saturating_sub(BRAILLE_W + 2), 1), &p, "today", date);
                today(f, Rect::new(inner.x, 2, inner.width, area.height.saturating_sub(4)), app, BRAILLE_W);
            } else {
                masthead(f, app, head, &p, "today", date);
                rule(f, rule_row, &p);
                today(f, body, app, 0);
            }
            hints(f, app, hint_row, &p, &[("n", "new"), ("i", "inbox"), ("j", "journal"), ("/", "search"), ("r", "random"), ("l", "look back"), (",", "settings")], &[("?", "keys"), ("q", "quit")], Some(app.drafts().len()));
        }
        Screen::Inbox => {
            let n = app.drafts().len();
            let right = plain(Line::from(vec![Span::styled(format!("{}", n), p.bold()), Span::styled(if n == 1 { " draft   " } else { " drafts   " }, p.muted())]));
            masthead(f, app, head, &p, "inbox  ·  review", right);
            rule(f, rule_row, &p);
            browse(f, body, app);
            if app.read_selection().is_some() {
                hints(f, app, hint_row, &p, &[("y", "copy"), ("⇧ arrows", "more or less"), ("^a", "all")], &[("?", "keys"), ("esc", "clear")], None);
            } else if !filter_hint(f, app, hint_row, &p) {
                hints(f, app, hint_row, &p, &[("←→", "columns"), ("f", "file"), ("e", "edit"), ("*", "star"), ("t", "date & time"), ("d", "delete"), ("/", "filter"), ("space", "read on"), ("⇧←→", "select")], &[("?", "keys"), ("esc", "back")], None);
            }
        }
        Screen::Browse => {
            let crumb = match &app.browse.pick {
                Pick::Main => "journal".to_string(),
                Pick::All => "journal  ·  all".to_string(),
                Pick::Split(t) => format!("journal  ·  @{}", t),
            };
            masthead(f, app, head, &p, &crumb, picker_line(app));
            rule(f, rule_row, &p);
            browse(f, body, app);
            if app.read_selection().is_some() {
                hints(f, app, hint_row, &p, &[("y", "copy"), ("⇧ arrows", "more or less"), ("^a", "all")], &[("?", "keys"), ("esc", "clear")], None);
            } else if !filter_hint(f, app, hint_row, &p) {
                hints(f, app, hint_row, &p, &[("↵", "open"), ("← →", "columns"), ("↑↓", "move"), ("space", "read on"), ("/", "filter"), ("s", "journal"), ("u", "to inbox"), ("r", "random"), ("⇧←→", "select")], &[("?", "keys"), ("esc", "back")], None);
            }
        }
        Screen::Write => {
            let crumb = match &app.draft {
                Some(d) if d.filed => "editing".to_string(),
                Some(d) if d.ref_.is_some() => "draft".to_string(),
                _ => "new draft".to_string(),
            };
            let when = app.draft.as_ref().map(|d| format!("{}  ·  {}", stats::long_date(&d.ts[..10]), &d.ts[11..16])).unwrap_or_default();
            masthead(f, app, head, &p, &crumb, plain(Line::from(Span::styled(when, p.muted()))));
            rule(f, rule_row, &p);
            write(f, Rect::new(inner.x, 3, inner.width, area.height.saturating_sub(6)), app);
            if app.modal.is_none() {
                if app.draft.as_ref().is_some_and(|d| d.ed.has_selection()) {
                    hints(f, app, hint_row, &p, &[("^c", "copy"), ("^x", "cut"), ("⌫", "delete"), ("type", "replaces it"), ("⇧ arrows", "more or less")], &[("F1", "keys"), ("esc", "clear")], None);
                } else {
                    hints(f, app, hint_row, &p, &[("^j", "file"), ("^s", "save"), ("^t", "date & time"), ("^f", "focus"), ("^p", "prompt"), ("^o", "timer"), ("^b ^g", "bold · code"), ("↵↵", "ends a list"), ("⇧←→", "select")], &[("F1", "keys"), ("esc", "back")], None);
                }
            }
        }
        Screen::LookBack => {
            let years = stats::years(&app.entries, app.today[..4].parse().unwrap_or(2026));
            let mut right: Vec<Item> = Vec::new();
            for y in years.iter().take(6) {
                right.push((Span::styled(y.to_string(), if *y == app.year { p.bold() } else { p.muted() }), Some(Hit::Year(*y))));
                right.push((Span::styled("   ", p.muted()), None));
            }
            masthead(f, app, head, &p, "look back", right);
            rule(f, rule_row, &p);
            lookback(f, body, app);
            hints(f, app, hint_row, &p, &[("← →", "year"), ("j", "journal"), ("i", "inbox"), ("n", "new")], &[("?", "keys"), ("esc", "back")], None);
        }
        Screen::Settings => {
            masthead(f, app, head, &p, "settings", plain(Line::from(Span::styled(format!("Quire {} · saved as you change them", crate::VERSION), p.muted()))));
            rule(f, rule_row, &p);
            settings(f, body, app);
            hints(f, app, hint_row, &p, &[("← →", "change"), ("↑↓", "choose")], &[("?", "keys"), ("esc", "back")], None);
        }
        Screen::Search => {
            // Every match is counted; the list below holds the newest of them.
            let (n, shown) = (app.result_count(), app.results().len());
            let found = if app.query.is_empty() {
                String::new()
            } else if n > shown {
                format!("{} results · the newest {} listed", commas(n), shown)
            } else {
                format!("{} {}", n, noun(n, "result", "results"))
            };
            masthead(f, app, head, &p, "search", plain(Line::from(Span::styled(found, p.muted()))));
            rule(f, rule_row, &p);
            search(f, body, app);
            hints(f, app, hint_row, &p, &[("↵", "open"), ("↑↓", "results")], &[("F1", "keys"), ("esc", if app.query.is_empty() { "back" } else { "clear" })], None);
        }
    }
    // A reading of the folder that failed: the lists are an older reading,
    // and say so for as long as that is true. On the blank row under the rule.
    if let Some(e) = app.load_error() {
        let text = trunc(&format!("Can't read the whole journal, so this is how it stood before — {}", e), inner.width as usize);
        put(f, Rect::new(inner.x, 2, inner.width, 1), Line::from(Span::styled(text, p.accent())));
    }

    if let Some(m) = &app.modal {
        // Only the modal's answers are clickable while it is up.
        app.hits.borrow_mut().clear();
        let (enter, esc) = (Some(Hit::Key(KeyEvent::from(KeyCode::Enter))), Some(Hit::Key(KeyEvent::from(KeyCode::Esc))));
        let items: Vec<Item> = match m {
            Modal::Retime(v, target) => {
                // The entry it is for, by time and title (its date is the
                // value being typed), then the format if there is room left.
                let mut room = (hint_row.width as usize).saturating_sub(13 + 16 + 1 + 3 + 7 + 3 + 10);
                let mut items: Vec<Item> = vec![(Span::styled("Date & time  ", p.muted()), None)];
                if let Some(name) = target.as_ref().map(|t| t.name.split_once(' ').map(|n| n.1).unwrap_or(&t.name)) {
                    if room >= 12 {
                        let name = trunc(name, room.min(40) - 2);
                        room -= name.width() + 2;
                        items.push((Span::styled(format!("{}  ", name), p.faint()), None));
                    }
                }
                items.push((Span::styled(v.clone(), p.ink()), None));
                items.push((Span::styled("▏", p.accent()), None));
                items.push((Span::styled(if room >= 19 { "   YYYY-MM-DD HH:MM   " } else { "   " }, p.muted()), None));
                items.push((Span::styled("↵ apply", p.muted()), enter));
                items.push((Span::styled("   ", p.muted()), None));
                items.push((Span::styled("esc cancel", p.muted()), esc));
                items
            }
            Modal::Input { label, value, .. } => vec![
                (Span::styled(format!("{}  ", label), p.muted()), None),
                (Span::styled(value.clone(), p.ink()), None),
                (Span::styled("▏", p.accent()), None),
                (Span::styled("   ", p.muted()), None),
                (Span::styled("↵ ok", p.muted()), enter),
                (Span::styled("   ", p.muted()), None),
                (Span::styled("esc cancel", p.muted()), esc),
            ],
            Modal::Restore(names, i) => vec![
                (Span::styled("Restore  ", p.muted()), None),
                (Span::styled(format!("‹ {} ›", names.get(*i).map(|s| s.as_str()).unwrap_or("")), p.accent()), None),
                (Span::styled(format!("  {}/{}   ", i + 1, names.len()), p.faint()), None),
                (Span::styled("↵ restore", p.muted()), enter),
                (Span::styled("   ", p.muted()), None),
                (Span::styled("esc cancel", p.muted()), esc),
            ],
            Modal::Tags(groups, i) => vec![
                (Span::styled(format!("Tags {}/{}  ", i + 1, groups.len()), p.muted()), None),
                (Span::styled(groups.get(*i).map(|g| g.tags.iter().map(|(tag, count)| format!("{} ({})", tag, count)).collect::<Vec<_>>().join(", ")).unwrap_or_default(), p.accent()), None),
                (Span::styled("  ↑↓ group  ", p.muted()), None),
                (Span::styled("↵ merge…", p.muted()), enter),
                (Span::styled("  esc cancel", p.muted()), esc),
            ],
            Modal::Confirm { text, .. } => vec![
                // The answers always fit: the question gives way.
                (Span::styled(trunc(text, (hint_row.width as usize).saturating_sub(17)), p.ink()), None),
                (Span::styled("   ", p.ink()), None),
                (Span::styled("y", p.key()), Some(Hit::Key(KeyEvent::from(KeyCode::Char('y'))))),
                (Span::styled(" yes", p.muted()), Some(Hit::Key(KeyEvent::from(KeyCode::Char('y'))))),
                (Span::styled("   ", p.muted()), None),
                (Span::styled("n", p.key()), Some(Hit::Key(KeyEvent::from(KeyCode::Char('n'))))),
                (Span::styled(" no", p.muted()), Some(Hit::Key(KeyEvent::from(KeyCode::Char('n'))))),
            ],
        };
        f.render_widget(Block::default().style(p.base()), hint_row);
        put_items(f, app, hint_row, items);
    }
    hover_highlight(f, app);
    if let Some((msg, _, err)) = &app.toast {
        // Up to three rows, so the end of a long message (often the key to
        // press) is not cut off.
        let room = (inner.width as usize).saturating_sub(4).max(8);
        let mut rows = wrap_text(msg, room);
        if rows.len() > 3 {
            rows.truncate(3);
            rows[2] = trunc(&format!("{} …", rows[2]), room);
        }
        let w = (rows.iter().map(|l| l.width()).max().unwrap_or(0) as u16 + 4).min(inner.width);
        let st = if *err { Style::default().fg(p.on_accent).bg(p.accent) } else { Style::default().fg(p.fg).bg(p.card) };
        let n = rows.len() as u16;
        for (k, row) in rows.iter().enumerate() {
            let r = Rect::new(inner.x + inner.width.saturating_sub(w), (area.height - 3).saturating_sub(n - 1 - k as u16), w, 1);
            f.render_widget(Clear, r);
            put(f, r, Line::from(Span::styled(format!("  {:<pad$}  ", row, pad = (w as usize).saturating_sub(4)), st)));
        }
    }
    if app.help {
        app.hits.borrow_mut().clear(); // any click closes it
        help_overlay(f, area, app);
    }
}

/// Underline what a click under the pointer would press. Text areas are left
/// alone, and so is anything while a modal or the help overlay is up.
fn hover_highlight(f: &mut Frame, app: &App) {
    use ratatui::layout::Position;
    use ratatui::style::Modifier;
    let Some((x, y)) = app.hover else { return };
    if !app.mouse || app.help {
        return;
    }
    let Some(rect) = app.hit_rect_at(x, y) else { return };
    let area = f.area();
    let buf = f.buffer_mut();
    for yy in rect.y..(rect.y + rect.height).min(area.height) {
        for xx in rect.x..(rect.x + rect.width).min(area.width) {
            if let Some(c) = buf.cell_mut(Position::new(xx, yy)) {
                let st = c.style().add_modifier(Modifier::UNDERLINED);
                c.set_style(st);
            }
        }
    }
}

// ---------- furniture ----------

fn put(f: &mut Frame, r: Rect, line: Line) {
    if r.width == 0 || r.height == 0 {
        return;
    }
    f.render_widget(Paragraph::new(line), r);
}

fn put_lines(f: &mut Frame, r: Rect, lines: Vec<Line>) {
    if r.width == 0 || r.height == 0 {
        return;
    }
    f.render_widget(Paragraph::new(lines), r);
}

/// A span, and what clicking it does.
type Item<'a> = (Span<'a>, Option<Hit>);

fn plain(l: Line<'_>) -> Vec<Item<'_>> {
    l.spans.into_iter().map(|s| (s, None)).collect()
}

fn items_width(items: &[Item]) -> u16 {
    items.iter().map(|(s, _)| s.width() as u16).sum()
}

/// Draw a row of spans, recording each clickable one where it lands.
fn put_items(f: &mut Frame, app: &App, r: Rect, items: Vec<Item>) {
    let mut x = r.x;
    let end = r.x + r.width;
    for (s, h) in &items {
        let w = (s.width() as u16).min(end.saturating_sub(x));
        if let Some(h) = h {
            app.hit(Rect::new(x, r.y, w, 1), h.clone());
        }
        x += w;
    }
    put(f, r, Line::from(items.into_iter().map(|(s, _)| s).collect::<Vec<_>>()));
}

fn masthead(f: &mut Frame, app: &App, r: Rect, p: &Palette, crumb: &str, right: Vec<Item>) {
    let left = Line::from(vec![Span::styled("QUIRE", p.brand()), Span::styled(format!("  ·  {}", crumb), p.faint())]);
    put(f, r, left);
    app.hit(Rect::new(r.x, r.y, 5, 1), Hit::Home);
    let rw = items_width(&right);
    if rw + 10 < r.width {
        put_items(f, app, Rect::new(r.x + r.width - rw, r.y, rw, 1), right);
    }
}

/// The key a hint label stands for, when a click can press it.
fn hint_key(k: &str) -> Option<KeyEvent> {
    let mut cs = k.chars();
    match (cs.next()?, cs.next(), cs.next()) {
        _ if k == "esc" => Some(KeyEvent::from(KeyCode::Esc)),
        _ if k == "space" => Some(KeyEvent::from(KeyCode::Char(' '))),
        _ if k == "F1" => Some(KeyEvent::from(KeyCode::F(1))),
        ('↵', None, _) => Some(KeyEvent::from(KeyCode::Enter)),
        ('^', Some(c), None) => Some(KeyEvent::new(KeyCode::Char(c), KeyModifiers::CONTROL)),
        (c, None, _) if !c.is_whitespace() => Some(KeyEvent::from(KeyCode::Char(c))),
        _ => None,
    }
}

/// Quire's mark in braille dots (16×24), Stipple's Today header: drawn from
/// the dithered mark on the phone.
const BRAILLE_MARK: [&str; 6] = ["⣾⠒⠲⢤⡀⠀⠀⠀", "⣿⠛⠲⣄⠙⣆⠀⠀", "⣿⠙⣦⠈⡆⢸⠀⠀", "⣿⠋⢁⡼⠁⡞⠀⠀", "⣿⠉⣉⣠⠿⢅⠀⠀", "⠉⠉⠉⠀⠀⠀⠑⠄"];
const BRAILLE_W: u16 = 8;

/// Stipple's Today shows the braille mark from 80×24 up, unless
/// `QUIRE_ASCII=1` asks for plain characters.
fn shows_braille_mark(p: &Palette, w: u16, h: u16) -> bool {
    p.look == Look::Stipple && w >= 80 && h >= 24 && std::env::var("QUIRE_ASCII").map_or(true, |v| v != "1")
}

fn braille_mark(f: &mut Frame, r: Rect, p: &Palette) {
    let lines = BRAILLE_MARK.iter().map(|row| Line::from(Span::styled(row.to_string(), Style::default().fg(p.band_ink)))).collect();
    put_lines(f, r, lines);
}

/// Stipple's details row: Date │ Time │ Words │ Status, wrapped onto a second
/// line where the pane is too narrow for one.
fn details_rows(e: &Entry, p: &Palette, width: usize) -> Vec<Line<'static>> {
    let status = match (e.source.as_str(), &e.split) {
        ("inbox", _) => "Draft".to_string(),
        (_, Some(t)) => format!("Filed @{}", t),
        _ => "Filed".to_string(),
    };
    let date = stats::parse_date(&e.date).map(|d| d.format("%a %-d %b %Y").to_string()).unwrap_or_else(|| e.date.clone());
    let indent = "       ";
    let mut lines: Vec<Vec<Span<'static>>> = vec![vec![Span::styled(indent, p.ink())]];
    let mut used = 0usize;
    for (k, val) in [("Date", date), ("Time", e.time.clone()), ("Words", e.words.to_string()), ("Status", status)] {
        let cell = k.width() + 1 + val.width();
        if used > 0 && used + 5 + cell > width.saturating_sub(indent.len()) {
            lines.push(vec![Span::styled(indent, p.ink())]);
            used = 0;
        }
        let line = lines.last_mut().unwrap();
        if used > 0 {
            line.push(Span::styled("  │  ", p.line()));
            used += 5;
        }
        line.push(Span::styled(format!("{} ", k), p.muted()));
        line.push(Span::styled(val, p.ink()));
        used += cell;
    }
    lines.into_iter().map(Line::from).collect()
}

fn rule(f: &mut Frame, r: Rect, p: &Palette) {
    put(f, r, Line::from(Span::styled(p.rule(r.width as usize), p.line())));
}

fn section(label: &str, width: usize, p: &Palette) -> Line<'static> {
    let n = width.saturating_sub(label.width() + 3);
    Line::from(vec![Span::styled(label.to_string(), p.muted()), Span::styled(format!(" {}", p.rule(n)), p.line())])
}

fn hints(f: &mut Frame, app: &App, r: Rect, p: &Palette, left: &[(&str, &str)], right: &[(&str, &str)], inbox_count: Option<usize>) {
    // The right-hand keys first: they are how you get help and get out, and
    // the left-hand ones fit around them.
    let right_w: usize = right.iter().map(|(k, v)| k.width() + 1 + v.width()).sum::<usize>() + 3 * right.len().saturating_sub(1);
    let room = (r.width as usize).saturating_sub(right_w + 2);
    let mut l: Vec<Item> = Vec::new();
    let mut used = 0usize;
    for (k, v) in left {
        let h = hint_key(k).map(Hit::Key);
        let mut hint: Vec<Item> = vec![(Span::styled(k.to_string(), p.key()), h.clone())];
        if p.look == Look::Press && *v == "new" {
            // Press's one spot colour: the new-entry +.
            hint.push((Span::styled(" +", p.star()), h.clone()));
        }
        hint.push((Span::styled(format!(" {}", v), p.muted()), h.clone()));
        if *v == "inbox" {
            if let Some(n) = inbox_count {
                if n > 0 {
                    hint.push((Span::styled(format!(" {}", n), p.faint()), h));
                }
            }
        }
        // A whole hint or none of it: the row is never cut mid-word, and what
        // doesn't fit (from the right) is still in the help overlay.
        let w = items_width(&hint) as usize;
        if used + w > room {
            break;
        }
        used += w + 3;
        l.extend(hint);
        l.push((Span::styled("   ", p.muted()), None));
    }
    let mut rt: Vec<Item> = Vec::new();
    for (i, (k, v)) in right.iter().enumerate() {
        if i > 0 {
            rt.push((Span::styled("   ", p.muted()), None));
        }
        let h = hint_key(k).map(Hit::Key);
        rt.push((Span::styled(k.to_string(), p.key()), h.clone()));
        rt.push((Span::styled(format!(" {}", v), p.muted()), h));
    }
    let rw = items_width(&rt);
    let lw = items_width(&l).min(r.width.saturating_sub(rw + 2));
    put_items(f, app, Rect::new(r.x, r.y, lw, 1), l);
    if rw < r.width {
        put_items(f, app, Rect::new(r.x + r.width - rw, r.y, rw, 1), rt);
    }
}

fn two_sided(f: &mut Frame, r: Rect, left: Line, right: Line) {
    let rw = right.width() as u16;
    let lw = r.width.saturating_sub(rw + 2);
    put(f, Rect::new(r.x, r.y, lw, 1), left);
    if rw < r.width {
        put(f, Rect::new(r.x + r.width - rw, r.y, rw, 1), right);
    }
}

fn trunc(s: &str, w: usize) -> String {
    if s.width() <= w {
        return s.to_string();
    }
    let mut out = String::new();
    let mut used = 0;
    for c in s.chars() {
        let cw = c.width().unwrap_or(1);
        if used + cw > w.saturating_sub(1) {
            break;
        }
        out.push(c);
        used += cw;
    }
    out.push('…');
    out
}

fn commas(n: usize) -> String {
    let s = n.to_string();
    let mut out = String::new();
    for (i, c) in s.chars().enumerate() {
        if i > 0 && (s.len() - i).is_multiple_of(3) {
            out.push(',');
        }
        out.push(c);
    }
    out
}

fn short_num(n: usize) -> String {
    if n >= 1000 {
        format!("{:.1}k", n as f64 / 1000.0)
    } else {
        n.to_string()
    }
}

fn goal_bar(n: usize, goal: usize, p: &Palette) -> Vec<Span<'static>> {
    let cells = 10;
    let filled = ((n as f64 / goal.max(1) as f64) * cells as f64).round().min(cells as f64) as usize;
    vec![Span::styled("▰".repeat(filled), p.accent()), Span::styled("▱".repeat(cells - filled), p.line())]
}

fn title_of(e: &Entry) -> (String, bool) {
    if !e.title.is_empty() {
        (e.title.clone(), false)
    } else {
        let fl = unguard_body(&e.body).lines().find(|l| !l.trim().is_empty()).unwrap_or("").trim().to_string();
        if fl.is_empty() {
            ("untitled".into(), true)
        } else {
            (fl, true)
        }
    }
}

fn word_column_width(app: &App) -> usize {
    app.entries.iter().map(|e| e.words.to_string().len()).max().unwrap_or(1).max(3)
}

fn entry_meta(e: &Entry, p: &Palette, digits: usize) -> Line<'static> {
    let tag = trunc(e.tags.first().map(String::as_str).unwrap_or(""), 14);
    Line::from(vec![
        Span::styled(format!("{:<14}  ", tag), p.accent()),
        // "word " keeps the column as wide as "words", so the tags stay aligned.
        Span::styled(format!("{:>digits$} {}", e.words, noun(e.words, "word ", "words")), p.muted()),
    ])
}

fn entry_row<'a>(e: &Entry, p: &Palette, width: usize, show_date: bool, word_digits: usize) -> (Line<'a>, Line<'a>) {
    let (t, untitled) = title_of(e);
    let mut left: Vec<Span> = Vec::new();
    left.push(Span::styled(if show_date { format!("{} {}  ", e.date, e.time) } else { format!("{}  ", e.time) }, p.muted()));
    if e.starred {
        left.push(Span::styled("★ ", p.star()));
    }
    left.push(Span::styled(trunc(&t, width.saturating_sub(40)), if untitled { p.muted_italic() } else { p.ink() }));
    (Line::from(left), entry_meta(e, p, word_digits))
}

// ---------- screens ----------

/// Today. `lead` moves the figures right to make room for the braille mark
/// (Stipple), which then also takes the rule under them.
fn today(f: &mut Frame, r: Rect, app: &App, lead: u16) {
    let p = &app.pal;
    let w = r.width as usize;
    let fx = r.x + lead;
    let fw = r.width.saturating_sub(lead);
    let mut y = r.y;
    let max_y = r.y + r.height;
    // Roomy on a tall terminal, tight on a short one: every section still shows.
    let roomy = r.height >= 24;
    let gap: u16 = if roomy { 2 } else { 1 };
    let otd_rows = if roomy { 3 } else { 2 };
    let words = app.words_today();
    let goal = app.settings.word_goal();
    put(f, Rect::new(fx, y, fw, 1), Line::from(vec![Span::styled(format!("  {}", commas(words)), p.bold()), Span::styled(format!(" {} today", noun(words, "word", "words")), p.muted())]));
    y += 1;
    let mut bar = vec![Span::styled("  ", p.ink())];
    bar.extend(goal_bar(words, goal, p));
    bar.push(Span::styled(format!("  of {}", goal), p.muted()));
    put(f, Rect::new(fx, y, fw, 1), Line::from(bar));
    y += if lead > 0 { 1 } else { gap };
    let days = app.days_written();
    let streak = stats::current_streak(&days, &app.today);
    let drafts = app.drafts().len();
    let filed = app.journal();
    let first = filed.iter().map(|e| e.date.as_str()).min().map(|d| format!(" since {}", d.get(..7).unwrap_or(d))).unwrap_or_default();
    // The whole line or a shorter one, never one cut off mid-word: tighter
    // dots first (80 columns with a four-figure count), then without "since".
    let summary = |sep: &str, since: &str| {
        Line::from(vec![
            Span::styled(format!("  {}", streak), p.bold()),
            Span::styled(format!(" day streak{}", sep), p.muted()),
            Span::styled(format!("{}", drafts), p.bold()),
            Span::styled(format!(" {} in the inbox{}", noun(drafts, "draft", "drafts"), sep), p.muted()),
            Span::styled(commas(filed.len()), p.bold()),
            Span::styled(format!(" {}{}", noun(filed.len(), "entry", "entries"), since), p.muted()),
        ])
    };
    // Stipple divides the figures with │, as its details row does.
    let dot = if p.look == Look::Stipple { "│" } else { "·" };
    let (wide, tight, tightest) = (format!("   {}   ", dot), format!("  {}  ", dot), format!(" {} ", dot));
    let line = [(wide.as_str(), first.as_str()), (tight.as_str(), first.as_str()), (tight.as_str(), "")]
        .into_iter()
        .map(|(sep, since)| summary(sep, since))
        .find(|l| l.width() <= fw as usize)
        .unwrap_or_else(|| summary(&tightest, ""));
    put(f, Rect::new(fx, y, fw, 1), line);
    if lead > 0 {
        // Under the mark's last row.
        rule(f, Rect::new(r.x, y + 2, r.width, 1), p);
        y += 4;
    } else {
        y += gap + 1;
    }
    let otd = stats::on_this_day(&app.entries, &app.today);
    if y + 3 < max_y {
        put(f, Rect::new(r.x + 2, y, r.width - 2, 1), section("ON THIS DAY", w - 2, p));
        y += gap;
        if otd.is_empty() && p.look != Look::Stipple {
            put(f, Rect::new(r.x + 2, y, r.width - 2, 1), Line::from(Span::styled("Nothing yet from earlier years.", p.faint())));
            y += 1;
        }
        if p.look == Look::Stipple {
            y = timeline(f, Rect::new(r.x, y, r.width, max_y.saturating_sub(y)), app, &otd, otd_rows, roomy);
        } else {
            for e in otd.iter().take(otd_rows) {
                if y >= max_y {
                    break;
                }
                let (t, untitled) = title_of(e);
                let left = Line::from(vec![Span::styled(format!("  {}  ", e.date), p.accent()), Span::styled(trunc(&t, w.saturating_sub(30)), if untitled { p.muted_italic() } else { p.ink() })]);
                two_sided(f, Rect::new(r.x, y, r.width, 1), left, entry_meta(e, p, word_column_width(app)));
                app.hit(Rect::new(r.x, y, r.width, 1), Hit::Show(e.file.clone(), e.index));
                y += 1;
            }
        }
        y += gap;
    }
    if y + 4 < max_y {
        put(f, Rect::new(r.x + 2, y, r.width - 2, 1), section("A PROMPT", w - 2, p));
        y += gap;
        put(f, Rect::new(r.x + 2, y, r.width - 2, 1), Line::from(Span::styled(trunc(app.current_prompt(), w - 4), p.italic())));
        app.hit(Rect::new(r.x + 2, y, (app.current_prompt().width() as u16).min(r.width - 2), 1), Hit::Prompt);
        y += 1;
        put(f, Rect::new(r.x + 2, y, r.width - 2, 1), Line::from(Span::styled("↵ to start writing from it   ·   p for another", p.faint())));
        app.hit(Rect::new(r.x + 2, y, 26, 1), Hit::Prompt);
        app.hit(Rect::new(r.x + 2 + 33, y, 13, 1), Hit::Key(KeyEvent::from(KeyCode::Char('p'))));
        y += gap + 1;
    }
    if y + 2 < max_y {
        put(f, Rect::new(r.x + 2, y, r.width - 2, 1), section("INBOX", w - 2, p));
        y += gap;
        let ds = app.drafts();
        if ds.is_empty() {
            put(f, Rect::new(r.x + 2, y, r.width - 2, 1), Line::from(Span::styled("Empty. n starts a draft.", p.faint())));
        }
        for e in ds.iter() {
            if y >= max_y {
                break;
            }
            let (l, rt) = entry_row(e, p, w, true, word_column_width(app));
            let mut l2 = vec![Span::styled("  ", p.ink())];
            l2.extend(l.spans);
            two_sided(f, Rect::new(r.x, y, r.width, 1), Line::from(l2), rt);
            app.hit(Rect::new(r.x, y, r.width, 1), Hit::Edit(e.file.clone(), e.index));
            y += 1;
        }
    }
}

/// Stipple's On this day: a timeline, ● for today's newest entry and ○ for
/// each earlier year, joined by │ when there is room. Returns the next row.
fn timeline(f: &mut Frame, r: Rect, app: &App, otd: &[&Entry], rows: usize, roomy: bool) -> u16 {
    let p = &app.pal;
    let w = r.width as usize;
    let max_y = r.y + r.height;
    let today_entry = app.journal().into_iter().filter(|e| e.date == app.today).max_by(|a, b| a.ts.cmp(&b.ts));
    let mut marks: Vec<(bool, String, &Entry)> = Vec::new();
    if let Some(e) = today_entry {
        marks.push((true, "today".into(), e));
    }
    for e in otd.iter().take(rows) {
        marks.push((false, e.date.get(..4).unwrap_or(&e.date).to_string(), e));
    }
    let mut y = r.y;
    let n = marks.len();
    for (i, (filled, label, e)) in marks.into_iter().enumerate() {
        if y >= max_y {
            break;
        }
        let (t, untitled) = title_of(e);
        let dot = if filled { Span::styled("●", p.bold()) } else { Span::styled("○", p.muted()) };
        let left = Line::from(vec![
            Span::styled("  ", p.ink()),
            dot,
            Span::styled("  ", p.ink()),
            Span::styled(format!("{:<12}", label), if filled { p.bold() } else { p.ink() }),
            Span::styled(trunc(&t, w.saturating_sub(44)), if untitled { p.muted_italic() } else { p.ink() }),
        ]);
        two_sided(f, Rect::new(r.x, y, r.width, 1), left, entry_meta(e, p, word_column_width(app)));
        app.hit(Rect::new(r.x, y, r.width, 1), Hit::Show(e.file.clone(), e.index));
        y += 1;
        if roomy && i + 1 < n && y < max_y {
            put(f, Rect::new(r.x + 2, y, 1, 1), Line::from(Span::styled("│", p.line())));
            y += 1;
        }
    }
    if n == 0 && y < max_y {
        put(f, Rect::new(r.x + 2, y, r.width - 2, 1), Line::from(Span::styled("Nothing yet from earlier years.", p.faint())));
        y += 1;
    }
    y
}

/// The filter being typed, in place of the hints. False when not filtering.
fn filter_hint(f: &mut Frame, app: &App, r: Rect, p: &Palette) -> bool {
    let nav = app.nav();
    if nav.filtering {
        put(f, r, Line::from(vec![Span::styled("/ ", p.key()), Span::styled(nav.filter.clone(), p.ink()), Span::styled("▏", p.accent()), Span::styled("   type to filter   ↑↓ move   ↵ keep   esc clear", p.muted())]));
    }
    nav.filtering
}

fn picker_line(app: &App) -> Vec<Item<'static>> {
    let p = &app.pal;
    let mut v: Vec<Item> = Vec::new();
    let mark = |pick: Pick, label: String, count: Option<usize>| -> Vec<Item<'static>> {
        let h = Some(Hit::Pick(pick.clone()));
        let mut s = vec![];
        if app.browse.pick == pick {
            s.push((Span::styled("▌", p.accent()), h.clone()));
            s.push((Span::styled(label, p.bold()), h.clone()));
        } else {
            s.push((Span::styled(label, if count.is_some() { p.accent() } else { p.faint() }), h.clone()));
        }
        if let Some(c) = count {
            s.push((Span::styled(format!(" {}", c), p.faint()), h));
        }
        s.push((Span::styled("   ", p.muted()), None));
        s
    };
    v.extend(mark(Pick::Main, "Main".into(), None));
    for t in app.split_names() {
        let n = app.entries.iter().filter(|e| e.split.as_deref() == Some(t.as_str())).count();
        v.extend(mark(Pick::Split(t.clone()), format!("@{}", t), Some(n)));
    }
    v.extend(mark(Pick::All, "all".into(), None));
    v
}

/// A column of the browse view. The selected row of the column with focus
/// is a solid block behind a bar; in the others it is only a dim mark, so
/// what is picked there still shows without looking selected.
fn column<'a>(items: &[(String, usize)], sel: usize, active: bool, label: impl Fn(&str) -> String, width: usize, p: &Palette) -> Vec<Line<'a>> {
    let mut out = Vec::new();
    for (i, (k, n)) in items.iter().enumerate() {
        let is = i == sel;
        let count = format!("{}  ", n);
        let name = trunc(&label(k), width.saturating_sub(count.len() + 3));
        let padn = width.saturating_sub(2 + name.width() + count.len());
        let mut s: Vec<Span> = Vec::new();
        if is && active {
            let (g, gs) = p.focus_bar();
            let fill = p.focused();
            s.push(Span::styled(g, gs));
            s.push(Span::styled(" ", fill));
            s.push(Span::styled(name, fill.add_modifier(Modifier::BOLD)));
            s.push(Span::styled(" ".repeat(padn), fill));
            s.push(Span::styled(count, fill));
        } else {
            let (m, ms) = if is { p.unfocused_mark() } else { (" ", p.ink()) };
            s.push(Span::styled(m, ms));
            s.push(Span::styled(" ", p.ink()));
            s.push(Span::styled(name, p.ink()));
            s.push(Span::styled(" ".repeat(padn), p.ink()));
            s.push(Span::styled(count, p.muted()));
        }
        out.push(Line::from(s));
    }
    out
}

/// A column's header: `▸ NAME` in the accent, underlined, on the column with
/// focus; dim, in the same place, on the others.
fn column_header(title: &str, focused: bool, p: &Palette) -> Line<'static> {
    if focused {
        let (mark, name) = p.header_focused();
        Line::from(vec![Span::styled("▸ ", mark), Span::styled(title.to_string(), name)])
    } else {
        Line::from(vec![Span::styled("  ", p.header_idle()), Span::styled(title.to_string(), p.header_idle())])
    }
}

fn browse(f: &mut Frame, r: Rect, app: &App) {
    let p = &app.pal;
    let nav = app.nav();
    let inbox = app.screen == Screen::Inbox;
    let sel = app.browse_sel();
    let years = app.browse_years();
    let months = sel.year.as_deref().map(|y| app.browse_months(y)).unwrap_or_default();
    let days = match (&sel.year, &sel.month) {
        (Some(y), Some(m)) => app.browse_days(y, m),
        _ => vec![],
    };
    if years.is_empty() {
        let text = if nav.filtering { "Nothing matches that filter." } else if inbox { "Inbox is empty — nothing to review." } else { "No entries here yet." };
        put(f, Rect::new(r.x + 2, r.y + 1, r.width - 2, 1), Line::from(Span::styled(text, p.muted())));
        if inbox && !nav.filtering {
            put(f, Rect::new(r.x + 2, r.y + 3, r.width - 2, 1), Line::from(vec![Span::styled("n", p.key()), Span::styled(" starts a draft", p.muted())]));
        }
        return;
    }
    let wide = app.browse_wide();
    // Wide enough for the longest label and the biggest count, so neither is cut.
    let colw = |items: &[(String, usize)], label: u16| -> u16 {
        let digits = items.iter().map(|(_, n)| n.to_string().len()).max().unwrap_or(1) as u16;
        label + digits + 6
    };
    let (wy, wm, wd) = (colw(&years, 4), colw(&months, 9), colw(&days, 6));
    let sep = 3u16;
    let mut x = r.x;
    let h = r.height;
    let draw_col = |f: &mut Frame, col: usize, x: u16, w: u16, title: &str, lines: Vec<Line>, scroll_to: usize| {
        put(f, Rect::new(x, r.y, w, 1), column_header(title, nav.col == col, p));
        app.hit(Rect::new(x, r.y, w, h), Hit::Column(col));
        let avail = h.saturating_sub(2) as usize;
        let start = scroll_to.saturating_sub(avail.saturating_sub(1));
        let shown: Vec<Line> = lines.into_iter().skip(start).take(avail).collect();
        for k in 0..shown.len() {
            app.hit(Rect::new(x, r.y + 2 + k as u16, w, 1), Hit::Item(col, start + k));
        }
        put_lines(f, Rect::new(x, r.y + 2, w, avail as u16), shown);
    };
    // The rule between columns `left` and `left + 1`: brighter beside the
    // column with focus.
    let vline = |f: &mut Frame, x: u16, left: usize| {
        let st = if nav.col == left || nav.col == left + 1 { p.muted() } else { p.line() };
        for yy in r.y + 2..r.y + h {
            put(f, Rect::new(x + 1, yy, 1, 1), Line::from(Span::styled(p.vbar(), st)));
        }
    };
    // Narrow: the columns, or the entries once you've moved on to them.
    if wide || nav.col < 3 {
        draw_col(f, 0, x, wy, "YEAR", column(&years, nav.yi, nav.col == 0, |k| k.to_string(), wy as usize, p), nav.yi);
        x += wy;
        vline(f, x, 0);
        x += sep;
        draw_col(f, 1, x, wm, "MONTH", column(&months, nav.mi, nav.col == 1, |k| stats::month_name(k.parse().unwrap_or(1)).to_string(), wm as usize, p), nav.mi);
        x += wm;
        vline(f, x, 1);
        x += sep;
        draw_col(f, 2, x, wd, "DAY", column(&days, nav.di, nav.col == 2, day_label, wd as usize, p), nav.di);
        x += wd;
        if !wide {
            return;
        }
        vline(f, x, 2);
        x += sep;
    }
    let pw = (r.x + r.width).saturating_sub(x);
    let Some(date) = &sel.date else { return };
    let es = app.browse_day_entries(date);
    let mut lines: Vec<Line> = Vec::new();
    // Which entry each line belongs to, for clicks.
    let mut owner: Vec<usize> = Vec::new();
    // The body rows among the lines, for selecting with the mouse.
    let mut body_at: Vec<Option<(usize, BodyRow)>> = Vec::new();
    app.read_width.set(pw as usize);
    let mut sel_line = 0usize;
    for (i, e) in es.iter().enumerate() {
        let active = i == nav.ei;
        if active {
            sel_line = lines.len();
        }
        if i > 0 {
            lines.push(Line::from(Span::styled(format!("       {}", p.rule((pw as usize).saturating_sub(9))), p.line())));
        }
        let (t, untitled) = title_of(e);
        // With focus on the entries, the selected one's title row is a solid
        // block behind the bar, as in the columns; without it (the Inbox's
        // entry keys still act on it) only the dim mark.
        let focused = active && nav.col == 3;
        let marker = if focused {
            let (g, gs) = p.focus_bar();
            Span::styled(g, gs)
        } else if active {
            let (m, ms) = p.unfocused_mark();
            Span::styled(m, ms)
        } else {
            Span::styled(" ", p.ink())
        };
        let mut head = vec![marker, Span::styled(format!("{}  ", e.time), p.accent())];
        head.push(Span::styled(trunc(&t, (pw as usize).saturating_sub(12)), if untitled { p.muted_italic() } else { p.bold() }));
        if e.starred {
            head.push(Span::styled(" ★", p.star()));
        }
        if e.source == "inbox" && !inbox {
            head.push(Span::styled("  draft", p.faint()));
        }
        if focused {
            let fill = p.focused();
            let used: usize = head.iter().map(|s| s.content.width()).sum();
            for s in head.iter_mut().skip(1) {
                let bold = s.style.add_modifier.contains(Modifier::BOLD);
                s.style = if bold { fill.add_modifier(Modifier::BOLD) } else { fill };
            }
            head.push(Span::styled(" ".repeat((pw as usize).saturating_sub(used + 1)), fill));
        }
        lines.push(Line::from(head));
        if p.look == Look::Stipple {
            // Stipple's details row under the title, as on the phone.
            lines.extend(details_rows(e, p, pw as usize));
        }
        lines.push(Line::from(""));
        // As written: a line kept on disk with a guarding backslash reads without it.
        let text = unguard_body(&e.body);
        let body: Vec<&str> = text.split('\n').collect();
        // The selection is in the selected entry only, in the body's own text.
        let sel = if active { app.read_selection() } else { None };
        for br in body_rows(&body, pw as usize) {
            let src: Vec<char> = body[br.line].chars().collect();
            // A quote keeps its mark (and its theme's bar) on every line it wraps to.
            let mut seg: String = if br.prefix > 0 { "> ".to_string() } else { String::new() };
            seg.extend(src[br.start.min(src.len())..br.end.min(src.len())].iter());
            let mut chars = md::style_chars(&seg, p, false);
            md::quote_glyphs(&mut chars, p);
            // Stipple's “ opens a quote once; Press's bar runs down every line.
            if br.prefix > 0 && p.look == Look::Stipple && chars.first().map(|c| c.0) == Some('“') {
                chars[0].0 = ' ';
            }
            for (j, c) in chars.iter_mut().enumerate() {
                if j >= br.prefix && selected(sel, br.line, br.start + j - br.prefix) {
                    c.1 = p.selection(c.1);
                }
            }
            if br.last && break_selected(sel, br.line, src.len()) {
                chars.push((' ', p.selection(p.ink())));
            }
            let mut l = md::spans_of(&chars);
            l.spans.insert(0, Span::styled("       ", p.ink()));
            lines.push(l);
            body_at.resize(lines.len() - 1, None);
            body_at.push(Some((i, br)));
        }
        lines.push(Line::from(""));
        let mut meta = if p.look == Look::Stipple {
            // The words are in the details row; the tags close the entry.
            vec![Span::styled("       ", p.muted()), Span::styled(e.tags.join("  "), p.muted())]
        } else {
            vec![Span::styled(format!("       {} {}", e.words, noun(e.words, "word", "words")), p.muted())]
        };
        if !e.tags.is_empty() && p.look != Look::Stipple {
            meta.push(Span::styled("  ·  ", p.muted()));
            meta.push(Span::styled(e.tags.join(" "), p.accent()));
        }
        if inbox {
            meta.push(Span::styled(format!("  ·  → {}", app.destination_of(e)), p.faint()));
        }
        lines.push(Line::from(meta));
        owner.resize(lines.len(), i);
    }
    let avail = h.saturating_sub(2) as usize;
    // Where the selection puts the pane, then as far on as it has been read
    // (space, PgDn), stopping when the last row is in view.
    let base = if sel_line + 3 > avail { sel_line.saturating_sub(2) } else { 0 };
    let last_start = lines.len().saturating_sub(avail).max(base);
    let start = (base + nav.scroll.get()).min(last_start);
    nav.scroll.set(start - base);
    let file = es.first().map(|e| e.file.clone()).unwrap_or_default();
    let more = if start < last_start { "   space ↓ more" } else if start > base { "   PgUp ↑ back" } else { "" };
    two_sided(f, Rect::new(x, r.y, pw, 1), column_header(date, nav.col == 3, p), Line::from(vec![Span::styled(file, p.faint()), Span::styled(more, p.muted())]));
    app.hit(Rect::new(x, r.y, pw, h), Hit::Column(3));
    for (k, i) in owner.iter().skip(start).take(avail).enumerate() {
        app.hit(Rect::new(x, r.y + 2 + k as u16, pw, 1), Hit::Item(3, *i));
        if let Some(Some((i, br))) = body_at.get(start + k) {
            app.hit(Rect::new(x, r.y + 2 + k as u16, pw, 1), Hit::Read(*i, *br, x + 7));
        }
    }
    let shown: Vec<Line> = lines.into_iter().skip(start).take(avail).collect();
    put_lines(f, Rect::new(x, r.y + 2, pw, avail as u16), shown);
}

/// Soft-wrap plain text at spaces to `width` cells.
fn wrap_text(line: &str, width: usize) -> Vec<String> {
    let width = width.max(8);
    if line.is_empty() {
        return vec![String::new()];
    }
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut cur_w = 0;
    for word in line.split(' ') {
        let ww = word.width();
        if cur_w > 0 && cur_w + 1 + ww > width {
            out.push(std::mem::take(&mut cur));
            cur_w = 0;
        }
        if cur_w > 0 {
            cur.push(' ');
            cur_w += 1;
        }
        if ww > width {
            for c in word.chars() {
                let cw = c.width().unwrap_or(1);
                if cur_w + cw > width {
                    out.push(std::mem::take(&mut cur));
                    cur_w = 0;
                }
                cur.push(c);
                cur_w += cw;
            }
        } else {
            cur.push_str(word);
            cur_w += ww;
        }
    }
    out.push(cur);
    out
}

/// Where each row `wrap_text` makes of `line` sits in it: char ranges
/// `[start, end)`. Every row is a run of the line as written; the spaces a
/// wrap drops (at a break, or leading the line) fall between rows.
pub fn wrap_ranges(line: &str, width: usize) -> Vec<(usize, usize)> {
    let mut out = Vec::new();
    let mut at = 0usize; // bytes
    for seg in wrap_text(line, width) {
        let from = if seg.is_empty() { None } else { line[at..].find(seg.as_str()).map(|i| at + i) };
        let start_b = from.unwrap_or_else(|| at + line[at..].len() - line[at..].trim_start_matches(' ').len());
        let end_b = start_b + seg.len();
        let start = line[..start_b].chars().count();
        out.push((start, start + seg.chars().count()));
        at = end_b.min(line.len());
    }
    out
}

/// One row of an entry's body as the reading pane draws it: chars
/// `[start, end)` of body line `line`, after `prefix` cells that are not in
/// the text (the `> ` repeated on a quote's later rows).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BodyRow {
    pub line: usize,
    pub start: usize,
    pub end: usize,
    pub prefix: usize,
    /// The line's last row: a selection running on past it takes its break.
    pub last: bool,
}

/// The rows of an entry's body (its lines as `unguard_body` gives them) in
/// a reading pane `pane` cells wide, wrapped as they are drawn.
pub fn body_rows<S: AsRef<str>>(lines: &[S], pane: usize) -> Vec<BodyRow> {
    let mut out = Vec::new();
    for (n, line) in lines.iter().enumerate() {
        let line = line.as_ref();
        let first = out.len();
        match line.strip_prefix("> ") {
            Some(q) => {
                for (k, (a, b)) in wrap_ranges(q, pane.saturating_sub(10)).into_iter().enumerate() {
                    // The first row's `> ` is the line's own; later ones repeat it.
                    let (start, prefix) = if k == 0 { (0, 0) } else { (a + 2, 2) };
                    out.push(BodyRow { line: n, start, end: b + 2, prefix, last: false });
                }
            }
            None => {
                for (a, b) in wrap_ranges(line, pane.saturating_sub(8)) {
                    out.push(BodyRow { line: n, start: a, end: b, prefix: 0, last: false });
                }
            }
        }
        if let Some(r) = out[first..].last_mut() {
            r.last = true;
        }
    }
    out
}

/// Is char `col` of `line` inside the selection `sel` (start, end)?
fn selected(sel: Option<(Pos, Pos)>, line: usize, col: usize) -> bool {
    sel.is_some_and(|(a, b)| (line, col) >= a && (line, col) < b)
}

/// A selection that runs on past the end of `line` takes its line break:
/// drawn as one reversed cell after the line's last row.
fn break_selected(sel: Option<(Pos, Pos)>, line: usize, len: usize) -> bool {
    sel.is_some_and(|(a, b)| (line, len) >= a && line < b.0)
}

fn write(f: &mut Frame, r: Rect, app: &mut App) {
    let p = app.pal.clone();
    let width = app.editor_width();
    let suggestions = app.tag_suggestions();
    // No row is lit while ↵ would not take one (what is typed is a tag already).
    let tag_pick = if app.tag_accepts() { Some(app.tag_pick) } else { None };
    let focus = app.focus;
    let words_today = app.words_today();
    let goal = app.settings.word_goal();
    let timer = app.timer_left();
    let mut hits: Vec<(Rect, Hit)> = vec![(Rect::new(r.x, r.y, r.width, r.height.saturating_sub(2)), Hit::TextEnd)];
    let Some(d) = app.draft.as_mut() else { return };
    let left = r.x + (r.width.saturating_sub(width as u16)) / 2;
    let text_h = r.height.saturating_sub(2) as usize;
    let rows = d.ed.layout(width);
    d.ed.ensure_visible(&rows, text_h);
    let (pa, pb) = d.ed.paragraph();
    let caret_vi = d.ed.visual_index(&rows);
    let caret_row = caret_vi.and_then(|v| rows.get(v)).map(|r| r.row);
    let sel = d.ed.selection();
    let mut caret_pos: Option<(u16, u16)> = None;
    let mut line_after_title: Option<u16> = None;
    for (y, (vi, vr)) in (r.y..).zip(rows.iter().enumerate().skip(d.ed.scroll).take(text_h)) {
        let line = &d.ed.lines[vr.row];
        let chars: Vec<char> = line.chars().collect();
        let dim = focus && vr.row != 0 && !(vr.row >= pa && vr.row <= pb && pa > 0);
        let styled: Vec<(char, Style)> = if vr.row == 0 {
            chars.iter().map(|c| (*c, if dim { p.dimmed() } else { p.bold() })).collect()
        } else {
            let mut st = md::style_chars(line, &p, dim);
            // A quote away from the caret takes its theme's bar.
            if caret_row != Some(vr.row) {
                md::quote_glyphs(&mut st, &p);
            }
            st
        };
        // A tab already in an entry is one cell (the terminal would draw none).
        let mut seg: Vec<(char, Style)> = styled.into_iter().skip(vr.start).take(vr.end - vr.start).map(|(c, st)| (if c.is_control() { ' ' } else { c }, st)).collect();
        let last = rows.get(vi + 1).is_none_or(|n| n.row != vr.row);
        // The selection, in reverse video: it reads in every theme and in a
        // 16-colour terminal, whatever the colours are.
        for (j, c) in seg.iter_mut().enumerate() {
            if selected(sel, vr.row, vr.start + j) {
                c.1 = p.selection(c.1);
            }
        }
        if last && break_selected(sel, vr.row, chars.len()) {
            seg.push((' ', p.selection(p.ink())));
        }
        let mut l = md::spans_of(&seg);
        if vr.row == 0 && chars.is_empty() && caret_vi != Some(vi) {
            l = Line::from(Span::styled("Title — or leave it, and the first line will do", p.faint()));
        }
        put(f, Rect::new(left, y, width as u16, 1), l);
        hits.push((Rect::new(r.x, y, r.width, 1), Hit::Text(*vr, left, last)));
        if Some(vi) == caret_vi {
            let x = d.ed.visual_x(vr) as u16;
            caret_pos = Some((left + x.min(width as u16 - 1), y));
        }
        if vr.row == 0 && vr.end == chars.len() {
            line_after_title = Some(y + 1);
        }
    }
    // The rule under the title sits on the blank row that separates it from
    // the body. When that row has text (a paste into the title, a line joined
    // up with Backspace) the text is what shows, not a rule over its start.
    let gap_is_blank = d.ed.lines.get(1).is_none_or(|l| l.trim().is_empty());
    if let Some(ly) = line_after_title.filter(|_| gap_is_blank) {
        if ly < r.y + text_h as u16 {
            put(f, Rect::new(left, ly, 2, 1), Line::from(Span::styled("──", p.accent())));
        }
    }
    if let Some((cx, cy)) = caret_pos {
        f.set_cursor_position((cx, cy));
        if !suggestions.is_empty() {
            let w = suggestions.iter().map(|s| s.width()).max().unwrap_or(4) as u16 + 6;
            let hgt = suggestions.len() as u16;
            let px = cx.min((r.x + r.width).saturating_sub(w));
            let py = if cy + 1 + hgt <= r.y + r.height { cy + 1 } else { cy.saturating_sub(hgt) };
            let area = Rect::new(px, py, w, hgt);
            f.render_widget(Clear, area);
            let lines: Vec<Line> = suggestions
                .iter()
                .enumerate()
                .map(|(i, t)| {
                    let st = if Some(i) == tag_pick { Style::default().fg(p.on_accent).bg(p.accent) } else { Style::default().fg(p.fg).bg(p.card) };
                    Line::from(Span::styled(format!(" {:<w$} ", t, w = (w - 2) as usize), st))
                })
                .collect();
            put_lines(f, area, lines);
            for i in 0..hgt {
                hits.push((Rect::new(px, py + i, w, 1), Hit::Suggestion(i as usize)));
            }
        }
    }
    // status line
    let sy = r.y + r.height - 1;
    let mut st: Vec<Span> = vec![Span::styled(commas(words_today), p.bold()), Span::styled(format!(" {}   ", noun(words_today, "word", "words")), p.muted())];
    st.extend(goal_bar(words_today, goal, &p));
    st.push(Span::styled(format!("  {}", goal), p.muted()));
    if let Some((t, paused)) = timer {
        let secs = t.as_secs();
        st.push(Span::styled("   ·   ", p.muted()));
        st.push(Span::styled(if paused { "‖ " } else { "◔ " }, p.accent()));
        st.push(Span::styled(format!("{:02}:{:02} {}", secs / 60, secs % 60, if paused { "paused" } else { "left" }), p.muted()));
    }
    let mut right: Vec<Span> = Vec::new();
    if focus {
        right.push(Span::styled("focus on  ·  ", p.faint()));
    }
    if d.ed.dirty && d.save_error.is_some() {
        right.push(Span::styled(if d.ref_.is_some() { "not saved  ·  ^k keeps yours as a new draft" } else { "not saved" }, p.accent()));
    } else if d.ed.dirty {
        right.push(Span::styled("unsaved", p.faint()));
    } else if let Some(t) = &d.saved_at {
        right.push(Span::styled(format!("saved {}", t), p.faint()));
    } else if d.ref_.is_some() {
        right.push(Span::styled(d.ref_.as_ref().map(|r| r.0.clone()).unwrap_or_default(), p.faint()));
    } else {
        right.push(Span::styled("saves to the inbox", p.faint()));
    }
    two_sided(f, Rect::new(r.x, sy, r.width, 1), Line::from(st), Line::from(right));
    put(f, Rect::new(r.x, sy + 1, r.width, 1), Line::from(Span::styled(p.rule(r.width as usize), p.line())));
    for (rect, h) in hits {
        app.hit(rect, h);
    }
}

fn settings(f: &mut Frame, r: Rect, app: &App) {
    let p = app.pal.clone();
    // One line a row, a heading and a gap before each group. Scroll so the
    // chosen row stays in view.
    let mut lines: Vec<(Option<usize>, &str)> = Vec::new();
    for i in 0..App::SETTING_ROWS {
        if let Some((_, head)) = App::SETTING_GROUPS.iter().find(|(at, _)| *at == i) {
            if i > 0 {
                lines.push((None, ""));
            }
            lines.push((None, head));
        }
        lines.push((Some(i), ""));
    }
    let h = r.height as usize;
    let sel_line = lines.iter().position(|(i, _)| *i == Some(app.settings_i)).unwrap_or(0);
    let top = (sel_line + 1).saturating_sub(h);
    for (k, (row, head)) in lines.iter().skip(top).take(h).enumerate() {
        let y = r.y + k as u16;
        let rect = Rect::new(r.x, y, r.width, 1);
        let Some(i) = row else {
            if !head.is_empty() {
                put(f, rect, section(head, r.width as usize, &p));
            }
            continue;
        };
        let i = *i;
        let (label, value) = app.setting_value(i);
        let sel = i == app.settings_i;
        let shown = if App::setting_is_action(i) { value } else { format!("‹ {} ›", value) };
        let room = (r.width as usize).saturating_sub(22);
        let items: Vec<Item> = vec![
            (Span::styled(if sel { "▸ " } else { "  " }, p.accent()), Some(Hit::Setting(i))),
            (Span::styled(format!("{:<20}", label), if sel { p.bold() } else { p.ink() }), Some(Hit::Setting(i))),
            (Span::styled(trunc(&shown, room), if sel { p.accent() } else { p.muted() }), Some(Hit::Setting(i))),
        ];
        put_items(f, app, rect, items);
    }
}

fn lookback(f: &mut Frame, r: Rect, app: &App) {
    let p = &app.pal;
    let ys = stats::year_stats(&app.entries, app.year);
    let days = app.days_written();
    let streak = stats::current_streak(&days, &app.today);
    let (longest, span) = stats::longest_streak(&days);
    let all_filed = app.journal();
    let split = stats::split_stats(&app.entries, None);
    let total_words: usize = all_filed.iter().map(|e| e.words).sum();
    let total_days = all_filed.iter().map(|e| e.date.as_str()).collect::<std::collections::BTreeSet<_>>().len();
    let w = r.width as usize;
    let mut y = r.y;
    let span_txt = span.map(|(a, b)| format!("       longest {}, {} – {}", longest, a, b)).unwrap_or_default();
    let left = Line::from(vec![Span::styled(format!("  {}", streak), p.bold()), Span::styled(" day streak", p.muted()), Span::styled(span_txt, p.faint())]);
    let right = Line::from(vec![Span::styled(commas(total_words), p.bold()), Span::styled(format!(" {}", noun(total_words, "word", "words")), p.muted()), Span::styled(format!("   in {} {}, {} {}", commas(all_filed.len()), noun(all_filed.len(), "entry", "entries"), commas(total_days), noun(total_days, "day", "days")), p.faint())]);
    two_sided(f, Rect::new(r.x, y, r.width, 1), left, right);
    // Everything on this page is the main journal's. The split journals have
    // a line of their own under its totals: all of them as one figure each,
    // laid out as the line above so the two read as a pair. Not drawn when
    // there are none, and then the page is as it always was.
    if !split.is_empty() {
        y += 1;
        let names = split.names.iter().map(|n| format!("@{}", n)).collect::<Vec<_>>().join(" ");
        let right = Line::from(vec![
            Span::styled(commas(split.words), p.bold()),
            Span::styled(format!(" {}", noun(split.words, "word", "words")), p.muted()),
            Span::styled(format!("   in {} {}, {} {}", commas(split.entries), noun(split.entries, "entry", "entries"), commas(split.days), noun(split.days, "day", "days")), p.faint()),
        ]);
        let room = w.saturating_sub(right.width() + 4 + 19);
        let mut left = vec![Span::styled("  SPLIT JOURNALS", p.muted()), Span::styled(format!("  {}", split.names.len()), p.bold())];
        if names.width() <= room {
            left.push(Span::styled(format!("  {}", names), p.accent()));
        }
        two_sided(f, Rect::new(r.x, y, r.width, 1), Line::from(left), right);
    }
    y += 2;
    // The year as a heat strip: one column a week, Mon to Sun.
    put(f, Rect::new(r.x + 2, y, r.width - 2, 1), section(&format!("THE YEAR  {}", app.year), w - 2, p));
    y += 2;
    let jan1 = chrono::NaiveDate::from_ymd_opt(app.year, 1, 1).unwrap();
    let off = jan1.weekday().num_days_from_monday() as i64;
    // One column a week: 53 for most years, 54 for a leap year that starts on
    // a Sunday (2012, 2040), whose 31 December is alone in the last one.
    let dec31 = chrono::NaiveDate::from_ymd_opt(app.year, 12, 31).unwrap();
    let weeks = ((dec31 - jan1).num_days() + off) as usize / 7 + 1;
    let strip_w = weeks.min(w.saturating_sub(8));
    for (wd, name) in WEEKDAYS.iter().enumerate() {
        let mut spans: Vec<Span> = vec![Span::styled(format!("  {} ", name), p.faint())];
        for wk in 0..strip_w {
            let day_n = wk as i64 * 7 + wd as i64 - off;
            let date = jan1 + chrono::Duration::days(day_n);
            if date.year() != app.year || date.format("%Y-%m-%d").to_string() > app.today {
                spans.push(Span::styled(" ", p.ink()));
                continue;
            }
            let k = date.format("%Y-%m-%d").to_string();
            let words = ys.day_words.get(&k).copied().unwrap_or(0);
            let lv = ys.level(words) as usize;
            spans.push(Span::styled("▮", Style::default().fg(p.heat[lv])));
        }
        put(f, Rect::new(r.x, y, r.width, 1), Line::from(spans));
        y += 1;
    }
    let mut months = String::from("      ");
    let mut cursor = 0usize;
    for m in 1..=12u32 {
        let first = chrono::NaiveDate::from_ymd_opt(app.year, m, 1).unwrap();
        let col = ((first - jan1).num_days() + off) as usize / 7;
        if col >= strip_w {
            break;
        }
        while cursor < col {
            months.push(' ');
            cursor += 1;
        }
        months.push_str(MONTHS_SHORT[(m - 1) as usize]);
        cursor += 3;
    }
    put(f, Rect::new(r.x, y, r.width, 1), Line::from(Span::styled(months, p.faint())));
    y += 2;
    use chrono::Datelike;
    let two_col = w >= 96;
    let col_w = if two_col { (w - 4) / 2 } else { w - 2 };
    let x1 = r.x + 2;
    let x2 = r.x + 2 + col_w as u16 + 4;
    let max_y = r.y + r.height;
    // words a month
    let mut yy = y;
    if yy < max_y {
        put(f, Rect::new(x1, yy, col_w as u16, 1), section("WORDS A MONTH", col_w, p));
        yy += 2;
        let mmax = ys.month_words.iter().copied().max().unwrap_or(0).max(1);
        let bar_w = col_w.saturating_sub(16);
        let this_month = if app.year.to_string() == app.today[..4] { app.today[5..7].parse::<usize>().unwrap_or(0) } else { 0 };
        for (i, mw) in ys.month_words.iter().enumerate() {
            if yy >= max_y {
                break;
            }
            let n = ((*mw as f64 / mmax as f64) * bar_w as f64).round() as usize;
            let is_now = this_month == i + 1;
            let mut s = vec![Span::styled(format!("{}  ", MONTHS_SHORT[i]), p.faint()), Span::styled("▇".repeat(n), Style::default().fg(if is_now { p.accent } else { p.bar }))];
            if *mw > 0 {
                s.push(Span::styled(format!("  {}", short_num(*mw)), p.muted()));
            }
            if is_now {
                s.push(Span::styled(" so far", p.faint()));
            }
            put(f, Rect::new(x1, yy, col_w as u16, 1), Line::from(s));
            yy += 1;
        }
    }
    // tags and when
    let mut y2 = if two_col { y } else { yy + 1 };
    let xx = if two_col { x2 } else { x1 };
    if y2 < max_y {
        put(f, Rect::new(xx, y2, col_w as u16, 1), section("TAGS", col_w, p));
        y2 += 2;
        if ys.tags.is_empty() {
            put(f, Rect::new(xx, y2, col_w as u16, 1), Line::from(Span::styled("None this year.", p.faint())));
            y2 += 1;
        }
        for (t, n) in ys.tags.iter().take(6) {
            if y2 >= max_y {
                break;
            }
            two_sided(f, Rect::new(xx, y2, col_w as u16, 1), Line::from(Span::styled(format!("  {}", t), p.accent())), Line::from(Span::styled(format!("{}  ", n), p.muted())));
            y2 += 1;
        }
        y2 += 1;
    }
    if y2 + 2 < max_y {
        put(f, Rect::new(xx, y2, col_w as u16, 1), section("WHEN", col_w, p));
        y2 += 2;
        let total: usize = ys.hour_entries.iter().sum();
        let mornings: usize = ys.hour_entries[5..12].iter().sum();
        let pct = (mornings * 100).checked_div(total).unwrap_or(0);
        let best_wd = ys.weekday_entries.iter().enumerate().max_by_key(|(_, n)| **n).map(|(i, n)| (i, *n)).unwrap_or((0, 0));
        let bar = (pct as f64 / 100.0 * 12.0).round() as usize;
        let mut s = vec![Span::styled("  mornings ", p.faint()), Span::styled("▇".repeat(bar), p.accent()), Span::styled(format!(" {}%", pct), p.muted())];
        if best_wd.1 > 0 {
            s.push(Span::styled(format!("   {}s most", ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][best_wd.0]), p.faint()));
        }
        put(f, Rect::new(xx, y2, col_w as u16, 1), Line::from(s));
        y2 += 1;
        if y2 < max_y {
            put(f, Rect::new(xx, y2, col_w as u16, 1), Line::from(vec![Span::styled(format!("  {} {} · {} {} · {} starred", commas(ys.entries), noun(ys.entries, "entry", "entries"), ys.days, noun(ys.days, "day", "days"), ys.starred), p.muted())]));
        }
    }
}

fn search(f: &mut Frame, r: Rect, app: &App) {
    let p = &app.pal;
    let w = r.width as usize;
    put(f, Rect::new(r.x, r.y, r.width, 1), Line::from(vec![Span::styled("  / ", p.key()), Span::styled(app.query.clone(), p.ink()), Span::styled("▏", p.accent())]));
    put(f, Rect::new(r.x, r.y + 1, r.width, 1), Line::from(Span::styled("    words · \"exact phrase\" · @tag · before:2026-03 · after:2025 · has:image · is:starred", p.faint())));
    let res = app.results();
    let avail = (r.y + r.height).saturating_sub(r.y + 3) as usize;
    let start = app.search_i.saturating_sub(avail.saturating_sub(1));
    for (y, (i, e)) in (r.y + 3..).zip(res.iter().enumerate().skip(start).take(avail)) {
        let (l, rt) = entry_row(e, p, w, true, word_column_width(app));
        let mut l2 = vec![if i == app.search_i { Span::styled(format!("{} ", p.gutter().0), p.gutter().1) } else { Span::styled("  ", p.ink()) }];
        l2.extend(l.spans);
        let mut line = Line::from(l2);
        if i == app.search_i {
            line = line.style(p.selected_bg());
        }
        two_sided(f, Rect::new(r.x, y, r.width, 1), line, rt);
        app.hit(Rect::new(r.x, y, r.width, 1), Hit::Result(i));
    }
    if res.is_empty() && !app.query.trim().is_empty() {
        put(f, Rect::new(r.x + 2, r.y + 3, r.width - 2, 1), Line::from(Span::styled("Nothing found.", p.muted())));
    }
}

fn help_overlay(f: &mut Frame, area: Rect, app: &App) {
    let p = &app.pal;
    let rows: Vec<(&str, &str)> = match app.screen {
        Screen::Today => vec![("n", "new draft"), ("↵", "write from the prompt"), ("p", "another prompt"), ("i", "inbox"), ("j", "journal"), ("l", "look back"), ("/", "search"), ("r", "a random entry"), (",", "settings"), ("q", "quit")],
        Screen::Inbox => vec![("← →", "year · month · day · drafts (also h)"), ("↑ ↓", "move"), ("↵", "the next column, then edit the draft"), ("space", "read on down a long draft · PgUp back"), ("f", "file the marked draft"), ("e", "edit it"), ("/", "filter the column: ↑ ↓ ↵ esc"), ("*", "star"), ("t", "change its date and time"), ("d", "delete"), ("⇧ arrows", "select text in it; ^⇧/alt-⇧ ← → a word"), ("^a  y", "select all · copy (^c too)"), ("mouse", "drag selects; 2 clicks a word, 3 a line"), ("n", "new draft"), ("j l , r", "journal · look back · settings · random"), ("esc  q", "clear the selection, then back")],
        Screen::Browse => vec![("← →", "year · month · day · entries (also h)"), ("↑ ↓", "move"), ("e  ↵", "open (edit) the entry"), ("space", "read on down a long entry · PgUp back"), ("/", "filter the column: ↑ ↓ ↵ esc"), ("s", "main · split journals · all"), ("u", "return to the inbox"), ("*", "star"), ("t", "date and time"), ("d", "delete"), ("⇧ arrows", "select text in it; ^⇧/alt-⇧ ← → a word"), ("^a  y", "select all · copy (^c too)"), ("mouse", "drag selects; 2 clicks a word, 3 a line"), ("r", "random"), ("n", "new draft"), ("i l ,", "inbox · look back · settings"), ("esc  q", "clear the selection, then back")],
        Screen::Write => vec![("^j", "file to its day (or split journal)"), ("^s", "save now (it autosaves)"), ("^t", "date and time"), ("^f", "focus: dim all but this paragraph"), ("^p", "insert a prompt"), ("^o", "timer: start · pause · resume"), ("alt-o", "reset the timer"), ("^b ^g", "bold · code on the word"), ("^i", "italic, where the terminal can tell it from ↹"), ("@", "tags: ↑ ↓ choose, ↹ or ↵ takes, esc closes"), ("↹  ⇧↹", "indent · outdent a list item"), ("↵ ↵", "an empty item ends the list"), ("^w ^a ^e", "delete a word · start · end of the line"), ("alt-← →", "a word left · right (also ^← ^→)"), ("⇧ arrows", "select; ^⇧/alt-⇧ ← → a word; alt-a all"), ("^c ^x", "copy · cut (^c, nothing selected: quit)"), ("^v", "paste; a clipboard image is attached"), ("drop", "a photo or video on the window attaches it"), ("^d", "undo this visit's changes (new draft: delete)"), ("^k", "save refused: keep yours as a new draft"), ("esc", "clear the selection, else back (saved)"), ("^c", "quit (saved; twice if a save fails)")],
        Screen::LookBack => vec![("← →", "earlier · later year"), ("n", "new draft"), ("i j", "inbox · journal"), ("/ , r", "search · settings · random"), ("esc  q", "back")],
        Screen::Settings => vec![("↑ ↓", "choose a setting"), ("← →", "change it (also h l)"), ("↵  space", "the next value, or do it"), ("colours", "auto · full · 256: over SSH try full"), ("esc  q", "back")],
        Screen::Search => vec![("type", "to search"), ("↑ ↓", "results"), ("↵", "open"), ("^w ^u", "take back a word · the whole query"), ("esc", "clear, then back")],
    };
    let mut rows = rows;
    rows.push(("F2", if app.mouse { "mouse off (lets the terminal select)" } else { "mouse on: click, scroll, drag to select" }));
    if matches!(app.screen, Screen::Write | Screen::Browse | Screen::Inbox) {
        rows.push(("copies", "OSC 52; tmux needs set -g set-clipboard on"));
    }
    let w = 56u16.min(area.width - 4);
    let h = (rows.len() as u16 + 4).min(area.height);
    let x = (area.width - w) / 2;
    let y = (area.height.saturating_sub(h)) / 2;
    let r = Rect::new(x, y, w, h);
    f.render_widget(Clear, r);
    f.render_widget(Block::default().style(Style::default().bg(p.card)), r);
    let mut lines = vec![Line::from(Span::styled(format!("  KEYS  ·  {}", match app.screen {
        Screen::Today => "today",
        Screen::Inbox => "inbox",
        Screen::Browse => "journal",
        Screen::Write => "writing",
        Screen::LookBack => "look back",
        Screen::Search => "search",
        Screen::Settings => "settings",
    }), p.muted().bg(p.card))), Line::from("")];
    for (k, v) in rows {
        lines.push(Line::from(vec![Span::styled(format!("  {:<9}", k), p.key().bg(p.card)), Span::styled(v.to_string(), Style::default().fg(p.fg).bg(p.card))]));
    }
    lines.push(Line::from(Span::styled("  any key closes", p.faint().bg(p.card))));
    put_lines(f, r, lines);
}

#[cfg(test)]
mod tests {
    use super::*;
    use quire_core::{now_local, Journal, Settings};
    use ratatui::{backend::TestBackend, Terminal};

    #[test]
    fn today_aligns_tags_and_word_counts_across_digit_changes() {
        let temp = tempfile::tempdir().unwrap();
        let journal = Journal::open(temp.path());
        let ts = now_local();
        journal.new_draft(&ts, "First @same", false, &"word ".repeat(99)).unwrap();
        journal.new_draft(&ts, "Second @same", false, &"word ".repeat(100)).unwrap();
        let mut app = App::new(journal, Settings::default(), vec![], "almanac");
        let mut terminal = Terminal::new(TestBackend::new(100, 30)).unwrap();
        terminal.draw(|frame| draw(frame, &mut app)).unwrap();
        let buffer = terminal.backend().buffer();
        let rows = (0..30).map(|y| (0..100).map(|x| buffer[(x, y)].symbol()).collect::<String>())
            .filter(|row| row.contains("First @same") || row.contains("Second @same")).collect::<Vec<_>>();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].rfind("@same"), rows[1].rfind("@same"));
        assert_eq!(rows[0].find("words"), rows[1].find("words"));
        assert!(rows.iter().any(|row| row.contains(" 99 words")));
        assert!(rows.iter().any(|row| row.contains("100 words")));
    }

    /// The screen as rows of text, at `w` by `h`.
    fn screen(app: &mut App, w: u16, h: u16) -> Vec<String> {
        let mut terminal = Terminal::new(TestBackend::new(w, h)).unwrap();
        terminal.draw(|frame| draw(frame, app)).unwrap();
        let buffer = terminal.backend().buffer();
        (0..h).map(|y| (0..w).map(|x| buffer[(x, y)].symbol()).collect::<String>()).collect()
    }

    /// Each run of reverse-video cells on the screen, row by row.
    fn reversed_runs(app: &mut App, w: u16, h: u16) -> Vec<String> {
        let mut terminal = Terminal::new(TestBackend::new(w, h)).unwrap();
        terminal.draw(|frame| draw(frame, app)).unwrap();
        let buffer = terminal.backend().buffer();
        let mut runs = Vec::new();
        for y in 0..h {
            let mut cur = String::new();
            for x in 0..w {
                let c = &buffer[(x, y)];
                if c.modifier.contains(Modifier::REVERSED) {
                    cur.push_str(c.symbol());
                } else if !cur.is_empty() {
                    runs.push(std::mem::take(&mut cur));
                }
            }
            if !cur.is_empty() {
                runs.push(cur);
            }
        }
        runs
    }

    /// The cell where `needle` is drawn.
    fn cell_of(rows: &[String], needle: &str) -> (u16, u16) {
        for (y, row) in rows.iter().enumerate() {
            if let Some(i) = row.find(needle) {
                return (row[..i].chars().count() as u16, y as u16);
            }
        }
        panic!("{needle:?} is not on screen:\n{}", rows.join("\n"));
    }

    fn mouse(app: &mut App, kind: crossterm::event::MouseEventKind, (x, y): (u16, u16)) {
        app.handle_mouse(crossterm::event::MouseEvent { kind, column: x, row: y, modifiers: KeyModifiers::NONE });
    }

    #[test]
    fn the_composer_draws_its_selection_in_reverse_across_the_wrap() {
        let temp = tempfile::tempdir().unwrap();
        let body: Vec<String> = (1..=20).map(|i| format!("w{i:02}")).collect();
        for theme in ["almanac", "press", "stipple-night"] {
            let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], theme);
            app.start_draft("t", &body.join(" "));
            let d = app.draft.as_mut().unwrap();
            // "w17 w18 w19": the wrap (72 cells at 80 columns) falls after "w18 ".
            d.ed.select_range(2, 64, 75);
            assert_eq!(d.ed.selected_text().unwrap(), "w17 w18 w19");
            let runs = reversed_runs(&mut app, 80, 24);
            assert_eq!(runs, vec!["w17 w18 ".to_string(), "w19".to_string()], "{theme}");
            // Esc clears it, and the composer stays.
            app.handle_key(KeyEvent::from(KeyCode::Esc));
            assert!(reversed_runs(&mut app, 80, 24).is_empty());
            assert_eq!(app.screen, Screen::Write);
        }
    }

    #[test]
    fn the_composer_selects_with_a_drag_and_double_and_triple_clicks() {
        use crossterm::event::{MouseButton, MouseEventKind};
        let temp = tempfile::tempdir().unwrap();
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "almanac");
        app.start_draft("Title", "one two three four");
        let rows = screen(&mut app, 80, 24);
        let (x, y) = cell_of(&rows, "two");
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (x, y));
        mouse(&mut app, MouseEventKind::Drag(MouseButton::Left), (x + 7, y));
        assert_eq!(app.draft.as_ref().unwrap().ed.selected_text().as_deref(), Some("two thr"));
        assert_eq!(reversed_runs(&mut app, 80, 24), vec!["two thr".to_string()]);
        let (x, y) = cell_of(&rows, "four");
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (x + 1, y));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (x + 1, y));
        assert_eq!(app.draft.as_ref().unwrap().ed.selected_text().as_deref(), Some("four"));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (x + 1, y));
        assert_eq!(app.draft.as_ref().unwrap().ed.selected_text().as_deref(), Some("one two three four"));
        // Typing replaces it.
        app.handle_key(KeyEvent::from(KeyCode::Char('Z')));
        assert_eq!(app.draft.as_ref().unwrap().ed.lines[2], "Z");
    }

    /// The reading pane: a drag selects across the rows as they are wrapped,
    /// in reverse video, and what is selected is the entry's own text.
    #[test]
    fn an_entry_selects_by_mouse_across_its_wrapped_rows() {
        use crossterm::event::{MouseButton, MouseEventKind};
        let temp = tempfile::tempdir().unwrap();
        let line = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega";
        write_file(temp.path(), "journal/2026/10/10.md", &format!("[2026-10-10 08:00:00] Walk\n{line}\n\n> a quote that is long enough to wrap onto a second row of the pane\n"));
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "almanac");
        app.screen = Screen::Browse;
        app.browse.col = 3;
        let (w, h) = (100u16, 30u16);
        let rows = screen(&mut app, w, h);
        let (gy, sy) = (cell_of(&rows, "gamma").1, cell_of(&rows, "sigma").1);
        assert!(sy > gy, "the line wraps between the two words:\n{}", rows.join("\n"));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), cell_of(&rows, "gamma"));
        mouse(&mut app, MouseEventKind::Drag(MouseButton::Left), cell_of(&rows, "sigma"));
        let want = &line[line.find("gamma").unwrap()..line.find("sigma").unwrap()];
        assert_eq!(app.read_selected_text().as_deref(), Some(want), "the source text, not the wrapped rows");
        let runs = reversed_runs(&mut app, w, h);
        assert!(runs.iter().any(|r| r.starts_with("gamma")), "{runs:?}");
        assert!(!runs.iter().any(|r| r.contains("sigma") || r.contains("beta")), "{runs:?}");
        assert!(runs.iter().filter(|r| !r.contains("Walk")).count() >= 2, "one run per wrapped row: {runs:?}");
        // `y` copies exactly that.
        app.handle_key(KeyEvent::from(KeyCode::Char('y')));
        assert_eq!(app.last_copy.as_deref(), Some(want));
        // Two clicks take a word; three the line; on a quote's later row too.
        let at = cell_of(&rows, "theta");
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (at.0 + 2, at.1));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (at.0 + 2, at.1));
        assert_eq!(app.read_selected_text().as_deref(), Some("theta"));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (at.0 + 2, at.1));
        assert_eq!(app.read_selected_text().as_deref(), Some(line));
        let at = cell_of(&rows, "pane");
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (at.0 + 1, at.1 + 5));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (at.0 + 1, at.1));
        mouse(&mut app, MouseEventKind::Down(MouseButton::Left), (at.0 + 1, at.1));
        assert_eq!(app.read_selected_text().as_deref(), Some("pane"));
        // The hint bar says what can be done with it; Esc clears it first.
        let rows = screen(&mut app, w, h);
        assert!(rows[h as usize - 1].contains("y copy") && rows[h as usize - 1].contains("esc clear"), "{:?}", rows[h as usize - 1]);
        app.handle_key(KeyEvent::from(KeyCode::Esc));
        assert_eq!((app.screen, app.read_selection()), (Screen::Browse, None));
        assert!(reversed_runs(&mut app, w, h).iter().all(|r| r.contains("Walk")), "only the focused title row is reversed");
    }

    #[test]
    fn wrap_ranges_name_where_each_wrapped_row_sits_in_the_line() {
        for (line, width) in [("aaaa bbbb cccc dddd", 10), ("  lead  and   gaps between words here", 8), ("averyveryverylongwordthatsplits and more", 8), ("", 10), ("日本語のテキスト と 漢字", 8)] {
            let segs = wrap_text(line, width);
            let ranges = wrap_ranges(line, width);
            assert_eq!(segs.len(), ranges.len(), "{line:?}");
            let chars: Vec<char> = line.chars().collect();
            for (seg, (a, b)) in segs.iter().zip(&ranges) {
                assert_eq!(&chars[*a..*b].iter().collect::<String>(), seg, "{line:?}");
            }
        }
    }

    fn write_file(root: &std::path::Path, rel: &str, text: &str) {
        let p = root.join(rel);
        std::fs::create_dir_all(p.parent().unwrap()).unwrap();
        std::fs::write(p, text).unwrap();
    }

    #[test]
    fn stipple_draws_the_braille_mark_and_a_timeline() {
        let temp = tempfile::tempdir().unwrap();
        write_file(temp.path(), "journal/2026/10/12.md", "[2026-10-12 07:42:00] Lake before the light\nMist.\n");
        write_file(temp.path(), "journal/2025/10/12.md", "[2025-10-12 08:00:00] A walk by the canal\nx\n");
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "stipple");
        app.today = "2026-10-12".into();
        let rows = screen(&mut app, 100, 30);
        let all = rows.join("\n");
        assert!(rows[0].contains('⣾') && rows[0].contains("QUIRE"), "{all}");
        assert!(all.contains("●  today") && all.contains("○  2025"), "{all}");
        assert!(all.contains('│'), "{all}");
        // Too small for the mark: the one-line masthead.
        let rows = screen(&mut app, 79, 24);
        assert!(!rows.join("").contains('⣾'));
        // Other themes keep their own Today.
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "press");
        app.today = "2026-10-12".into();
        let all = screen(&mut app, 100, 30).join("\n");
        assert!(!all.contains('⣾') && all.contains('┄'), "{all}");
    }

    #[test]
    fn today_keeps_split_journals_out_of_on_this_day() {
        let temp = tempfile::tempdir().unwrap();
        write_file(temp.path(), "journal/2025/10/12.md", "[2025-10-12 08:00:00] A walk by the canal\nx\n");
        write_file(temp.path(), "split/work/2025/10/12.md", "[2025-10-12 09:00:00] Quarterly standup @work\nx\n");
        write_file(temp.path(), "split/work/2024/10/12.md", "[2024-10-12 09:00:00] Budget review @work\nx\n");
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec!["work".into()], "almanac");
        app.today = "2026-10-12".into();
        assert_eq!(app.entries.iter().filter(|e| e.source == "split").count(), 2, "the split journal is loaded");
        let rows = screen(&mut app, 100, 30).join("\n");
        assert!(rows.contains("ON THIS DAY") && rows.contains("A walk by the canal"), "{rows}");
        assert!(!rows.contains("Quarterly standup") && !rows.contains("Budget review"), "{rows}");
        // With only split entries on the day, there is nothing from earlier years.
        std::fs::remove_file(temp.path().join("journal/2025/10/12.md")).unwrap();
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec!["work".into()], "almanac");
        app.today = "2026-10-12".into();
        let rows = screen(&mut app, 100, 30).join("\n");
        assert!(rows.contains("Nothing yet from earlier years."), "{rows}");
    }

    /// Today and Look back count the main journal; the split journals have
    /// a line of their own on Look back, all of them together.
    #[test]
    fn split_journals_are_apart_from_the_figures_and_have_their_own_line() {
        let temp = tempfile::tempdir().unwrap();
        write_file(temp.path(), "journal/2026/10/10.md", "[2026-10-10 08:00:00] Main one\na b c\n");
        write_file(temp.path(), "journal/2026/10/11.md", "[2026-10-11 08:00:00] Main two\na b\n");
        write_file(temp.path(), "split/work/2026/10/11.md", "[2026-10-11 09:00:00] Standup @work\none two three four\n\n[2026-10-11 10:00:00] Retro @work\none two\n");
        write_file(temp.path(), "split/home/2026/10/12.md", "[2026-10-12 09:00:00] Shelves @home\none\n");
        let tags = vec!["work".to_string(), "home".to_string()];
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), tags.clone(), "almanac");
        app.today = "2026-10-12".into();
        app.year = 2026;
        let today = screen(&mut app, 100, 30);
        let line = today.iter().find(|r| r.contains("day streak")).unwrap();
        assert!(line.contains("2 day streak") && line.contains("2 entries since 2026-10"), "the split entry on the 12th is not the journal's: {line:?}");
        // Look back: the main journal's totals, then the split journals' as one.
        app.screen = Screen::LookBack;
        let look = screen(&mut app, 100, 30);
        let main = look.iter().find(|r| r.contains("day streak")).unwrap();
        assert!(main.contains("5 words") && main.contains("in 2 entries, 2 days"), "{main:?}");
        let split = look.iter().find(|r| r.contains("SPLIT JOURNALS")).expect("a line for the split journals");
        assert!(split.contains("SPLIT JOURNALS  2") && split.contains("@home @work"), "{split:?}");
        assert!(split.contains("7 words") && split.contains("in 3 entries, 2 days"), "{split:?}");
        let column = |row: &str| row.find(" words").map(|i| row[..i].chars().count());
        assert_eq!(column(main), column(split), "the two lines line up: {main:?} / {split:?}");
        assert!(look.iter().any(|r| r.contains("THE YEAR")) && look.iter().any(|r| r.contains("WORDS A MONTH")));
        // At 80 by 24 too, with the year still under it.
        let small = screen(&mut app, 80, 24);
        assert!(small.iter().any(|r| r.contains("SPLIT JOURNALS") && r.contains("in 3 entries, 2 days")), "{}", small.join("\n"));
        assert!(small.iter().any(|r| r.contains("WORDS A MONTH")), "{}", small.join("\n"));
        // Random stays in the main journal.
        for _ in 0..40 {
            app.random();
            assert_ne!(app.browse_sel().entry.map(|e| e.source), Some("split".to_string()));
        }
        // No split journals: no line, and the page is as it was.
        std::fs::remove_dir_all(temp.path().join("split")).unwrap();
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), tags, "almanac");
        app.today = "2026-10-12".into();
        app.year = 2026;
        app.screen = Screen::LookBack;
        let look = screen(&mut app, 100, 30);
        assert!(!look.iter().any(|r| r.contains("SPLIT JOURNALS")));
    }

    #[test]
    fn today_summary_is_never_cut_off_and_counts_one_as_one() {
        let temp = tempfile::tempdir().unwrap();
        let many: String = (0..1234).map(|i| format!("[2019-03-04 {:02}:{:02}:{:02}] e{i}\nx\n\n", i / 3600, i / 60 % 60, i % 60)).collect();
        write_file(temp.path(), "journal/2019/03/04.md", &many);
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "almanac");
        let rows = screen(&mut app, 80, 24);
        let line = rows.iter().find(|r| r.contains("day streak")).unwrap();
        assert!(line.contains("1,234 entries since 2019-03"), "whole at 80 columns: {line:?}");
        // One of each reads as one.
        let temp = tempfile::tempdir().unwrap();
        write_file(temp.path(), "journal/2019/03/04.md", "[2019-03-04 08:00:00] only\nword\n");
        let journal = Journal::open(temp.path());
        journal.new_draft(&now_local(), "", false, "one").unwrap();
        let mut app = App::new(journal, Settings::default(), vec![], "almanac");
        let rows = screen(&mut app, 100, 30).join("\n");
        assert!(rows.contains("1 word today") && rows.contains("1 draft in the inbox") && rows.contains("1 entry since 2019-03"), "{rows}");
        assert!(!rows.contains("1 words"), "{rows}");
    }

    /// Review of 14 November, T9: the hint row holds whole hints at any width.
    #[test]
    fn the_hint_row_is_never_cut_mid_word() {
        let temp = tempfile::tempdir().unwrap();
        let journal = Journal::open(temp.path());
        journal.new_draft(&now_local(), "A draft", false, "x").unwrap();
        let mut app = App::new(journal, Settings::default(), vec![], "almanac");
        // Every label a hint row can end on, per screen.
        let labels: [(Screen, &[&str]); 6] = [
            (Screen::Today, &["new", "inbox 1", "journal", "search", "random", "look back", "settings"]),
            (Screen::Inbox, &["columns", "file", "edit", "star", "date & time", "delete", "filter", "read on", "select"]),
            (Screen::Browse, &["open", "columns", "move", "read on", "filter", "journal", "to inbox", "random", "select"]),
            (Screen::Write, &["file", "save", "date & time", "focus", "prompt", "timer", "bold · code", "ends a list", "select"]),
            (Screen::LookBack, &["year", "journal", "inbox", "new"]),
            (Screen::Settings, &["change", "choose"]),
        ];
        for (s, ends) in labels {
            if s == Screen::Write {
                app.start_draft("", "");
            }
            app.screen = s;
            for w in 30..=130u16 {
                let rows = screen(&mut app, w, 24);
                let row = rows[23].trim_end().to_string();
                assert!(row.ends_with(if s == Screen::Today { "q quit" } else { "esc back" }), "{s:?} at {w}: the way out is always there: {row:?}");
                let left = row.rsplit_once(if s == Screen::Write { "F1 keys" } else { "? keys" }).map(|p| p.0.trim()).unwrap_or("");
                assert!(left.is_empty() || ends.iter().any(|e| left.ends_with(e)), "{s:?} at {w}: {row:?}");
            }
        }
        // At 80 columns Today says as much as fits and no half of the next.
        app.screen = Screen::Today;
        app.draft = None;
        let row = screen(&mut app, 80, 24)[23].clone();
        assert!(row.contains("r random      ") && !row.contains("l lo") && row.contains("? keys   q quit"), "{row:?}");
    }

    /// T2: a reading that failed is said on every screen until one works.
    #[test]
    fn an_unreadable_file_is_named_for_as_long_as_it_is_unreadable() {
        let temp = tempfile::tempdir().unwrap();
        write_file(temp.path(), "journal/2026/10/10.md", "[2026-10-10 08:00:00] Fine\nx\n");
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "almanac");
        std::fs::write(temp.path().join("journal/2026/10/10.md"), [0xff, 0xfe, 0x00, 0xc3]).unwrap();
        app.reload();
        app.toast = None; // the five-second toast has been and gone
        for s in [Screen::Today, Screen::Inbox, Screen::Browse, Screen::LookBack, Screen::Search, Screen::Settings] {
            app.screen = s;
            let rows = screen(&mut app, 100, 30);
            assert!(rows[2].contains("Can't read the whole journal") && rows[2].contains("journal/2026/10/10.md"), "{s:?}: {:?}", rows[2]);
        }
        write_file(temp.path(), "journal/2026/10/10.md", "[2026-10-10 08:00:00] Fine\nx\n");
        app.reload();
        assert!(screen(&mut app, 100, 30)[2].trim().is_empty());
    }

    /// T8: an entry longer than the pane can be read to its end.
    #[test]
    fn a_long_entry_is_read_on_with_space() {
        let temp = tempfile::tempdir().unwrap();
        let body: String = (1..=60).map(|i| format!("line number {i}\n\n")).collect();
        write_file(temp.path(), "journal/2026/10/10.md", &format!("[2026-10-10 08:00:00] Long one\n{body}"));
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "almanac");
        let key = |app: &mut App, c: KeyCode| app.handle_key(KeyEvent::from(c));
        for (w, h) in [(100u16, 30u16), (80, 24)] {
            app.screen = Screen::Browse;
            app.browse.col = 2;
            let _ = screen(&mut app, w, h);
            key(&mut app, KeyCode::Char(' '));
            assert_eq!(app.browse.col, 3, "space goes to the entries first");
            let top = screen(&mut app, w, h).join("\n");
            assert!(top.contains("line number 1") && !top.contains("line number 60") && top.contains("space ↓ more"), "{top}");
            let mut pages = 0;
            while !screen(&mut app, w, h).join("\n").contains("180 words") {
                key(&mut app, KeyCode::Char(' '));
                pages += 1;
                assert!(pages < 40, "never reached the end");
            }
            let end = screen(&mut app, w, h).join("\n");
            assert!(!end.contains("space ↓ more") && end.contains("PgUp ↑ back") && end.contains("180 words"), "{end}");
            // Past the end it stays put, and one PgUp is one page back.
            let at = app.browse.scroll.get();
            key(&mut app, KeyCode::PageDown);
            let _ = screen(&mut app, w, h);
            assert_eq!(app.browse.scroll.get(), at);
            key(&mut app, KeyCode::PageUp);
            assert!(!screen(&mut app, w, h).join("\n").contains("180 words"));
            // Moving the selection starts from the top again.
            key(&mut app, KeyCode::Left);
            assert_eq!(app.browse.scroll.get(), 0);
        }
    }

    /// No size panics, and none draws outside itself: every screen, with and
    /// without a question, the help and a toast, from 1×1 up.
    #[test]
    fn every_screen_draws_at_every_size() {
        let temp = tempfile::tempdir().unwrap();
        let body: String = (1..=30).map(|i| format!("a line of body text, number {i}, with a @tag and **bold**\n")).collect();
        write_file(temp.path(), "journal/2025/10/12.md", &format!("[2025-10-12 08:00:00] A walk by the canal *\n{body}\n[2025-10-12 09:00:00]\nuntitled\n"));
        write_file(temp.path(), "split/work/2024/02/29.md", "[2024-02-29 09:00:00] Budget review @work\nx\n");
        let journal = Journal::open(temp.path());
        journal.new_draft(&now_local(), "A draft with a long title that will need cutting somewhere", false, &body).unwrap();
        let mut app = App::new(journal, Settings::default(), vec!["work".into()], "almanac");
        app.today = "2026-10-12".into();
        app.query = "a".into();
        // Every width up to the narrowest that draws and a little past it,
        // then every fifth; every height at the widths where the layout changes.
        let sizes: Vec<(u16, u16)> = (1..=130u16).filter(|w| *w <= 40 || w % 5 == 0).flat_map(|w| [1u16, 5, 6, 9, 24, 40].map(|h| (w, h)))
            .chain((1..=45u16).flat_map(|h| [1u16, 29, 30, 80, 96, 130].map(|w| (w, h)))).collect();
        for s in [Screen::Today, Screen::Inbox, Screen::Browse, Screen::Write, Screen::LookBack, Screen::Search, Screen::Settings] {
            app.screen = s;
            app.draft = None;
            if s == Screen::Write {
                app.start_draft("A title", &body);
                app.screen = s;
            }
            for col in if matches!(s, Screen::Inbox | Screen::Browse) { vec![0, 3] } else { vec![0] } {
                app.inbox.col = col;
                app.browse.col = col;
                for extra in 0..4 {
                    app.modal = (extra == 1).then(|| Modal::Confirm { text: "Delete the entry 2025-10-12 08:00 “A walk by the canal”?".into(), action: crate::app::Confirm::Cleanup });
                    app.help = extra == 2;
                    app.toast = (extra == 3).then(|| ("A long message that says what happened and which key to press about it, twice over. ".repeat(3), std::time::Instant::now(), true));
                    for (w, h) in &sizes {
                        let rows = screen(&mut app, *w, *h);
                        assert_eq!(rows.len(), *h as usize, "{s:?} {w}×{h}");
                    }
                }
            }
        }
    }

    #[test]
    fn text_on_the_row_under_the_title_is_not_drawn_over() {
        let temp = tempfile::tempdir().unwrap();
        let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], "almanac");
        app.start_draft("", "");
        let rows = screen(&mut app, 100, 30).join("\n");
        assert!(rows.contains("──"), "the rule sits under an empty title");
        // Two lines pasted into the title: the second is on the row the rule uses.
        app.handle_paste("First line\nsecond line".into());
        let rows = screen(&mut app, 100, 30);
        assert!(rows.iter().any(|r| r.contains("second line")), "{}", rows.join("\n"));
        assert!(!rows.iter().any(|r| r.contains("──cond line")), "{}", rows.join("\n"));
    }

    /// Dan, 8 Dec: both columns drew the same ▌ on their selected row and only
    /// bold told them apart. The column with focus has `▸ NAME` underlined and
    /// its selection as a reversed block behind an accent bar; the others keep
    /// a plain ink bar on their selection with no fill (a bar read better
    /// than `›`, Dan 8 Dec). Reverse video, underline and the glyphs carry it with no
    /// colour at all, so it holds in a plain theme as in a coloured one, in 24
    /// bits and in 256.
    #[test]
    fn the_column_with_focus_is_drawn_unlike_the_others() {
        use ratatui::buffer::Buffer;
        let temp = tempfile::tempdir().unwrap();
        write_file(temp.path(), "journal/2026/12/11.md", "[2026-12-11 07:42:00] Frost on the fence\nCold and bright.\n");
        write_file(temp.path(), "journal/2026/08/14.md", "[2026-08-14 21:10:00] Late swim\nWarm water.\n");
        let find = |b: &Buffer, y: u16, text: &str| -> u16 {
            let row: Vec<&str> = (0..b.area.width).map(|x| b[(x, y)].symbol()).collect();
            (0..row.len()).find(|&x| row[x..].concat().starts_with(text)).unwrap_or_else(|| panic!("{text:?} not on row {y}: {}", row.concat())) as u16
        };
        let row = |b: &Buffer, y: u16| (0..b.area.width).map(|x| b[(x, y)].symbol()).collect::<String>();
        for theme in ["broadsheet", "stipple-night", "almanac", "night", "press"] {
            for truecolor in [true, false] {
                let mut app = App::new(Journal::open(temp.path()), Settings::default(), vec![], theme);
                app.pal = crate::theme::Palette::from_theme(&quire_core::themes::theme(theme), truecolor);
                app.screen = Screen::Browse;
                let ctx = format!("{theme}, truecolor {truecolor}");
                for (col, on, off) in [(2usize, ("DAY", "Fri 11"), ("MONTH", "December")), (1, ("MONTH", "December"), ("DAY", "Fri 11"))] {
                    app.browse.col = col;
                    let mut terminal = Terminal::new(TestBackend::new(110, 14)).unwrap();
                    terminal.draw(|frame| draw(frame, &mut app)).unwrap();
                    let b = terminal.backend().buffer().clone();
                    let (head, sel) = (3u16, 5u16);
                    // Headers: the marker, the underline, and a colour of their own.
                    assert!(row(&b, head).contains(&format!("▸ {}", on.0)), "{ctx}: {}", row(&b, head));
                    assert!(!row(&b, head).contains(&format!("▸ {}", off.0)), "{ctx}: {}", row(&b, head));
                    let (hon, hoff) = (b[(find(&b, head, on.0), head)].style(), b[(find(&b, head, off.0), head)].style());
                    assert!(hon.add_modifier.contains(Modifier::UNDERLINED | Modifier::BOLD), "{ctx}");
                    assert!(!hoff.add_modifier.contains(Modifier::UNDERLINED), "{ctx}");
                    assert_ne!(hon.fg, hoff.fg, "{ctx}: the headers are the same colour");
                    // Selected rows: a reversed block behind ▌, against a plain ink ▌ and no fill.
                    let (xon, xoff) = (find(&b, sel, on.1), find(&b, sel, off.1));
                    let (son, soff) = (b[(xon, sel)].style(), b[(xoff, sel)].style());
                    assert!(son.add_modifier.contains(Modifier::REVERSED), "{ctx}: {son:?}");
                    assert!(!soff.add_modifier.contains(Modifier::REVERSED), "{ctx}: {soff:?}");
                    assert_eq!(b[(xon - 2, sel)].symbol(), "▌", "{ctx}: {}", row(&b, sel));
                    assert_eq!(b[(xoff - 2, sel)].symbol(), "▌", "{ctx}: {}", row(&b, sel));
                    assert_eq!(b[(xoff - 2, sel)].style().fg, Some(app.pal.fg), "{ctx}: the unfocused bar is in the ink");
                    assert_eq!(b[(xon - 2, sel)].style().fg, Some(app.pal.accent), "{ctx}: the focused bar is in the accent");
                    assert_eq!(soff.bg, Some(app.pal.bg), "{ctx}: the unfocused selection has no fill");
                    // In the colours as drawn (REVERSED swaps them), the block is
                    // the accent and its text is not.
                    assert_eq!((son.bg, son.fg), (Some(app.pal.on_accent), Some(app.pal.accent)), "{ctx}");
                    assert_ne!(app.pal.on_accent, app.pal.accent, "{ctx}");
                }
                // On the entries: their date header and title row take the focus,
                // and the day column keeps only its plain bar.
                app.browse.col = 3;
                let mut terminal = Terminal::new(TestBackend::new(110, 14)).unwrap();
                terminal.draw(|frame| draw(frame, &mut app)).unwrap();
                let b = terminal.backend().buffer().clone();
                assert!(row(&b, 3).contains("▸ 2026-12-11") && !row(&b, 3).contains("▸ DAY"), "{ctx}: {}", row(&b, 3));
                let x = find(&b, 5, "Frost");
                assert!(b[(x, 5)].style().add_modifier.contains(Modifier::REVERSED), "{ctx}");
                assert_eq!(b[(find(&b, 5, "Fri 11") - 2, 5)].symbol(), "▌", "{ctx}: {}", row(&b, 5));
                assert!(!b[(find(&b, 5, "Fri 11"), 5)].style().add_modifier.contains(Modifier::REVERSED), "{ctx}");
            }
        }
    }
}

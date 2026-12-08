//! Copying out of Quire. A terminal app over SSH has no clipboard of its own,
//! so the text goes to the terminal as an OSC 52 sequence, which the terminal
//! on the writer's own computer puts on its clipboard. Where there is a
//! display here too (Quire run on the desktop), arboard sets that clipboard
//! as well.

use base64::Engine;

/// The most a copy carries: terminals cap OSC 52 (some near 100 KB), and a
/// sequence past theirs is dropped whole, without a word.
pub const MAX_COPY_BYTES: usize = 100_000;

/// `text` cut to `MAX_COPY_BYTES` at a character boundary, and whether it was cut.
pub fn cap(text: &str) -> (&str, bool) {
    if text.len() <= MAX_COPY_BYTES {
        return (text, false);
    }
    let mut end = MAX_COPY_BYTES;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    (&text[..end], true)
}

/// The OSC 52 sequence that puts `text` on the clipboard: `ESC ] 52 ; c ;
/// <base64> BEL`.
pub fn osc52(text: &str) -> String {
    format!("\x1b]52;c;{}\x07", base64::engine::general_purpose::STANDARD.encode(text.as_bytes()))
}

/// Why a copy may not have arrived, from what the environment says about the
/// terminal. `tmux_clipboard` is tmux's `set-clipboard` option when inside
/// tmux (`None` outside it).
pub fn hint_for(tmux_clipboard: Option<&str>, term_program: Option<&str>, term: Option<&str>, in_screen: bool) -> Option<&'static str> {
    if let Some(v) = tmux_clipboard {
        if v.trim() != "on" {
            return Some("in tmux, copying needs: set -g set-clipboard on");
        }
        return None;
    }
    if in_screen {
        return Some("GNU screen may not pass the copy on to the terminal");
    }
    if term == Some("linux") {
        return Some("the Linux console has no clipboard to copy to");
    }
    if term_program == Some("Apple_Terminal") {
        return Some("Terminal.app may not take copies from apps; iTerm2, Ghostty, kitty and WezTerm do");
    }
    None
}

/// `hint_for` this process's environment, worked out once.
#[cfg(not(test))]
pub fn hint() -> Option<&'static str> {
    use std::sync::OnceLock;
    static HINT: OnceLock<Option<&'static str>> = OnceLock::new();
    *HINT.get_or_init(|| {
        let env = |k: &str| std::env::var(k).ok().filter(|v| !v.is_empty());
        let tmux = env("TMUX").map(|_| {
            std::process::Command::new("tmux")
                .args(["show", "-gv", "set-clipboard"])
                .output()
                .ok()
                .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
                .unwrap_or_default()
        });
        hint_for(tmux.as_deref(), env("TERM_PROGRAM").as_deref(), env("TERM").as_deref(), env("STY").is_some())
    })
}

#[cfg(test)]
pub fn hint() -> Option<&'static str> {
    None
}

/// Is there a display on this machine for arboard to use? Not over a plain
/// SSH session (the clipboard there would be the server's, if any).
#[cfg(not(test))]
fn local_display() -> bool {
    let set = |k: &str| std::env::var(k).is_ok_and(|v| !v.is_empty());
    if cfg!(target_os = "macos") || cfg!(windows) {
        return !set("SSH_CONNECTION") && !set("SSH_TTY");
    }
    set("DISPLAY") || set("WAYLAND_DISPLAY")
}

/// Send `text` to the clipboard: OSC 52 to the terminal, and arboard where
/// there is a local display. True when arboard took it (so it is surely on a
/// clipboard, whatever the terminal does with OSC 52).
#[cfg(not(test))]
pub fn to_system(text: &str) -> bool {
    use std::io::{IsTerminal, Write};
    let mut out = std::io::stdout();
    if out.is_terminal() {
        let _ = out.write_all(osc52(text).as_bytes());
        let _ = out.flush();
    }
    if !local_display() {
        return false;
    }
    // Kept for the life of the process: on X11 the copied text is served by
    // the clipboard object, and goes when it is dropped.
    use std::sync::Mutex;
    static BOARD: Mutex<Option<arboard::Clipboard>> = Mutex::new(None);
    let mut board = BOARD.lock().unwrap_or_else(|p| p.into_inner());
    if board.is_none() {
        *board = arboard::Clipboard::new().ok();
    }
    board.as_mut().is_some_and(|b| b.set_text(text.to_string()).is_ok())
}

/// Tests never touch the real clipboard or write to the terminal.
#[cfg(test)]
pub fn to_system(_text: &str) -> bool {
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_osc52_sequence_is_base64_between_the_right_bytes() {
        assert_eq!(osc52("hello"), "\x1b]52;c;aGVsbG8=\x07");
        assert_eq!(osc52(""), "\x1b]52;c;\x07");
        // Non-ASCII goes as its UTF-8 bytes.
        assert_eq!(osc52("é"), "\x1b]52;c;w6k=\x07");
        let seq = osc52("line one\nline two");
        let inner = seq.strip_prefix("\x1b]52;c;").and_then(|s| s.strip_suffix('\x07')).unwrap();
        let back = base64::engine::general_purpose::STANDARD.decode(inner).unwrap();
        assert_eq!(back, b"line one\nline two");
        assert!(!inner.contains('\n'), "no line breaks inside the sequence");
    }

    #[test]
    fn copies_are_capped_on_a_character_boundary() {
        let small = "abc";
        assert_eq!(cap(small), ("abc", false));
        let big = "é".repeat(MAX_COPY_BYTES); // two bytes each
        let (cut, was) = cap(&big);
        assert!(was);
        assert!(cut.len() <= MAX_COPY_BYTES && cut.len() > MAX_COPY_BYTES - 2);
        assert!(cut.chars().all(|c| c == 'é'));
    }

    #[test]
    fn hints_name_the_terminals_that_may_drop_a_copy() {
        assert_eq!(hint_for(None, Some("iTerm.app"), Some("xterm-256color"), false), None);
        assert!(hint_for(Some("external"), None, Some("tmux-256color"), false).unwrap().contains("set -g set-clipboard on"));
        assert_eq!(hint_for(Some("on"), None, None, false), None);
        assert!(hint_for(None, None, None, true).is_some());
        assert!(hint_for(None, Some("Apple_Terminal"), None, false).is_some());
        assert!(hint_for(None, None, Some("linux"), false).is_some());
    }
}

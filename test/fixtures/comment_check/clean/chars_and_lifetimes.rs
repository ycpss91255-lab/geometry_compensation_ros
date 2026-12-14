pub const SLASH: char = '/';
pub const STAR: char = '*';
pub const QUOTE: char = '"';
pub const APOS: char = '\'';
pub const BACKSLASH: char = '\\';
pub const BYTE_SLASH: u8 = b'/';

pub fn longest<'a>(a: &'a str, b: &'a str) -> &'a str {
    if a.len() >= b.len() { a } else { b }
}

pub fn path_like<'p>(s: &'p str) -> String {
    format!("{s}//")
}

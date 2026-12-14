pub const URL: &str = "https://example.invalid/path//x";
pub const LINE: &str = "// not a comment";
pub const DOC: &str = "/// nor this //!";
pub const BLOCK: &str = "/* nor this */";
pub const ESCAPED: &str = "a \"// still in string\" b";
pub const BACKSLASH_END: &str = "ends with backslash \\";
pub const AFTER_BACKSLASH: &str = "// still a string";
pub const BYTES: &[u8] = b"// bytes";
pub const RAW: &str = r"// raw";
pub const RAW_HASH: &str = r#"quote " then // and /* */"#;
pub const RAW_MULTI: &str = r##"
// first
/* second */
"# still inside
"##;
pub const MULTI: &str = "line one
// line two
/* line three */";

pub fn formatted(x: u8) -> String {
    format!("{x}//{x}/*{x}*/")
}

pub fn ten() -> &'static str {
    let s = r#"quote " and // inside"#;
    let _ = s;
    r#"
// in raw
"# /* after raw */
}

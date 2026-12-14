pub fn nine() -> &'static str {
    let s = "http://example.invalid/a//b";
    let t = "say \"//\" here"; // after string
    let _ = t;
    s
}

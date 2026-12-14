pub fn twelve<'a>(x: &'a str) -> &'a str {
    let _ = '\'';
    x // after lifetime
}

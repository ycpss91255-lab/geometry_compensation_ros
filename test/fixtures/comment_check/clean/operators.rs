pub fn ratio(a: u32, b: u32) -> u32 {
    let r = &b;
    let x = a / *r;
    let y = a /2 * 3;
    let mut z = x;
    z /= 2;
    x + y + z
}

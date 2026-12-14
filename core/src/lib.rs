#[derive(Debug, Clone)]
pub struct Prefixer {
    prefix: String,
}

impl Prefixer {
    pub fn new(prefix: impl Into<String>) -> Self {
        Self {
            prefix: prefix.into(),
        }
    }

    pub fn process(&self, input: &str) -> String {
        if input.is_empty() {
            log::warn!("empty input: output is the prefix alone");
        }
        let mut out = String::with_capacity(self.prefix.len() + input.len());
        out.push_str(&self.prefix);
        out.push_str(input);
        out
    }
}

use std::fmt;
use std::sync::{Arc, Mutex, Weak};

use rclrs::{DeclarationError, MandatoryParameter, Node, NodeState};

pub struct Topic {
    name: Arc<str>,
    _param: MandatoryParameter<Arc<str>>,
    _claim: Arc<()>,
}

impl Topic {
    pub fn as_str(&self) -> &str {
        &self.name
    }
}

impl fmt::Display for Topic {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.name)
    }
}

impl fmt::Debug for Topic {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_tuple("Topic").field(&self.name).finish()
    }
}

#[derive(Debug)]
pub struct TopicError {
    param: String,
    kind: ErrorKind,
}

#[derive(Debug)]
enum ErrorKind {
    Declaration(DeclarationError),
    PortClash {
        port: String,
        dir: &'static str,
        other: &'static str,
    },
}

impl TopicError {
    pub fn param(&self) -> &str {
        &self.param
    }
}

impl fmt::Display for TopicError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match &self.kind {
            ErrorKind::Declaration(source) => {
                write!(f, "topic parameter '{}': {source}", self.param)
            }
            ErrorKind::PortClash { port, dir, other } => write!(
                f,
                "topic parameter '{}': port '{port}' is already an {other} port of this node; \
                 a port name must be unique across input and output, so {dir} port '{port}' is rejected",
                self.param
            ),
        }
    }
}

impl std::error::Error for TopicError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match &self.kind {
            ErrorKind::Declaration(source) => Some(source),
            ErrorKind::PortClash { .. } => None,
        }
    }
}

pub fn input(node: &Node, port: &str) -> Result<Topic, TopicError> {
    declare(node, "input", port)
}

pub fn output(node: &Node, port: &str) -> Result<Topic, TopicError> {
    declare(node, "output", port)
}

struct Claim {
    node: Weak<NodeState>,
    dir: &'static str,
    port: String,
    held: Weak<()>,
}

static CLAIMS: Mutex<Vec<Claim>> = Mutex::new(Vec::new());

fn declare(node: &Node, dir: &'static str, port: &str) -> Result<Topic, TopicError> {
    let param = format!("topics.{dir}.{port}");
    let mut claims = CLAIMS.lock().unwrap_or_else(|e| e.into_inner());
    claims.retain(|c| c.held.strong_count() > 0 && c.node.strong_count() > 0);
    let me = Arc::downgrade(node);
    if let Some(c) = claims
        .iter()
        .find(|c| c.node.ptr_eq(&me) && c.port == port && c.dir != dir)
    {
        return Err(TopicError {
            param,
            kind: ErrorKind::PortClash {
                port: port.to_owned(),
                dir,
                other: c.dir,
            },
        });
    }
    let p = node
        .declare_parameter::<Arc<str>>(param.as_str())
        .mandatory()
        .map_err(|source| TopicError {
            param: param.clone(),
            kind: ErrorKind::Declaration(source),
        })?;
    let claim = Arc::new(());
    claims.push(Claim {
        node: me,
        dir,
        port: port.to_owned(),
        held: Arc::downgrade(&claim),
    });
    Ok(Topic {
        name: p.get(),
        _param: p,
        _claim: claim,
    })
}

use node_ros::rclrs::{Context, CreateBasicExecutor, IntoNodeOptions, Node};
use node_ros::topics;

fn node_with(name: &str, ports: &[(&str, &str)]) -> Node {
    let mut args = vec!["--ros-args".to_string()];
    for (dir, port) in ports {
        args.push("-p".into());
        args.push(format!("topics.{dir}.{port}:=~/{dir}/{port}"));
    }
    let context = Context::default();
    let executor = context.create_basic_executor();
    executor
        .create_node(name.arguments(args))
        .expect("create node")
}

fn has_word(msg: &str, word: &str) -> bool {
    let is_name = |c: char| c.is_alphanumeric() || c == '_';
    msg.match_indices(word).any(|(i, _)| {
        let before = msg[..i].chars().next_back();
        let after = msg[i + word.len()..].chars().next();
        !before.is_some_and(is_name) && !after.is_some_and(is_name)
    })
}

fn assert_names_clash(msg: &str, port: &str) {
    for word in [port, "input", "output"] {
        assert!(
            has_word(msg, word),
            "error message does not name '{word}': {msg}"
        );
    }
}

#[test]
fn output_named_like_an_input_is_rejected() {
    let node = node_with("ports_in_out", &[("input", "x"), ("output", "x")]);
    let _input = topics::input(&node, "x").expect("first declaration of x");
    let err = topics::output(&node, "x").expect_err("output x after input x");
    assert_names_clash(&err.to_string(), "x");
}

#[test]
fn input_named_like_an_output_is_rejected() {
    let node = node_with("ports_out_in", &[("output", "x"), ("input", "x")]);
    let _output = topics::output(&node, "x").expect("first declaration of x");
    let err = topics::input(&node, "x").expect_err("input x after output x");
    assert_names_clash(&err.to_string(), "x");
}

#[test]
fn different_names_are_accepted() {
    let node = node_with("ports_distinct", &[("input", "in"), ("output", "out")]);
    let input = topics::input(&node, "in").expect("input in");
    let output = topics::output(&node, "out").expect("output out");
    assert_eq!(input.as_str(), "~/input/in");
    assert_eq!(output.as_str(), "~/output/out");
}

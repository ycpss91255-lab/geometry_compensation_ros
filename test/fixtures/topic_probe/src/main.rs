//! Test fixture (ros_node-rs#2): a node with input port `in` and output
//! port `out`. The actual topic names come only from the parameters
//! `topics.input.in` / `topics.output.out` (no default in code), resolved
//! by the ROS package (dependency alias `node`). It relays every message from its input to its output.
use node::rclrs::*;
use ros_env::std_msgs::msg::String as StringMsg;
use std::process::ExitCode;

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("topic_probe: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let context = Context::default_from_env()?;
    let mut executor = context.create_basic_executor();
    let node = executor.create_node("topic_probe")?;

    // Declares the mandatory parameter topics.<dir>.<port> and returns the
    // topic name to hand to rcl; fails naming the parameter if it has no value.
    let input = node::topics::input(&node, "in")?;
    let output = node::topics::output(&node, "out")?;

    let publisher = node.create_publisher::<StringMsg>(output.as_str())?;
    let _subscription = node.create_subscription(input.as_str(), move |msg: StringMsg| {
        let _ = publisher.publish(msg);
    })?;

    executor.spin(SpinOptions::default()).first_error()?;
    Ok(())
}

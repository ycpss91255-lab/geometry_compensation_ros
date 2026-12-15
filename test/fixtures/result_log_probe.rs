use node::rclrs::*;
use ros_env::vision_interfaces::msg::MarkOffsetResult;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let context = Context::default_from_env()?;
    let mut executor = context.create_basic_executor();
    let node = executor.create_node("result_log_probe")?;
    node::logging::install(&node)?;
    let topic = std::env::args().nth(1).unwrap();
    let _subscription = node.create_subscription(topic.as_str(), |result: MarkOffsetResult| {
        if result.status == MarkOffsetResult::STATUS_INPUT_INVALID {
            log::warn!("invalid segmentation: {}", result.reason);
        }
        println!("status={}", result.status);
    })?;
    executor.spin(SpinOptions::default()).first_error()?;
    Ok(())
}

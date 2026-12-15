use std::process::ExitCode;
use std::sync::Arc;
use std::time::Duration;

use geometry_compensation_core::Prefixer;
use node_ros::rclrs::*;
use ros_env::std_msgs::msg::String as StringMsg;

const NODE_NAME: &str = "ros_node";
const PREFIX_PARAM: &str = "processing.prefix";

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{NODE_NAME}: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let context = Context::default_from_env()?;
    let mut executor = context.create_basic_executor();
    let node = executor
        .create_node(NODE_NAME.arguments(node_ros::params::cli_param_args(std::env::args())))?;
    node_ros::logging::install(&node)?;
    let mut readiness = node_ros::ready::Readiness::begin(&node)?;

    let input = node_ros::topics::input(&node, "in")?;
    let output = node_ros::topics::output(&node, "out")?;
    let input_qos = node_ros::qos::input(&node, "in")?;
    let output_qos = node_ros::qos::output(&node, "out")?;
    let prefix = node
        .declare_parameter::<Arc<str>>(PREFIX_PARAM)
        .mandatory()
        .map_err(|e| format!("parameter '{PREFIX_PARAM}': {e}"))?;

    let core = Prefixer::new(&*prefix.get());
    let logger = node.logger().clone();
    let publisher =
        node.create_publisher::<StringMsg>(output.as_str().qos(output_qos.profile()))?;
    let _subscription = node.create_subscription(
        input.as_str().qos(input_qos.profile()),
        move |msg: StringMsg| {
            let out = StringMsg {
                data: core.process(&msg.data),
            };
            if let Err(e) = publisher.publish(out) {
                log_error!(
                    logger.throttle(Duration::from_secs(1)),
                    "output/out: publish failed: {e}"
                );
            }
        },
    )?;

    node_ros::shutdown::halt_on_signals(executor.commands().clone())?;
    readiness.ready()?;

    executor.spin(SpinOptions::default()).first_error()?;
    readiness.finish()?;
    Ok(())
}

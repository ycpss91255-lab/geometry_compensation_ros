use std::collections::VecDeque;
use std::process::ExitCode;
use std::time::Duration;

mod offset;
use node_ros::rclrs::*;
use node_ros::task::{from_params, TaskParams};
use ros_env::vision_interfaces::msg::{MarkOffsetResult, SegmentationResult};

const NODE_NAME: &str = "ros_node";

struct Processor {
    task: TaskParams,
    publisher: Publisher<MarkOffsetResult>,
    logger: Logger,
    pending: [VecDeque<SegmentationResult>; 2],
}

impl Processor {
    fn receive(&mut self, port: usize, msg: SegmentationResult, history: QoSHistoryPolicy) {
        let result = if self.task.settings.mark_b.enabled {
            let other = &mut self.pending[1 - port];
            let Some(pair) = other
                .iter()
                .position(|m| m.header.request_id == msg.header.request_id)
                .and_then(|i| other.remove(i))
            else {
                let queue = &mut self.pending[port];
                if let QoSHistoryPolicy::KeepLast { depth } = history {
                    if queue.len() >= depth as usize {
                        queue.pop_front();
                    }
                }
                queue.push_back(msg);
                return;
            };
            let (a, b) = if port == 0 { (msg, pair) } else { (pair, msg) };
            offset::result(&self.task, a, Some(b))
        } else {
            offset::result(&self.task, msg, None)
        };
        if let Err(e) = self.publisher.publish(result) {
            log_error!(
                self.logger.throttle(Duration::from_secs(1)),
                "output/result: publish failed: {e}"
            );
        }
    }
}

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

    let mut parameters = Vec::new();
    let task = from_params(|key| {
        let parameter = node
            .declare_parameter::<ParameterValue>(key)
            .read_only()
            .ok()?;
        let value = parameter.get();
        parameters.push(parameter);
        Some(value)
    })?;
    let use_b = task.settings.mark_b.enabled;
    let output = node_ros::topics::output(&node, "result")?;
    let output_qos = node_ros::qos::output(&node, "result")?;
    let worker = node.create_worker(Processor {
        task,
        publisher: node.create_publisher(output.as_str().qos(output_qos.profile()))?,
        logger: node.logger().clone(),
        pending: Default::default(),
    });
    let mut inputs = Vec::new();
    for (port, name) in ["mark_a", "mark_b"].into_iter().enumerate() {
        if port == 1 && !use_b {
            break;
        }
        let topic = node_ros::topics::input(&node, name)?;
        let qos = node_ros::qos::input(&node, name)?;
        let profile = qos.profile();
        let subscription = worker.create_subscription(
            topic.as_str().qos(profile),
            move |processor: &mut Processor, msg: SegmentationResult| {
                processor.receive(port, msg, profile.history)
            },
        )?;
        inputs.push((topic, qos, subscription));
    }

    node_ros::shutdown::halt_on_signals(executor.commands().clone())?;
    readiness.ready()?;

    executor.spin(SpinOptions::default()).first_error()?;
    readiness.finish()?;
    Ok(())
}

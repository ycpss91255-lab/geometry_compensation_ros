use geometry_compensation_core::mark_offset::{compute, MarkResult, Mask, Outcome};
use node_ros::task::TaskParams;
use ros_env::vision_interfaces::msg::{Instance, MarkOffset, MarkOffsetResult, SegmentationResult};

fn masks(instances: Vec<Instance>) -> Result<Vec<Mask>, String> {
    instances
        .into_iter()
        .map(|instance| {
            let image = instance.mask;
            if image.encoding != "mono8"
                || image.width == 0
                || image.height == 0
                || image.step < image.width
                || image.data.len() as u64 != u64::from(image.step) * u64::from(image.height)
            {
                return Err("invalid mono8 mask encoding or dimensions".into());
            }
            let pixels = if image.step == image.width {
                image.data
            } else {
                image
                    .data
                    .chunks_exact(image.step as usize)
                    .flat_map(|row| &row[..image.width as usize])
                    .copied()
                    .collect()
            };
            Mask::new(image.width, image.height, pixels).map_err(|e| e.to_string())
        })
        .collect()
}

fn mark(prompt_name: String, measurement: Option<&MarkResult>) -> MarkOffset {
    MarkOffset {
        prompt_name,
        dx: measurement.map_or(f64::NAN, |m| m.dx),
        dy: measurement.map_or(f64::NAN, |m| m.dy),
        dz: measurement.map_or(f64::NAN, |m| m.dz),
        scale_m_per_px: measurement.map_or(f64::NAN, |m| m.scale_m_per_px),
        feature_row_px: measurement.map_or(f64::NAN, |m| m.feature_row_px),
        feature_col_px: measurement.map_or(f64::NAN, |m| m.feature_col_px),
        dx_depth: f64::NAN,
        dy_depth: f64::NAN,
        dz_depth: f64::NAN,
        depth_check: MarkOffset::DEPTH_NOT_RUN,
    }
}

fn measure(
    task: &TaskParams,
    a: Vec<Instance>,
    b: Option<Vec<Instance>>,
) -> Result<Outcome, String> {
    let a = masks(a)?;
    let b = b.map(masks).transpose()?;
    compute(&task.settings, task.output_frame, &a, b.as_deref()).map_err(|e| e.to_string())
}

pub fn result(
    task: &TaskParams,
    a: SegmentationResult,
    b: Option<SegmentationResult>,
) -> MarkOffsetResult {
    let mut header = a.header;
    header.frame_id = task
        .output_frame
        .frame_id(&header.frame_id, &task.body_frame_id)
        .to_owned();
    let mut prompts = vec![a.prompt_name];
    let instances = b.map(|msg| {
        prompts.push(msg.prompt_name);
        msg.instances
    });
    let (status, reason, measurements) = match measure(task, a.instances, instances) {
        Ok(out) => (out.status.code(), out.reason, out.marks),
        Err(reason) => (MarkOffsetResult::STATUS_INPUT_INVALID, reason, Vec::new()),
    };
    let marks = prompts
        .into_iter()
        .enumerate()
        .map(|(i, name)| mark(name, measurements.get(i)))
        .collect();
    MarkOffsetResult {
        header,
        marks,
        status,
        reason,
    }
}

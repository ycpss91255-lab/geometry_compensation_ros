use ros_env::vision_interfaces::msg::{MarkOffset, MarkOffsetResult, SegmentationResult};

#[test]
fn vision_interfaces_v0_2_0_messages_are_usable() {
    let mark = MarkOffset {
        prompt_name: "mark_a".to_string(),
        dx: 0.5,
        ..Default::default()
    };
    let result = MarkOffsetResult {
        marks: vec![mark],
        status: MarkOffsetResult::STATUS_OK,
        ..Default::default()
    };
    assert_eq!(result.marks.len(), 1);
    assert_eq!(result.marks[0].depth_check, MarkOffset::DEPTH_NOT_RUN);
    assert!(SegmentationResult::default().instances.is_empty());
}

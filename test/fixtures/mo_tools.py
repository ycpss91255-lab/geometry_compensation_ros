import math
import sys
import time

import rclpy
from rclpy.node import Node
from vision_interfaces.msg import Instance, MarkOffset, MarkOffsetResult, SegmentationResult


def segmentation(prompt, case, frame, rect, width=32, height=24):
    msg = SegmentationResult()
    msg.header.request_id = case
    msg.header.stamp.sec = 11
    msg.header.stamp.nanosec = 22
    msg.header.frame_id = frame
    msg.prompt_name = prompt
    if rect is not None:
        x0, y0, x1, y1 = rect
        data = bytearray(width * height)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                data[y * width + x] = 255
        instance = Instance()
        instance.instance_id = 1
        instance.confidence = 0.9
        instance.mask.encoding = 'mono8'
        instance.mask.width = instance.mask.step = width
        instance.mask.height = height
        instance.mask.data = bytes(data)
        msg.instances.append(instance)
    return msg


def wait(node, ready, error):
    deadline = time.monotonic() + 10
    while not ready():
        if time.monotonic() >= deadline:
            raise AssertionError(error)
        rclpy.spin_once(node, timeout_sec=0.1)


def inputs_for(case, topic_a, topic_b, frame):
    if case == 'repo':
        return [(topic_a, segmentation('A', case, frame, (702, 407, 716, 417), 900, 700)),
                (topic_b, segmentation('B', case, frame, (248, 648, 254, 652), 900, 700))]
    inputs = [(topic_a, segmentation('A', case, frame,
                                    None if case == 'a_missing' else (6, 4, 20, 14)))]
    if case != 'single':
        inputs.append((topic_b, segmentation('B', case, frame,
                                             None if case == 'b_missing' else (22, 16, 28, 20),
                                             33 if case == 'invalid' else 32)))
    return inputs


def exchange(node, case, topic_a, topic_b, output, frame, count):
    inputs = inputs_for(case, topic_a, topic_b, frame)
    pubs = [(node.create_publisher(SegmentationResult, topic, 10), msg)
            for topic, msg in inputs]
    results = []
    node.create_subscription(MarkOffsetResult, output, results.append, 10)
    wait(node, lambda: node.count_publishers(output) and
         all(pub.get_subscription_count() for pub, _ in pubs), 'node endpoints never matched')
    for _ in range(count):
        for pub, msg in pubs:
            pub.publish(msg)
    wait(node, lambda: len(results) >= count, f'expected {count} results on {output}')
    return results


def check_mark(mark, offsets, diagnostics):
    assert mark.depth_check == MarkOffset.DEPTH_NOT_RUN, mark
    fields = ('dx', 'dy', 'dz', 'scale_m_per_px', 'feature_row_px', 'feature_col_px',
              'dx_depth', 'dy_depth', 'dz_depth')
    for field, expected in zip(fields, offsets + diagnostics + (math.nan,) * 3, strict=True):
        actual = getattr(mark, field)
        detail = f'{mark.prompt_name}.{field}: got {actual}, expected {expected}'
        if math.isnan(expected):
            assert math.isnan(actual), detail
        else:
            assert math.isclose(actual, expected, abs_tol=1e-9), detail


def check(result, case, optical, body):
    status = {
        'repo': MarkOffsetResult.STATUS_OK,
        'body': MarkOffsetResult.STATUS_OK,
        'optical': MarkOffsetResult.STATUS_OK,
        'single': MarkOffsetResult.STATUS_OK,
        'a_missing': MarkOffsetResult.STATUS_MARK_A_NOT_FOUND,
        'a_small': MarkOffsetResult.STATUS_MARK_A_TOO_SMALL,
        'b_missing': MarkOffsetResult.STATUS_MARK_B_NOT_FOUND,
        'b_small': MarkOffsetResult.STATUS_MARK_B_TOO_SMALL,
        'invalid': MarkOffsetResult.STATUS_INPUT_INVALID,
    }[case]
    assert result.header.request_id == case, result.header
    assert (result.header.stamp.sec, result.header.stamp.nanosec) == (11, 22), result.header
    assert result.header.frame_id == (optical if case == 'optical' else body), result.header
    assert result.status == status, result
    if status == MarkOffsetResult.STATUS_OK:
        assert result.reason == '', result
    else:
        assert result.reason.strip(), result
    prompts = ['A'] if case == 'single' else ['A', 'B']
    assert [m.prompt_name for m in result.marks] == prompts, result
    missing = (math.nan,) * 3
    a = (0.01, 9.0, 6.0)
    b = (0.01, 20.0, 25.0)
    if case == 'repo':
        check_mark(result.marks[0], (math.nan, -0.02, 0.02), (0.01, 412.0, 702.0))
        check_mark(result.marks[1], (math.nan, -0.005, -0.02), (0.01, 652.0, 251.0))
    elif case == 'invalid':
        for mark in result.marks:
            check_mark(mark, missing, missing)
    elif case == 'optical':
        check_mark(result.marks[0], (0.02, -0.02, math.nan), a)
        check_mark(result.marks[1], (0.005, 0.02, math.nan), b)
    elif case in ('a_missing', 'a_small'):
        check_mark(result.marks[0], missing, missing if case == 'a_missing' else a)
        check_mark(result.marks[1], missing, (math.nan, 20.0, 25.0))
    else:
        check_mark(result.marks[0], (math.nan, -0.02, 0.02), a)
        if case in ('b_missing', 'b_small'):
            check_mark(result.marks[1], missing, missing if case == 'b_missing' else b)
        elif case == 'body':
            check_mark(result.marks[1], (math.nan, -0.005, -0.02), b)


def main(case, topic_a, topic_b, output, optical, body, count=1):
    rclpy.init()
    node = Node('mo_driver')
    try:
        for result in exchange(node, case, topic_a, topic_b, output, optical, int(count)):
            check(result, case, optical, body)
    finally:
        node.destroy_node()
        rclpy.shutdown()


if __name__ == '__main__':
    main(*sys.argv[1:])

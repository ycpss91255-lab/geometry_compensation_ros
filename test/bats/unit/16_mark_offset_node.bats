#!/usr/bin/env bats

MARK_A_TOPIC=/t/ros_node/input/mark_a
MARK_B_TOPIC=/t/ros_node/input/mark_b
RESULT_TOPIC=/t/ros_node/output/result
SEG_TYPE=vision_interfaces/msg/SegmentationResult
RESULT_TYPE=vision_interfaces/msg/MarkOffsetResult
BODY_FRAME=synthetic_test_link
OPTICAL_FRAME=synthetic_optical_frame

TASK='{
  "mark_a.roi.x": [0, 22], "mark_a.roi.y": [0, 15],
  "mark_a.instance_select": "union", "mark_a.min_extent_px": 2,
  "mark_a.feature.row": "bbox_center", "mark_a.feature.col": "bbox_left",
  "mark_a.target.row_px": 12.0, "mark_a.target.col_px": 4.0,
  "mark_a.target.offset_x_opt_m": 0.0, "mark_a.target.offset_y_opt_m": 0.01,
  "mark_a.scale.source": "known_height", "mark_a.scale.known_height_m": 0.1,
  "mark_b.enabled": true,
  "mark_b.roi.x": [21, 32], "mark_b.roi.y": [15, 24],
  "mark_b.instance_select": "largest", "mark_b.min_extent_px": 3,
  "mark_b.feature.row": "bbox_bottom", "mark_b.feature.col": "centroid",
  "mark_b.target.row_px": 18.0, "mark_b.target.col_px": 24.0,
  "mark_b.target.offset_x_opt_m": -0.005, "mark_b.target.offset_y_opt_m": 0.0,
  "mark_b.scale.source": "mark_a",
  "output_frame": "body", "body_frame_id": "synthetic_test_link"
}'

setup_file() {
  load test_helper
  load node_helper
  rs_node_build_once
}

setup() {
  load test_helper
  load node_helper
  node_setup 20
  REPO_CONFIG="${RS_SRC}/config/ros_node.param.yaml"
  TASK_PARAMS="${BATS_TEST_TMPDIR}/task.param.yaml"
}

teardown() {
  node_teardown
}

param_get() {
  python3 -c '
import sys, yaml
v = yaml.safe_load(open(sys.argv[1]))["/**"]["ros__parameters"]
for k in sys.argv[2].split("."):
    v = v[k]
print(v)
' "$1" "$2"
}

write_task_params() {
  local params
  params="$(repo_params)" || return 1
  python3 -c '
import json, sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
root = d["/**"]["ros__parameters"]
for src in sys.argv[3:]:
    for key, value in json.loads(src).items():
        *path, leaf = key.split(".")
        node = root
        for k in path:
            node = node[k]
        node[leaf] = value
yaml.safe_dump(d, open(sys.argv[2], "w"))
' "${params}" "${TASK_PARAMS}" "${TASK}" "$@"
}

start_task_node() {
  write_task_params "$@" || return 1
  start_run --params-file "${TASK_PARAMS}"
}

scenario() {
  timeout --signal=INT --kill-after=5 35 python3 "${RS_SRC}/test/fixtures/mo_tools.py" \
    "$1" "${MARK_A_TOPIC}" "${MARK_B_TOPIC}" "${RESULT_TOPIC}" "${OPTICAL_FRAME}" "${BODY_FRAME}" ||
    { dump_node_log; return 1; }
}

@test "the node subscribes input/mark_a and input/mark_b (SegmentationResult), publishes output/result (MarkOffsetResult)" {
  start_task_node
  local info="" subs pubs
  for _ in $(seq 1 5); do
    kill -0 "${NODE_PID}" 2>/dev/null || { echo "node exited early"; dump_node_log; return 1; }
    info="$(timeout --kill-after=2 10 ros2 node info --no-daemon --spin-time 1 "${NODE}" 2>/dev/null)" || true
    subs="$(node_topics Subscribers "${info}")"
    pubs="$(node_topics Publishers "${info}")"
    grep -qx "${MARK_A_TOPIC}" <<<"${subs}" && grep -qx "${MARK_B_TOPIC}" <<<"${subs}" &&
      grep -qx "${RESULT_TOPIC}" <<<"${pubs}" && break
    sleep 1
  done
  echo "${info}"
  grep -qxF "${MARK_A_TOPIC}" <<<"${subs}"
  grep -qxF "${MARK_B_TOPIC}" <<<"${subs}"
  grep -qxF "${RESULT_TOPIC}" <<<"${pubs}"
  grep -qF "${MARK_A_TOPIC}: ${SEG_TYPE}" <<<"${info}"
  grep -qF "${MARK_B_TOPIC}: ${SEG_TYPE}" <<<"${info}"
  grep -qF "${RESULT_TOPIC}: ${RESULT_TYPE}" <<<"${info}"
}

@test "repo param file: topics.input.mark_a/mark_b = ~/input/<port>, topics.output.result = ~/output/result" {
  local p got
  for p in input.mark_a input.mark_b output.result; do
    got="$(param_get "${REPO_CONFIG}" "topics.${p}")" || { echo "missing topics.${p}"; return 1; }
    echo "topics.${p}=[${got}]"
    [ "${got}" = "~/${p%%.*}/${p#*.}" ] || return 1
  done
}

@test "body: both marks give dy and dz in body_frame_id" {
  start_task_node
  scenario body
}

@test "optical: both marks give dx and dy in the input frame" {
  start_task_node '{"output_frame": "optical"}'
  scenario optical
}

@test "STATUS_MARK_A_NOT_FOUND: all A floats are NaN, B retains its feature" {
  start_task_node
  scenario a_missing
}

@test "STATUS_MARK_A_TOO_SMALL: A retains its scale and feature, offsets are NaN" {
  start_task_node '{"mark_a.min_extent_px": 10}'
  scenario a_small
}

@test "STATUS_MARK_B_NOT_FOUND: all B floats are NaN, A remains valid" {
  start_task_node
  scenario b_missing
}

@test "STATUS_MARK_B_TOO_SMALL: B retains its scale and feature, offsets are NaN" {
  start_task_node '{"mark_b.min_extent_px": 4}'
  scenario b_small
}

@test "STATUS_INPUT_INVALID: mismatched mask sizes preserve prompt names with all floats NaN" {
  start_task_node
  scenario invalid
}

@test "mark_b disabled: mark_a alone produces one mark" {
  start_task_node '{"mark_b.enabled": false}'
  scenario single
}

@test "task parameters are read-only: ros2 param set is rejected and the value is unchanged" {
  start_task_node
  wait_for_endpoints
  local kv key value before after
  for kv in mark_a.min_extent_px=3 mark_a.scale.source=fixed mark_b.enabled=false \
    output_frame=optical body_frame_id=other_link; do
    key="${kv%%=*}" value="${kv#*=}"
    before="$(timeout --kill-after=2 10 ros2 param get --no-daemon "${NODE}" "${key}")"
    run timeout --kill-after=2 10 ros2 param set --no-daemon "${NODE}" "${key}" "${value}"
    echo "${key}: ${output}"
    grep -q 'Setting parameter failed' <<<"${output}"
    after="$(timeout --kill-after=2 10 ros2 param get --no-daemon "${NODE}" "${key}")"
    [ "${before}" = "${after}" ]
    run timeout --kill-after=2 10 ros2 param describe --no-daemon "${NODE}" "${key}"
    [ "${status}" -eq 0 ]
    grep -q 'Read only: true' <<<"${output}"
  done
}

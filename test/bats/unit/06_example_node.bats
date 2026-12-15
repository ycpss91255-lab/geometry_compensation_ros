#!/usr/bin/env bats
# Build, node start/stop and topic helpers: node_helper.bash (the repo is
# colcon-built once per container run from a writable copy; each node test
# has its own ROS_DOMAIN_ID and stops the node in teardown).

setup_file() {
  load test_helper
  load node_helper
  rs_node_build_once
}

setup() {
  load test_helper
  load node_helper
  node_setup 140
}

teardown() {
  node_teardown
}

# --- build and install -------------------------------------------------------

@test "colcon builds the repo: the ROS package with executable ros_node" {
  require_build
  run timeout --kill-after=5 60 ros2 pkg executables "${PKG}"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -qx "${PKG} ros_node" <<<"${output}"
}

@test "ros_node is the bin target of the ros crate (ros/src/main.rs)" {
  local meta
  meta="$(rs_cargo_metadata)"
  python3 -c '
import json, os, sys
meta = json.load(sys.stdin)
want = os.path.realpath(os.path.join(sys.argv[1], "ros", "src", "main.rs"))
for p in meta["packages"]:
    if p["name"] != os.environ["PKG"]:
        continue
    for t in p["targets"]:
        if t["name"] == "ros_node" and "bin" in t["kind"]:
            got = os.path.realpath(t["src_path"])
            if got != want:
                sys.exit("ros_node bin src_path %s, want %s" % (got, want))
            sys.exit(0)
    sys.exit("%s has no bin target ros_node: %s"
             % (p["name"], [(t["name"], t["kind"]) for t in p["targets"]]))
sys.exit("no package " + os.environ["PKG"])
' "$(rs_stage_src)" <<<"${meta}"
}

@test "config, schema and launch files are installed to the ROS package's share/" {
  require_build
  local share f
  share="$(share_dir)"
  echo "share=${share}"
  for f in config/ros_node.param.yaml schema/ros_node.schema.json launch/ros_node.launch.xml; do
    [[ -f "${share}/${f}" ]] || { echo "missing ${share}/${f}"; return 1; }
    cmp -s "${share}/${f}" "${RS_SRC}/${f}" || { echo "${f} differs from the repo copy"; return 1; }
  done
}

# --- running node ------------------------------------------------------------

@test "ros2 launch under /t subscribes to both segmentation inputs and publishes result" {
  start_launch
  wait_for_endpoints
  echo "subscribers: ${SUBS}"
  echo "publishers:  ${PUBS}"
  [ "${SUBS}" = "$(printf '%s\n' "${MARK_A_TOPIC}" "${MARK_B_TOPIC}")" ]
  [ "${PUBS}" = "${RESULT_TOPIC}" ]
  roundtrip "$(repo_frame)"
}

@test "ros2 run overrides both segmentation topics and the result topic" {
  MARK_A_TOPIC=/t/synthetic/a
  MARK_B_TOPIC=/t/synthetic/b
  RESULT_TOPIC=/t/synthetic/result
  start_run --params-file "$(repo_params)" -p "topics.input.mark_a:=${MARK_A_TOPIC}" \
    -p "topics.input.mark_b:=${MARK_B_TOPIC}" -p "topics.output.result:=${RESULT_TOPIC}"
  wait_for_endpoints
  [ "${SUBS}" = "$(printf '%s\n' "${MARK_A_TOPIC}" "${MARK_B_TOPIC}")" ]
  [ "${PUBS}" = "${RESULT_TOPIC}" ]
  roundtrip "$(repo_frame)"
}

@test "ros2 run with -p body_frame_id overrides the param file" {
  start_run --params-file "$(repo_params)" -p body_frame_id:=synthetic_cli
  roundtrip synthetic_cli
}

@test "ros2 run without a param file: exits non-zero and logs a missing parameter" {
  require_build
  local params names
  params="$(repo_params)"
  # Every parameter the repo file sets (dotted names); the log must name one.
  names="$(python3 -c '
import sys, yaml
def walk(d, pre):
    for k, v in d.items():
        if isinstance(v, dict):
            yield from walk(v, pre + k + ".")
        else:
            yield pre + k
for n in walk(yaml.safe_load(open(sys.argv[1]))["/**"]["ros__parameters"], ""):
    print(n)
' "${params}")"
  run timeout --signal=INT --kill-after=5 30 ros2 run "${PKG}" ros_node --ros-args -r __ns:=/t
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -ne 0 ]
  [ "${status}" -ne 124 ] && [ "${status}" -ne 137 ] || { echo "node did not exit by itself (timeout: exit ${status})"; false; }
  grep -qFf <(printf '%s\n' "${names}") <<<"${output}" ||
    { echo "log names none of: ${names}"; false; }
}

@test "ros2 run with a param file lacking body_frame_id: fails naming it" {
  require_build
  local params partial="${BATS_TEST_TMPDIR}/partial.param.yaml"
  params="$(repo_params)"
  without_body_frame "${params}" "${partial}"
  run timeout --signal=INT --kill-after=5 30 ros2 run "${PKG}" ros_node \
    --ros-args -r __ns:=/t --params-file "${partial}"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -ne 0 ]
  [ "${status}" -ne 124 ] && [ "${status}" -ne 137 ] || { echo "node did not exit by itself (timeout: exit ${status})"; false; }
  grep -qF 'body_frame_id' <<<"${output}"
}

# --- repo param file vs schema (gate) -----------------------------------------
# In this suite, not test/bats/repo: param_schema.sh needs PyYAML and
# jsonschema, which the devel-test image has and the test-tools image lacks.

@test "repo root has config/ros_node.param.yaml and schema/ros_node.schema.json" {
  [ -f "${RS_SRC}/config/ros_node.param.yaml" ] || { echo "missing config/ros_node.param.yaml"; false; }
  [ -f "${RS_SRC}/schema/ros_node.schema.json" ] || { echo "missing schema/ros_node.schema.json"; false; }
}

@test "param_schema.sh --repo . passes on the repo root" {
  [ -f "${RS_SRC}/config/ros_node.param.yaml" ] || { echo "missing config/ros_node.param.yaml"; false; }
  cd "${RS_SRC}"
  run script/lint/param_schema.sh --repo .
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "the schema requires body_frame_id" {
  [ -f "${RS_SRC}/config/ros_node.param.yaml" ] || { echo "missing config/ros_node.param.yaml"; false; }
  local partial="${BATS_TEST_TMPDIR}/partial.param.yaml"
  without_body_frame "${RS_SRC}/config/ros_node.param.yaml" "${partial}"
  run "${RS_SRC}/script/lint/param_schema.sh" "${partial}" "${RS_SRC}/schema/ros_node.schema.json"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 1 ]
  grep -q 'body_frame_id' <<<"${output}"
}

#!/usr/bin/env bats
ROS_WARN=30

setup_file() {
  load test_helper
  load node_helper
  rs_node_build_once
  local src
  src="$(rs_stage_src)"
  mkdir -p "${src}/ros/examples"
  {
    echo "use ${PKG} as node;"
    cat "${RS_FIXTURES}/result_log_probe.rs"
  } >"${src}/ros/examples/result_log_probe.rs"
  cargo build --locked --manifest-path "${src}/ros/Cargo.toml" --example result_log_probe
}

setup() {
  load test_helper
  load node_helper
  node_setup 200
  ROSOUT_LOG="${BATS_TEST_TMPDIR}/rosout.yaml"
  ROSOUT_PID=""
  PROBE_LOG="${BATS_TEST_TMPDIR}/probe.log"
}

teardown() {
  stop_rosout
  node_teardown
}

start_logging() {
  start_rosout
  timeout --signal=INT --kill-after=5 120 "${CARGO_TARGET_DIR}/debug/examples/result_log_probe" \
    "${RESULT_TOPIC}" >"${PROBE_LOG}" 2>&1 3>&- &
  PROBE_PID=$!
  start_run --params-file "$(repo_params)"
  wait_for_endpoints
  for _ in $(seq 1 15); do
    if timeout --kill-after=2 10 ros2 topic info --no-daemon -v "${RESULT_TOPIC}" |
      grep -q 'Node name: result_log_probe'; then
      return 0
    fi
    sleep 1
  done
  cat "${PROBE_LOG}"
  return 1
}

wait_status() {
  for _ in $(seq 1 30); do
    if [ "$(grep -cx "status=$1" "${PROBE_LOG}" || true)" -ge "$2" ]; then
      return 0
    fi
    sleep 0.2
  done
  cat "${PROBE_LOG}"
  return 1
}

warn_count() {
  rosout_records "${ROS_WARN}" | awk -v w="${ROS_WARN}" '
    $1 == w && $2 == "result_log_probe" && /invalid segmentation/ { n++ }
    END { print n+0 }
  '
}

# start_rosout: record /rosout in the background (unbuffered, so the file
# is up to date while the recorder runs).
start_rosout() {
  PYTHONUNBUFFERED=1 timeout --signal=INT --kill-after=5 120 \
    ros2 topic echo --no-daemon /rosout rcl_interfaces/msg/Log \
    >"${ROSOUT_LOG}" 2>&1 3>&- &
  ROSOUT_PID=$!
  sleep 2
}

stop_rosout() {
  [[ -n "${ROSOUT_PID}" ]] || return 0
  kill -INT -- "-${ROSOUT_PID}" 2>/dev/null || kill -INT "${ROSOUT_PID}" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    kill -0 "${ROSOUT_PID}" 2>/dev/null || break
    sleep 0.5
  done
  kill -KILL -- "-${ROSOUT_PID}" 2>/dev/null || true
  ROSOUT_PID=""
}

rosout_records() {
  python3 -c '
import sys, yaml
min_level = int(sys.argv[2])
for doc in open(sys.argv[1]).read().split("\n---"):
    try:
        m = yaml.safe_load(doc)
    except yaml.YAMLError:
        continue  # a record cut short by stopping the recorder
    if not isinstance(m, dict) or "level" not in m:
        continue
    if m.get("name") in ("t.ros_node", "ros_node", "result_log_probe") and int(m["level"]) >= min_level:
        print(m["level"], m.get("name"), m.get("msg"))
' "${ROSOUT_LOG}" "$1"
}

wait_warnings() {
  for _ in $(seq 1 20); do
    [ "$(warn_count)" -ge "$1" ] && return 0
    sleep 0.25
  done
  rosout_records 0
  cat "${PROBE_LOG}"
  return 1
}

@test "INPUT_INVALID is published and the result probe forwards its warning to /rosout" {
  start_logging
  roundtrip "$(repo_frame)" invalid
  wait_status 5 1
  wait_warnings 1
}

@test "valid segmentation produces no warnings from ros_node or the probe before the invalid control" {
  start_logging
  roundtrip "$(repo_frame)"
  wait_status 0 1
  sleep 1
  local recs
  recs="$(rosout_records "${ROS_WARN}")"
  echo "records >= WARN: [${recs}]"
  [ -z "${recs}" ]
  roundtrip "$(repo_frame)" invalid
  wait_status 5 1
  wait_warnings 1
}

@test "result probe forwards one warning for five invalid results in a burst and another after one second" {
  start_logging
  local frame
  frame="$(repo_frame)"
  roundtrip "${frame}" invalid 5
  wait_status 5 5
  wait_warnings 1
  sleep 1
  [ "$(warn_count)" -eq 1 ]
  roundtrip "${frame}" invalid
  wait_status 5 6
  wait_warnings 2
  sleep 1
  [ "$(warn_count)" -eq 2 ]
}

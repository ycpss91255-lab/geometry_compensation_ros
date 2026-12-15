#!/usr/bin/env bats

IFACE_PKG=pipeline_scheduler_msgs
IFACE_TAG=v0.2.0-rc2

setup() {
  load test_helper
}

@test "interfaces.repos pins pipeline_scheduler (git) to tag v0.2.0-rc2" {
  run repos_entry pipeline_scheduler
  echo "${output}"
  [ "${status}" -eq 0 ]
  read -r type url version <<<"${output}"
  [ "${type}" = git ]
  [[ "${url}" == *"/ycpss91255-lab/pipeline_scheduler" || "${url}" == *"/ycpss91255-lab/pipeline_scheduler.git" ]]
  [ "${version}" = "${IFACE_TAG}" ]
}

@test "interfaces.packages lists pipeline_scheduler_msgs" {
  run grep -vE '^[[:space:]]*(#|$)' "${RS_SRC}/interfaces.packages"
  echo "${output}"
  grep -qx "${IFACE_PKG}" <<<"${output}"
}

@test "ros2 interface show pipeline_scheduler_msgs/msg/StepCommand lists skipped_inputs" {
  run timeout --signal=INT --kill-after=5 60 \
    ros2 interface show "${IFACE_PKG}/msg/StepCommand"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -Eq '^string\[\][[:space:]]+skipped_inputs([[:space:]]|$)' <<<"${output}"
}

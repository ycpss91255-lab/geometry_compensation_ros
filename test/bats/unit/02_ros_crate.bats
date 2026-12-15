#!/usr/bin/env bats
# Issue #1 (first slice): the `ros` crate is the rclrs wrapper and it
# compiles in the image (ROS 2 Humble + Rust + rclrs).

setup() {
  load test_helper
}

@test "ros crate depends directly on rclrs" {
  local ros
  ros="$(rs_member_name ros)"
  run bash -c "cargo tree --manifest-path '$(rs_stage_src)/Cargo.toml' -p '${ros}' \
    --edges normal --depth 1 --prefix none --format '{p}' | awk '{print \$1}'"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -qx rclrs <<<"${output}"
}

@test "ros crate depends directly on the Git core crate" {
  local ros
  ros="$(rs_member_name ros)"
  run cargo tree --locked --manifest-path "$(rs_stage_src)/Cargo.toml" -p "${ros}" \
    --edges normal --depth 1 --prefix none --format '{p}'
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -Eq "^${CORE} v[^ ]+ \(https://github[.]com/ycpss91255-lab/geometry_compensation[?]tag=v0[.]1[.]0-rc1#" <<<"${output}"
}

@test "ros crate compiles in the image (cargo build, ROS env sourced)" {
  local ros
  ros="$(rs_member_name ros)"
  run cargo build --manifest-path "$(rs_stage_src)/Cargo.toml" -p "${ros}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

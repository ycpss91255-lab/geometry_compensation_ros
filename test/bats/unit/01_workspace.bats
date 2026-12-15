#!/usr/bin/env bats

setup() {
  load test_helper
}

@test "repo root has a Cargo workspace manifest" {
  [ -f "${RS_SRC}/Cargo.toml" ]
  grep -q '^\[workspace\]' "${RS_SRC}/Cargo.toml"
}

@test "cargo metadata resolves the workspace" {
  run rs_cargo_metadata
  [ "${status}" -eq 0 ] || { echo "${output}"; false; }
}

@test "ros is the only workspace member" {
  local meta
  meta="$(rs_cargo_metadata)"
  python3 -c '
import json, sys
meta = json.load(sys.stdin)
members = [p["name"] for p in meta["packages"] if p["id"] in meta["workspace_members"]]
print(members)
sys.exit(members != [sys.argv[1]])
' "${PKG}" <<<"${meta}"
}

@test "workspace has a member crate at ros/" {
  run rs_member_name ros
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "the Git core's dependency tree resolves and contains core itself" {
  run rs_dep_tree_names "${CORE}"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -qx "${CORE}" <<<"${output}"
}

@test "the Git core's transitive dependency tree has no rclrs / rosidl / *_msgs / ROS crate" {
  local ros_hits
  run rs_dep_tree_names "${CORE}"
  [ "${status}" -eq 0 ] || { echo "${output}"; false; }
  ros_hits="$(grep -Ex "${RS_ROS_CRATE_RE}" <<<"${output}" || true)"
  echo "ROS crates in ${CORE}'s tree: ${ros_hits:-<none>}"
  [ -z "${ros_hits}" ]
}

@test "the Git core builds on its own without a ROS environment" {
  local src
  src="$(rs_stage_src)"
  run env -u AMENT_PREFIX_PATH -u ROS_DISTRO -u LD_LIBRARY_PATH \
    cargo build --locked --manifest-path "${src}/Cargo.toml" -p "${CORE}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

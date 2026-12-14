#!/usr/bin/env bats
# The workspace's Rust tests (cargo test) run in the gate: `just test` runs
# this suite in the devel-test image. Offline (CARGO_NET_OFFLINE, crates
# pre-fetched in the image), on the writable staged copy of the repo.
#
# Besides exit 0, the ROS package's ($PKG) library unit tests must actually have run:
# a passing `cargo test` that ran 0 of them would hide them.

setup_file() {
  load test_helper
  local src rc=0
  src="$(rs_stage_src)"
  cargo test --workspace --locked --manifest-path "${src}/Cargo.toml" \
    >"${RS_WS}/cargo_test.log" 2>&1 || rc=$?
  echo "${rc}" >"${RS_WS}/cargo_test.status"
}

setup() {
  load test_helper
  LOG="${RS_WS}/cargo_test.log"
}

@test "cargo test --workspace --locked passes (offline)" {
  local rc
  rc="$(cat "${RS_WS}/cargo_test.status")"
  echo "exit=${rc}"
  [ "${rc}" -eq 0 ] || { tail -n 80 "${LOG}"; false; }
}

@test "cargo test ran the ROS package's library unit tests (more than 0 passed)" {
  # The "test result" line that follows the $PKG lib test binary
  # (Running unittests src/lib.rs (.../deps/$PKG-<hash>)).
  local passed
  passed="$(awk -v pkg="${PKG}" '
    /^ *Running / { cur = ($0 ~ /unittests src\/lib\.rs/ && $0 ~ ("/" pkg "-[0-9a-f]+\\)")) }
    cur && /^test result:/ {
      for (i = 1; i <= NF; i++) if ($(i + 1) == "passed;") { print $i; exit }
    }
  ' "${LOG}")"
  echo "${PKG} lib tests passed: [${passed}]"
  [ -n "${passed}" ] || { echo "no ${PKG} lib test result in the log:"; grep -E '^ *Running |^test result:' "${LOG}"; false; }
  [ "${passed}" -gt 0 ]
}

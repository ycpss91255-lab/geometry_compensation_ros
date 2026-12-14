#!/usr/bin/env bats
setup() {
  load test_helper
  LINT_REPO="${BATS_TEST_TMPDIR}/repo"
  mkdir -p "${LINT_REPO}/script/local" "${BATS_TEST_TMPDIR}/bin"
  cp "${RS_SRC}/script/local/lint.sh" "${RS_SRC}/script/local/_compose.sh" \
    "${LINT_REPO}/script/local/"
  printf '#!/usr/bin/env bash\necho "build.sh $*" >>"%s"\n' \
    "${BATS_TEST_TMPDIR}/build.log" >"${LINT_REPO}/script/build.sh"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >>"%s"\nexit "${DOCKER_STUB_RC:-0}"\n' \
    "${BATS_TEST_TMPDIR}/docker.log" >"${BATS_TEST_TMPDIR}/bin/docker"
  chmod +x "${LINT_REPO}/script/build.sh" "${BATS_TEST_TMPDIR}/bin/docker"
}

rs_lint_run() {
  PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" "${LINT_REPO}/script/local/lint.sh" "$@"
}

rs_lint_docker_log() {
  cat "${BATS_TEST_TMPDIR}/docker.log" 2>/dev/null || true
}

rs_gate_runs() {
  local f
  while IFS= read -r f; do
    yq -r '.jobs | to_entries | map(select((.value.name // .key) == "gate"))
           | .[].value.steps[] | select(has("run") and ((.["continue-on-error"] // false) != true))
           | .run' "${f}"
  done < <(rs_workflow_files)
}

@test "lint.sh fmt runs cargo fmt --all --check in the devel image" {
  run rs_lint_run fmt
  echo "${output}"
  echo "build: $(cat "${BATS_TEST_TMPDIR}/build.log" 2>/dev/null)"
  echo "docker: $(rs_lint_docker_log)"
  [ "${status}" -eq 0 ]
  grep -qx 'build.sh devel' "${BATS_TEST_TMPDIR}/build.log"
  rs_lint_docker_log | grep -qx devel
  rs_lint_docker_log | grep -q 'cargo fmt --all --check'
}

@test "lint.sh fmt does not run clippy" {
  run rs_lint_run fmt
  echo "${output}"
  echo "docker: $(rs_lint_docker_log)"
  [ "${status}" -eq 0 ]
  run grep -c clippy "${BATS_TEST_TMPDIR}/docker.log"
  [ "${output}" = 0 ]
}

@test "lint.sh fmt fails when the container check fails" {
  DOCKER_STUB_RC=1 run rs_lint_run fmt
  echo "${output}"
  [ "${status}" -ne 0 ]
}

@test "lint.sh with no argument (just lint) still runs fmt and clippy" {
  run rs_lint_run
  echo "${output}"
  echo "docker: $(rs_lint_docker_log)"
  [ "${status}" -eq 0 ]
  rs_lint_docker_log | grep -qx devel
  rs_lint_docker_log | grep -q 'cargo fmt --all --check'
  rs_lint_docker_log | grep -q 'cargo clippy --workspace --all-targets --locked -- -D warnings'
}

@test "the gate job runs the fmt check through lint.sh fmt, not on continue-on-error" {
  run rs_gate_runs
  echo "gate run steps:"
  echo "${output}"
  [ "${status}" -eq 0 ]
  echo "${output}" | grep -Eq '(^|[[:space:]])(\./)?script/local/lint\.sh[[:space:]]+fmt([[:space:]]|$)'
}

@test "cargo fmt is defined only in lint.sh, not in a workflow" {
  local f
  while IFS= read -r f; do
    echo "checking ${f}"
    run grep -c 'cargo fmt' "${f}"
    [ "${output}" = 0 ]
  done < <(rs_workflow_files)
  [ "$(grep -c 'cargo fmt --all --check' "${RS_SRC}/script/local/lint.sh")" -eq 1 ]
}

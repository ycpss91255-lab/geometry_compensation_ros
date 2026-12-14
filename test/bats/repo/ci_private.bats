#!/usr/bin/env bats

setup() {
  load test_helper
  export GH_LOG="${BATS_TEST_TMPDIR}/gh.log"
}

MAIN="${RS_SRC}/.github/workflows/main.yaml"

events() {
  yq '.on | ((select(tag == "!!str") | .), (select(tag == "!!seq") | .[]), (select(tag == "!!map") | keys | .[]))' "${MAIN}"
}

job_if() {
  yq ".jobs.\"$1\".if // \"\"" "${MAIN}" | tr '\n' ' ' | tr -s '[:space:]' ' '
}

job_text() {
  yq ".jobs.\"$1\".steps // [] | .[] | ((.run // \"\"), (.env // {} | .[]))" "${MAIN}"
}

job_needs() {
  yq ".jobs.\"$1\".needs // [] | ((select(tag == \"!!str\") | [.]), select(tag == \"!!seq\")) | .[]" "${MAIN}"
}

job_perms() {
  yq -o=json -I=0 ".jobs.\"$1\".permissions | sort_keys(.)" "${MAIN}"
}

contains_all() {
  local hay="$1" s
  shift
  for s in "$@"; do
    if [[ "${hay}" != *"${s}"* ]]; then
      echo "missing: [${s}]"
      return 1
    fi
  done
}

merge_step() {
  yq ".jobs.merge.steps // [] | .[] | select((.run // \"\") | test(\"gh pr merge\")) | $1" "${MAIN}"
}

subst_expr() {
  sed -E \
    -e 's/\$\{\{ *github\.token *\}\}/t/g' \
    -e 's/\$\{\{ *github\.repository *\}\}/o\/r/g' \
    -e 's/\$\{\{ *github\.event\.pull_request\.number *\}\}/42/g' \
    -e 's/\$\{\{ *github\.event\.pull_request\.head\.sha *\}\}/abc123/g' \
    -e 's/\$\{\{ *github\.event\.pull_request\.state *\}\}/open/g' \
    -e "s/\\\$\\{\\{ *github\\.event\\.pull_request\\.draft *\\}\\}/${PAYLOAD_DRAFT}/g"
}

write_gh_stub() {
  mkdir -p "$1"
  cat >"$1/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${GH_LOG}"
jqexpr=.
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  case "${args[i]}" in
    --jq | -q) jqexpr="${args[i + 1]}" ;;
    --jq=*) jqexpr="${args[i]#--jq=}" ;;
  esac
done
merged=false
[ "${LIVE_STATE}" = "MERGED" ] && merged=true
api_state=open
[ "${LIVE_STATE}" = "OPEN" ] || api_state=closed
case "$1 $2" in
  "pr view")
    json=$(jq -n --argjson d "${LIVE_DRAFT}" --arg s "${LIVE_STATE}" \
      '{isDraft: $d, state: $s, headRefOid: "abc123", closingIssuesReferences: []}')
    ;;
  "api "*)
    json=$(jq -n --argjson d "${LIVE_DRAFT}" --arg s "${api_state}" --argjson m "${merged}" \
      '{draft: $d, state: $s, merged: $m, head: {sha: "abc123"}}')
    ;;
  *) exit 0 ;;
esac
jq -r "${jqexpr}" <<<"${json}"
EOF
  chmod +x "$1/gh"
}

run_merge() {
  export LIVE_DRAFT="$1" LIVE_STATE="$2" PAYLOAD_DRAFT="$3"
  : >"${GH_LOG}"
  local bin="${BATS_TEST_TMPDIR}/bin" script="${BATS_TEST_TMPDIR}/merge.sh" line
  write_gh_stub "${bin}"
  {
    while IFS= read -r line; do
      [ -n "${line}" ] && printf 'export %q\n' "${line}"
    done < <(merge_step '.env // {} | to_entries | .[] | .key + "=" + .value' | subst_expr)
    merge_step '.run' | subst_expr
  } >"${script}"
  PATH="${bin}:${PATH}" bash --noprofile --norc -eo pipefail "${script}"
}

@test "main.yaml has exactly the jobs gate, merge, notify" {
  run yq '.jobs | keys | sort | join(" ")' "${MAIN}"
  echo "jobs: ${output}"
  [ "${output}" = "gate merge notify" ]
}

@test "triggers: pull_request, push, workflow_dispatch only (no merge_group)" {
  run events
  echo "events: ${output//$'\n'/ }"
  [ "$(sort <<<"${output}" | tr '\n' ' ')" = "pull_request push workflow_dispatch " ]
}

@test "pull_request types: opened, synchronize, reopened, ready_for_review, edited" {
  run yq '.on.pull_request.types // [] | sort | join(" ")' "${MAIN}"
  echo "types: ${output}"
  [ "${output}" = "edited opened ready_for_review reopened synchronize" ]
}

@test "push runs on main only" {
  run yq '.on.push.branches // [] | join(" ")' "${MAIN}"
  echo "push.branches: ${output}"
  [ "${output}" = "main" ]
  run yq '.on.push | has("tags")' "${MAIN}"
  [ "${output}" = "false" ]
}

@test "top-level permissions are empty ({})" {
  run yq -o=json -I=0 '.permissions' "${MAIN}"
  echo "permissions: ${output}"
  [ "${output}" = "{}" ]
}

@test "concurrency: one group per PR or ref, cancel-in-progress" {
  local group cancel
  group="$(yq '.concurrency.group // ""' "${MAIN}")"
  cancel="$(yq '.concurrency["cancel-in-progress"] | tostring' "${MAIN}")"
  echo "group=[${group}] cancel-in-progress=[${cancel}]"
  contains_all "${group}" "github.event.pull_request.number" "github.ref"
  [ "${cancel}" = "true" ]
}

@test "no job calls a reusable workflow (no build-worker, publish, release)" {
  run yq '[.jobs[] | select(has("uses"))] | length' "${MAIN}"
  echo "jobs with uses: ${output}"
  [ "${output}" = "0" ]
}

@test "no arm64 anywhere in main.yaml (values, not comments)" {
  run yq '[.. | select(tag == "!!str") | select(test("arm64|aarch64|-arm"))] | .[]' "${MAIN}"
  echo "arm values: ${output:-<none>}"
  [ -z "${output}" ]
}

@test "main.yaml names no other repo's issues" {
  run grep -nE '[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+|/issues/[0-9]+|[^&{]#[0-9]+' "${MAIN}"
  echo "${output:-<none>}"
  [ "${status}" -ne 0 ]
}

@test "gate: check name exactly 'gate', no matrix" {
  run yq '.jobs.gate | ((.name // "gate") == "gate") and (has("strategy") | not)' "${MAIN}"
  [ "${output}" = "true" ]
}

@test "gate: runs on GitHub-hosted ubuntu-24.04 with a timeout" {
  run yq '.jobs.gate["runs-on"] // ""' "${MAIN}"
  echo "runs-on: ${output}"
  [ "${output}" = "ubuntu-24.04" ]
  run yq '.jobs.gate["timeout-minutes"] // 0' "${MAIN}"
  echo "timeout-minutes: ${output}"
  [ "${output}" -gt 0 ]
}

@test "gate: permissions are contents: read only" {
  run job_perms gate
  echo "permissions: ${output}"
  [ "${output}" = '{"contents":"read"}' ]
}

@test "gate: checks out, then runs the Docker gate (./script/local/test.sh)" {
  local co gate
  co="$(yq '.jobs.gate.steps // [] | to_entries | map(select((.value.uses // "") | test("^actions/checkout@"))) | .[0].key // -1' "${MAIN}")"
  gate="$(yq '.jobs.gate.steps // [] | to_entries | map(select((.value.run // "") | test("(^|[ ;&])\./script/local/test\.sh"))) | .[0].key // -1' "${MAIN}")"
  echo "checkout step=${co} gate step=${gate}"
  [ "${co}" -ge 0 ]
  [ "${gate}" -gt "${co}" ]
}

@test "gate: after checkout and before the Docker gate, runs ./script/local/lint.sh with no argument (fmt and clippy)" {
  local co lint gate
  co="$(yq '.jobs.gate.steps // [] | to_entries | map(select((.value.uses // "") | test("^actions/checkout@"))) | .[0].key // -1' "${MAIN}")"
  lint="$(yq '.jobs.gate.steps // [] | to_entries | map(select((.value.run // "") | test("(^|[ ;&])\./script/local/lint\.sh *(\n|$)"))) | .[0].key // -1' "${MAIN}")"
  gate="$(yq '.jobs.gate.steps // [] | to_entries | map(select((.value.run // "") | test("(^|[ ;&])\./script/local/test\.sh"))) | .[0].key // -1' "${MAIN}")"
  echo "checkout step=${co} lint step=${lint} gate step=${gate}"
  [ "${co}" -ge 0 ]
  [ "${lint}" -gt "${co}" ]
  [ "${gate}" -gt "${lint}" ]
}

@test "gate: no step continues on error" {
  run yq '[.jobs.gate.steps // [] | .[] | select((.["continue-on-error"] // false) != false)] | length' "${MAIN}"
  echo "steps with continue-on-error: ${output}"
  [ "${output}" = "0" ]
}

@test "gate: lint.sh with no argument runs cargo fmt --all --check and clippy -D warnings in the devel image" {
  local lint="${RS_SRC}/script/local/lint.sh"
  contains_all "$(cat "${lint}")" \
    "cargo fmt --all --check" \
    "cargo clippy --workspace --all-targets --locked -- -D warnings" \
    "./script/build.sh devel" \
    "rs_compose_run devel"
}

@test "merge: needs gate" {
  run job_needs merge
  echo "needs: ${output//$'\n'/ }"
  grep -qx gate <<<"${output}"
}

@test "merge: only for a same-repo pull request into main" {
  run job_if merge
  echo "if: ${output}"
  contains_all "${output}" \
    "github.event_name == 'pull_request'" \
    "github.event.pull_request.base.ref == 'main'" \
    "github.event.pull_request.head.repo.full_name == github.repository"
  [[ "${output}" != *"||"* ]]
}

@test "merge: job if does not gate on the event payload draft flag" {
  run job_if merge
  echo "if: ${output}"
  [[ "${output}" != *"pull_request.draft"* ]]
}

@test "merge: live PR draft and open -> no merge, success" {
  run run_merge true OPEN true
  echo "${output}"
  echo "gh calls:"
  cat "${GH_LOG}"
  [ "${status}" -eq 0 ]
  [ -z "$(grep '^pr merge' "${GH_LOG}" || true)" ]
}

@test "merge: live PR closed -> no merge, success" {
  run run_merge false CLOSED false
  echo "${output}"
  echo "gh calls:"
  cat "${GH_LOG}"
  [ "${status}" -eq 0 ]
  [ -z "$(grep '^pr merge' "${GH_LOG}" || true)" ]
}

@test "merge: live PR already merged -> no merge, success" {
  run run_merge false MERGED false
  echo "${output}"
  echo "gh calls:"
  cat "${GH_LOG}"
  [ "${status}" -eq 0 ]
  [ -z "$(grep '^pr merge' "${GH_LOG}" || true)" ]
}

@test "merge: payload says draft but live PR is ready and open -> merges the gate head sha" {
  run run_merge false OPEN true
  echo "${output}"
  echo "gh calls:"
  cat "${GH_LOG}"
  [ "${status}" -eq 0 ]
  grep -Eq '^pr merge 42 .*--merge( |$)' "${GH_LOG}"
  grep -Eq '^pr merge .*--match-head-commit abc123( |$)' "${GH_LOG}"
}

@test "merge: permissions contents, pull-requests, issues, actions: write" {
  run job_perms merge
  echo "permissions: ${output}"
  [ "${output}" = '{"actions":"write","contents":"write","issues":"write","pull-requests":"write"}' ]
}

@test "merge: gh pr merge --merge --match-head-commit <PR head sha>, never squash or rebase" {
  run job_text merge
  echo "${output}"
  grep -Eq 'gh pr merge .*--merge( |$)' <<<"${output}"
  grep -q -- '--match-head-commit' <<<"${output}"
  contains_all "${output}" "github.event.pull_request.head.sha"
  [ -z "$(grep -E -- '--squash|--rebase|--auto|(^| )-[sr]( |$)' <<<"${output}" || true)" ]
}

@test "merge: closes the OPEN issues from closingIssuesReferences after merging" {
  run job_text merge
  echo "${output}"
  contains_all "${output}" "closingIssuesReferences" "OPEN" "gh issue close"
  local m c
  m="$(grep -n 'gh pr merge' <<<"${output}" | head -n1 | cut -d: -f1)"
  c="$(grep -n 'gh issue close' <<<"${output}" | head -n1 | cut -d: -f1)"
  [ -n "${m}" ] && [ -n "${c}" ] && [ "${c}" -gt "${m}" ]
}

@test "merge: then re-runs this workflow on main (gh workflow run main.yaml --ref main)" {
  run job_text merge
  echo "${output}"
  grep -Eq 'gh workflow run +"?main\.yaml"? .*--ref +main' <<<"${output}"
  local c w
  c="$(grep -n 'gh issue close' <<<"${output}" | tail -n1 | cut -d: -f1)"
  w="$(grep -n 'gh workflow run' <<<"${output}" | head -n1 | cut -d: -f1)"
  [ -n "${c}" ] && [ -n "${w}" ] && [ "${w}" -gt "${c}" ]
}

@test "notify: needs gate" {
  run job_needs notify
  echo "needs: ${output//$'\n'/ }"
  grep -qx gate <<<"${output}"
}

@test "notify: always(), not on pull_request, main only, gate success or failure" {
  run job_if notify
  echo "if: ${output}"
  contains_all "${output}" \
    "always()" \
    "github.event_name != 'pull_request'" \
    "github.ref == 'refs/heads/main'" \
    "needs.gate.result == 'success'" \
    "needs.gate.result == 'failure'"
}

@test "notify: permissions are issues: write only" {
  run job_perms notify
  echo "permissions: ${output}"
  [ "${output}" = '{"issues":"write"}' ]
}

@test "notify: failure opens or comments on a fixed-title issue, success closes it" {
  run job_text notify
  echo "${output}"
  grep -Eq '(^|[[:space:]])title=' <<<"${output}"
  contains_all "${output}" "needs.gate.result" "failure" \
    "gh issue create" "gh issue comment" "gh issue close" "--title"
}

#!/usr/bin/env bats
# ros_node-rs#1 follow-up (shared image): the Dockerfile has a `rust-base`
# stage for downstream `FROM`, and `devel` extends it instead of repeating
# the ROS / Rust / colcon layers.

setup() {
  load test_helper
}

# "<stage> <parent>" per `FROM <parent> AS <stage>` line (case-insensitive,
# --platform=... flags skipped).
dockerfile_stages() {
  awk 'toupper($1) == "FROM" {
         n = 2; while ($n ~ /^--/) n++
         if (toupper($(n + 1)) == "AS") print $(n + 2), $n
       }' "${RS_SRC}/Dockerfile"
}

# Stage chain from <stage> up through its FROM parents, one per line.
stage_chain() {
  local s="$1" stages parent
  stages="$(dockerfile_stages)"
  while [ -n "${s}" ]; do
    echo "${s}"
    parent="$(awk -v s="${s}" '$1 == s {print $2}' <<<"${stages}")"
    s="${parent}"
    # stop at an external image (not a stage of this Dockerfile)
    awk -v s="${s}" '$1 == s {f = 1} END {exit !f}' <<<"${stages}" || break
  done
}

@test "Dockerfile defines a rust-base stage" {
  run dockerfile_stages
  echo "${output}"
  grep -q '^rust-base ' <<<"${output}"
}

@test "devel extends rust-base (rust-base is in devel's FROM chain)" {
  run stage_chain devel
  echo "devel chain: ${output//$'\n'/ <- }"
  grep -qx 'rust-base' <<<"${output}"
}

# Issue #9: interface packages from interfaces.repos.

# "<stage> <line>" for every non-comment Dockerfile line (continuations
# joined), so a spec can ask which stage an instruction sits in.
dockerfile_lines_by_stage() {
  awk '
    /^[[:space:]]*#/ { next }
    {
      line = cont $0
      if (sub(/\\[[:space:]]*$/, "", line)) { cont = line " "; next }
      cont = ""
      n = split(line, w, /[[:space:]]+/)
      if (toupper(w[1]) == "FROM") {
        i = 2; while (w[i] ~ /^--/) i++
        if (toupper(w[i + 1]) == "AS") stage = w[i + 2]
      }
      if (stage != "") print stage, line
    }' "${RS_SRC}/Dockerfile"
}

@test "rust-base installs the interfaces-build script at /usr/local/bin/interfaces-build" {
  run dockerfile_lines_by_stage
  grep -E '^rust-base [[:space:]]*COPY .*/usr/local/bin/interfaces-build' <<<"${output}"
}

@test "a stage in devel's FROM chain COPYs interfaces.repos and runs interfaces-build on it" {
  local chain lines
  chain="$(stage_chain devel)"
  lines="$(dockerfile_lines_by_stage)"
  echo "devel chain: ${chain//$'\n'/ <- }"
  local s copy_ok=0 run_ok=0
  while read -r s; do
    grep -qE "^${s} [[:space:]]*COPY .*interfaces\.repos" <<<"${lines}" && copy_ok=1
    grep -qE "^${s} [[:space:]]*RUN .*interfaces-build" <<<"${lines}" && run_ok=1
  done <<<"${chain}"
  echo "COPY interfaces.repos: ${copy_ok}, RUN interfaces-build: ${run_ok}"
  [ "${copy_ok}" -eq 1 ]
  [ "${run_ok}" -eq 1 ]
}

@test "rust-base does not COPY the repo's own interfaces.repos (downstream brings its own)" {
  run dockerfile_lines_by_stage
  ! grep -E '^rust-base [[:space:]]*COPY .*interfaces\.repos' <<<"${output}"
}

@test "a stage in devel's FROM chain COPYs interfaces.packages and passes it to interfaces-build" {
  local chain lines
  chain="$(stage_chain devel)"
  lines="$(dockerfile_lines_by_stage)"
  local s copy_ok=0 run_ok=0
  while read -r s; do
    grep -qE "^${s} [[:space:]]*COPY .*interfaces\.packages" <<<"${lines}" && copy_ok=1
    grep -qE "^${s} [[:space:]]*RUN .*interfaces-build.*interfaces\.packages" <<<"${lines}" && run_ok=1
  done <<<"${chain}"
  echo "COPY interfaces.packages: ${copy_ok}, RUN interfaces-build ... interfaces.packages: ${run_ok}"
  [ "${copy_ok}" -eq 1 ]
  [ "${run_ok}" -eq 1 ]
}

#!/usr/bin/env bats

setup() {
  load test_helper
  export TEMPLATE_CORE
}

@test "the workspace pins the external core to tag v0.1.0-rc1" {
  yq -p toml -oy -e '
    .workspace.dependencies[strenv(CORE)] |
    [
      (.git == "https://github.com/ycpss91255-lab/geometry_compensation"),
      (has("branch") | not),
      (has("path") | not),
      (has("rev") | not),
      (.tag == "v0.1.0-rc1")
    ] | all
  ' "${RS_SRC}/Cargo.toml"
}

@test "Cargo.lock resolves the external core from tag v0.1.0-rc1" {
  local core_source
  core_source="$(yq -p toml -oy -e '.package[] | select(.name == strenv(CORE)) | .source' "${RS_SRC}/Cargo.lock")"
  echo "${core_source}"
  [[ "${core_source}" =~ ^git[+]https://github[.]com/ycpss91255-lab/geometry_compensation[?]tag=v0[.]1[.]0-rc1#[0-9a-f]{40}$ ]]
}

@test "the external core replaces the template directory and dependency" {
  [ ! -e "${RS_SRC}/core" ]
  yq -p toml -oy -e '
    (.workspace.members | map(select(. == "core")) | length == 0) and
    (.workspace.dependencies | has(strenv(TEMPLATE_CORE)) | not)
  ' "${RS_SRC}/Cargo.toml"
  yq -p toml -oy -e '
    (.dependencies[strenv(CORE)].workspace == true) and
    (.dependencies | has(strenv(TEMPLATE_CORE)) | not)
  ' "${RS_SRC}/ros/Cargo.toml"
}

#!/usr/bin/env bats

setup() {
  load test_helper
  export TEMPLATE_CORE
}

@test "the external core is pinned to a git revision or tag" {
  yq -p toml -oy -e '
    .workspace.dependencies[strenv(CORE)] |
    [
      (.git == "https://github.com/ycpss91255-lab/geometry_compensation"),
      (has("branch") | not),
      (has("path") | not),
      (has("rev") != has("tag")),
      (((.rev // "") | test("^[0-9a-fA-F]{7,40}$")) or ((.tag // "") | test("^[^[:space:]]+$")))
    ] | all
  ' "${RS_SRC}/Cargo.toml"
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

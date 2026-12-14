#!/usr/bin/env bats

setup() {
  load test_helper
}

@test "geometry_compensation_core is pinned to a git revision or tag" {
  yq -p toml -oy -e '
    .workspace.dependencies.geometry_compensation_core |
    (.git == "https://github.com/ycpss91255-lab/geometry_compensation") and
    (has("branch") | not) and (has("path") | not) and
    (
      ((has("tag") | not) and ((.rev // "") | test("^[0-9a-fA-F]{7,40}$"))) or
      ((has("rev") | not) and ((.tag // "") | test("^[^[:space:]]+$")))
    )
  ' "${RS_SRC}/Cargo.toml"
}

@test "geometry_compensation_core replaces the template core and node_core dependency" {
  [ ! -e "${RS_SRC}/core" ]
  yq -p toml -oy -e '
    (.workspace.members | map(select(. == "core")) | length == 0) and
    (.workspace.dependencies | has("node_core") | not)
  ' "${RS_SRC}/Cargo.toml"
  yq -p toml -oy -e '
    (.dependencies.geometry_compensation_core.workspace == true) and
    (.dependencies | has("node_core") | not)
  ' "${RS_SRC}/ros/Cargo.toml"
}

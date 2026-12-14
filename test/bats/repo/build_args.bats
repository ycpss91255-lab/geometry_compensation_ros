#!/usr/bin/env bats

setup() {
  load test_helper
}

setup_base_image() {
  yq -p toml -o yaml \
    '[.build.args[] | select(.key == "BASE_IMAGE") | .value] | .[0] // ""' \
    "${RS_SRC}/setup.toml"
}

@test "setup.toml sets BASE_IMAGE in [[build.args]]" {
  run setup_base_image
  echo "setup.toml BASE_IMAGE=${output:-<unset>}"
  [ "${status}" -eq 0 ]
  [ -n "${output}" ]
}

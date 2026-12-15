#!/usr/bin/env bats

setup() {
  load test_helper
  CHECK="${RS_SRC}/test/sh/image_name_check.sh"
  FIXTURES="${RS_SRC}/test/fixtures/image_name"
  WORK="${BATS_TEST_TMPDIR}/repo"
}

stage() {
  rm -rf "${WORK}"
  cp -R "${FIXTURES}/$1" "${WORK}"
}

with_origin() {
  git -C "${WORK}" init -q
  git -C "${WORK}" remote add origin "$1"
}

check_in() {
  cd "$1" || return 1
  run sh "${CHECK}"
  echo "exit=${status}"
  echo "${output}"
}

@test "the checker exists at test/sh/image_name_check.sh" {
  [ -f "${CHECK}" ]
}

@test "a fixture whose names equal GITHUB_REPOSITORY's repo passes" {
  stage match
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

@test "an un-renamed fixture fails" {
  stage stale
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
}

@test "an un-renamed fixture names setup.toml and the expected @basename rule" {
  stage stale
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E 'setup\.toml.*@basename' <<<"${output}"
}

@test "an un-renamed fixture names main.yaml image_name" {
  stage stale
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E '\.github/workflows/main\.yaml.*image_name' <<<"${output}"
}

@test "an un-renamed fixture names main.yaml archive_name_prefix" {
  stage stale
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E '\.github/workflows/main\.yaml.*archive_name_prefix' <<<"${output}"
}

@test "the failure shows both the expected repo name and the stale value" {
  stage stale
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -F 'demo_node-rs' <<<"${output}"
  grep -F 'template_node-rs' <<<"${output}"
}

@test "only the mismatched field is reported" {
  stage match
  sed -i 's/archive_name_prefix: .*/archive_name_prefix: template_node-rs/' \
    "${WORK}/.github/workflows/main.yaml"
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -F 'archive_name_prefix' <<<"${output}"
  [[ "${output}" != *image_name* ]]
  [[ "${output}" != *setup.toml* ]]
}

@test "one stale image_name among several jobs fails" {
  stage match
  sed -i '1,/image_name: /s/image_name: .*/image_name: template_node-rs/' \
    "${WORK}/.github/workflows/main.yaml"
  [ "$(grep -c 'image_name: template_node-rs' "${WORK}/.github/workflows/main.yaml")" -eq 1 ]
  [ "$(grep -c 'image_name: demo_node-rs' "${WORK}/.github/workflows/main.yaml")" -ge 1 ]
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -F 'image_name' <<<"${output}"
}

@test "a string: rule equal to the repo name placed before @basename fails" {
  stage match
  printf '[[image.rules]]\nrule = "string:demo_node-rs"\n\n' >"${WORK}/setup.toml.new"
  cat "${WORK}/setup.toml" >>"${WORK}/setup.toml.new"
  mv "${WORK}/setup.toml.new" "${WORK}/setup.toml"
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E 'setup\.toml.*@basename' <<<"${output}"
  grep -F 'string:demo_node-rs' <<<"${output}"
}

@test "a string: rule after @basename fails" {
  stage match
  printf '\n[[image.rules]]\nrule = "string:demo_node-rs"\n' >>"${WORK}/setup.toml"
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E 'setup\.toml.*string:demo_node-rs' <<<"${output}"
}

@test "@basename after prefix:docker_ and suffix:_ws fails" {
  stage match
  printf '[[image.rules]]\nrule = "prefix:docker_"\n\n[[image.rules]]\nrule = "suffix:_ws"\n\n[[image.rules]]\nrule = "@basename"\n' >"${WORK}/setup.toml"
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E 'setup\.toml.*@basename' <<<"${output}"
  grep -F 'prefix:docker_' <<<"${output}"
}

@test "setup.toml without image rules fails" {
  stage match
  : >"${WORK}/setup.toml"
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -E 'setup\.toml.*@basename' <<<"${output}"
}

@test "this repo's setup.toml starts with @basename and has no string: rule" {
  GITHUB_REPOSITORY=ycpss91255-lab/geometry_compensation_ros check_in "${RS_SRC}"
  [ "${status}" -eq 0 ]
}

@test "a gitignored setup.local.toml override does not fail the check" {
  stage match
  printf '[[image.rules]]\nrule = "string:demo_node-rs-worktree"\n' >"${WORK}/setup.local.toml"
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

@test "without GITHUB_REPOSITORY the repo name comes from an https origin" {
  stage match
  with_origin https://github.com/example-org/demo_node-rs.git
  unset GITHUB_REPOSITORY
  check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

@test "without GITHUB_REPOSITORY the repo name comes from an ssh origin" {
  stage match
  with_origin git@github.com:example-org/demo_node-rs.git
  unset GITHUB_REPOSITORY
  check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

@test "an origin without the .git suffix gives the same repo name" {
  stage match
  with_origin https://github.com/example-org/demo_node-rs
  unset GITHUB_REPOSITORY
  check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

@test "an origin naming another repo fails the matching fixture" {
  stage match
  with_origin https://github.com/example-org/other_node-rs.git
  unset GITHUB_REPOSITORY
  check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -F 'other_node-rs' <<<"${output}"
}

@test "GITHUB_REPOSITORY wins over origin" {
  stage match
  with_origin https://github.com/example-org/other_node-rs.git
  GITHUB_REPOSITORY=example-org/demo_node-rs check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

@test "no GITHUB_REPOSITORY and no git repo fails and says why" {
  stage match
  unset GITHUB_REPOSITORY
  check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -F 'GITHUB_REPOSITORY' <<<"${output}"
  grep -F 'origin' <<<"${output}"
}

@test "a git repo without an origin remote fails and says why" {
  stage match
  git -C "${WORK}" init -q
  unset GITHUB_REPOSITORY
  check_in "${WORK}"
  [ "${status}" -eq 1 ]
  grep -F 'GITHUB_REPOSITORY' <<<"${output}"
  grep -F 'origin' <<<"${output}"
}

@test "an empty GITHUB_REPOSITORY falls back to origin" {
  stage match
  with_origin https://github.com/example-org/demo_node-rs.git
  GITHUB_REPOSITORY= check_in "${WORK}"
  [ "${status}" -eq 0 ]
}

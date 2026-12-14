#!/usr/bin/env bats
# Issue #9: the template ships interfaces.repos at the repo root (comments
# only: a commented vision_interfaces example), and the README's interface
# packages section describes that flow instead of a manual git clone.

setup() {
  load test_helper
}

# Body of the README section "## 介面套件", up to the next "## " heading.
readme_interfaces_section() {
  awk '/^## /{ on = ($0 == "## 介面套件") ; next } on' "${RS_SRC}/README.md"
}

@test "interfaces.repos exists at the repo root" {
  [ -f "${RS_SRC}/interfaces.repos" ]
}

@test "the template's interfaces.repos has only comments and blank lines" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  run grep -vE '^[[:space:]]*(#.*)?$' "${RS_SRC}/interfaces.repos"
  echo "non-comment lines: ${output:-<none>}"
  [ -z "${output}" ]
}

# The commented example of interfaces.repos, uncommented: from the
# `# repositories:` line through the indented lines under it.
repos_example() {
  sed -nE 's/^[[:space:]]*#[[:space:]]?//p' "${RS_SRC}/interfaces.repos" |
    awk '/^repositories:/ { on = 1; print; next } on && /^[[:space:]]+[^[:space:]]/ { print; next } on { exit }'
}

# example_version <entry>: that entry's version in the commented example.
example_version() {
  repos_example | yq ".repositories.$1.version"
}

@test "the template's interfaces.repos example pins vision_interfaces to tag v0.1.0" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  repos_example
  run example_version vision_interfaces
  echo "vision_interfaces version: ${output}"
  [ "${output}" = "v0.1.0" ]
}

@test "README has an interface packages section" {
  run readme_interfaces_section
  [ -n "${output}" ]
}

@test "README interface packages section has no manual git clone" {
  run readme_interfaces_section
  echo "${output}"
  ! grep -q 'git clone' <<<"${output}"
}

@test "README interface packages section explains interfaces.repos, and modules/<name>/ for a pool repo" {
  run readme_interfaces_section
  echo "${output}"
  grep -q 'interfaces.repos' <<<"${output}"
  grep -q 'modules/<name>/' <<<"${output}"
}

# interfaces.packages (beside interfaces.repos): the packages to build, one
# per line. A repo like pipeline_scheduler holds more than its msgs
# package, so only the listed packages (and their dependencies) are built.

@test "the template's interfaces.repos example also pins pipeline_scheduler, to tag v0.1.1" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  repos_example
  run example_version pipeline_scheduler
  echo "pipeline_scheduler version: ${output}"
  [ "${output}" = "v0.1.1" ]
}

@test "README interface packages section shows pipeline_scheduler at v0.1.1, vision_interfaces at v0.1.0" {
  run readme_interfaces_section
  echo "${output}"
  grep -q 'pipeline_scheduler' <<<"${output}"
  grep -q 'v0\.1\.1' <<<"${output}"
  grep -q 'vision_interfaces' <<<"${output}"
  grep -q 'v0\.1\.0' <<<"${output}"
}

@test "interfaces.packages exists at the repo root" {
  [ -f "${RS_SRC}/interfaces.packages" ]
}

@test "the template's interfaces.packages has only comments and blank lines" {
  [ -f "${RS_SRC}/interfaces.packages" ]
  run grep -vE '^[[:space:]]*(#.*)?$' "${RS_SRC}/interfaces.packages"
  echo "non-comment lines: ${output:-<none>}"
  [ -z "${output}" ]
}

@test "the template's interfaces.packages example lists vision_interfaces and pipeline_scheduler_msgs" {
  [ -f "${RS_SRC}/interfaces.packages" ]
  grep -qE '^[[:space:]]*#[[:space:]]*vision_interfaces[[:space:]]*$' "${RS_SRC}/interfaces.packages"
  grep -qE '^[[:space:]]*#[[:space:]]*pipeline_scheduler_msgs[[:space:]]*$' "${RS_SRC}/interfaces.packages"
}

@test "README interface packages section explains interfaces.packages" {
  run readme_interfaces_section
  echo "${output}"
  grep -q 'interfaces.packages' <<<"${output}"
}

# Body of the README section "## 共用映像", up to the next "## " heading.
readme_shared_image_section() {
  awk '/^## /{ on = ($0 == "## 共用映像") ; next } on' "${RS_SRC}/README.md"
}

@test "README shared image section shows a Dockerfile FROM rust-base running interfaces-build" {
  run readme_shared_image_section
  echo "${output}"
  grep -q 'COPY interfaces.repos interfaces.packages' <<<"${output}"
  grep -q 'RUN interfaces-build' <<<"${output}"
}

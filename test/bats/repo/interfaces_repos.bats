#!/usr/bin/env bats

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

@test "interfaces.repos has no comment lines" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  run grep -nE '^[[:space:]]*#' "${RS_SRC}/interfaces.repos"
  echo "comment lines: ${output:-<none>}"
  [ -z "${output}" ]
}

@test "interfaces.repos pins vision_interfaces to tag v0.2.0" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  run yq '.repositories.vision_interfaces.version' "${RS_SRC}/interfaces.repos"
  echo "vision_interfaces version: ${output}"
  [ "${output}" = "v0.2.0" ]
}

@test "interfaces.repos pins pipeline_scheduler to tag v0.2.0-rc2" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  run yq '.repositories.pipeline_scheduler.version' "${RS_SRC}/interfaces.repos"
  echo "pipeline_scheduler version: ${output}"
  [ "${output}" = "v0.2.0-rc2" ]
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

@test "interfaces.repos lists exactly vision_interfaces and pipeline_scheduler" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  run yq '.repositories | keys | sort | .[]' "${RS_SRC}/interfaces.repos"
  echo "entries: ${output:-<none>}"
  [ "${output}" = $'pipeline_scheduler\nvision_interfaces' ]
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

@test "interfaces.packages has no comment lines" {
  [ -f "${RS_SRC}/interfaces.packages" ]
  run grep -nE '^[[:space:]]*#' "${RS_SRC}/interfaces.packages"
  echo "comment lines: ${output:-<none>}"
  [ -z "${output}" ]
}

@test "interfaces.packages lists exactly vision_interfaces and pipeline_scheduler_msgs" {
  [ -f "${RS_SRC}/interfaces.packages" ]
  run grep -vE '^[[:space:]]*$' "${RS_SRC}/interfaces.packages"
  echo "packages: ${output:-<none>}"
  [ "$(sort <<<"${output}")" = $'pipeline_scheduler_msgs\nvision_interfaces' ]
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

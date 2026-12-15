#!/usr/bin/env bats
# Issue #9: interface packages pinned by tag in interfaces.repos and
# built in the image. rust-base ships the build step as a script,
#
#   interfaces-build <repos file> <packages file> [<workspace>]
#
# which checks that every entry's version is a tag on its remote, then
# vcs-imports the entries into <workspace>/src and colcon-builds only the
# packages listed in <packages file> (one name per line, # comments) and
# their dependencies (--packages-up-to) into <workspace>/install (default
# workspace /opt/interfaces, the tree the images source). A listed package
# missing from the imported sources, or a non-empty repos file with no
# packages listed, fails.
#
# No network: a local git repo with a tag holds two packages, the fixture
# interface package (test/fixtures/rs_fixture_msgs, one .msg) and
# rs_fixture_broken, a non-msgs package whose build always fails (it
# depends on a package that does not exist), standing in for the rest of a
# repo like pipeline_scheduler. The broken package is written here, not
# under test/fixtures, where the custom-msg specs colcon-build everything.
# The repos files point at the repo with a file:// URL. Everything is
# written under RS_WS.

IFACE_DIR="${RS_WS:-/tmp/rs_ws}/interfaces"
IFACE_REMOTE="${IFACE_DIR}/remote/fixture_iface"
IFACE_TAG="v0.0.1"
IFACE_ENTRY="fixture_iface"
IFACE_BROKEN="rs_fixture_broken"
IFACE_LIGHT_TAG="v0.0.1-light"
IFACE_POST_TAG_MARKER="POST_TAG_MARKER"

# A local git repo holding rs_fixture_msgs and rs_fixture_broken: tag
# v0.0.1 (annotated) and v0.0.1-light (lightweight) on one commit, branch
# main one commit later.
iface_make_remote() {
  if [[ -d "${IFACE_REMOTE}/.git" ]]; then
    return 0
  fi
  mkdir -p "${IFACE_REMOTE}/rs_fixture_msgs" "${IFACE_REMOTE}/${IFACE_BROKEN}"
  cp -a "${RS_FIXTURES}/rs_fixture_msgs/." "${IFACE_REMOTE}/rs_fixture_msgs/"
  cat >"${IFACE_REMOTE}/${IFACE_BROKEN}/package.xml" <<EOF
<?xml version="1.0"?>
<package format="3">
  <name>${IFACE_BROKEN}</name>
  <version>0.0.0</version>
  <description>Spec fixture: a package whose build always fails.</description>
  <maintainer email="noreply@example.com">ros_node-rs</maintainer>
  <license>Apache-2.0</license>
  <buildtool_depend>ament_cmake</buildtool_depend>
  <depend>rs_fixture_no_such_package</depend>
  <export>
    <build_type>ament_cmake</build_type>
  </export>
</package>
EOF
  cat >"${IFACE_REMOTE}/${IFACE_BROKEN}/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.8)
project(${IFACE_BROKEN})
find_package(rs_fixture_no_such_package REQUIRED)
message(FATAL_ERROR "${IFACE_BROKEN} must never be built")
EOF
  local -a g=(git -C "${IFACE_REMOTE}" -c user.name=spec -c user.email=spec@example.invalid)
  "${g[@]}" init -q -b main
  "${g[@]}" add -A
  "${g[@]}" commit -q -m fixture
  "${g[@]}" tag -a "${IFACE_TAG}" -m "${IFACE_TAG}"
  # A lightweight tag on the same commit, then a commit on main that no tag
  # points at: a build of the tag must not contain its marker file.
  "${g[@]}" tag "${IFACE_LIGHT_TAG}"
  : >"${IFACE_REMOTE}/${IFACE_POST_TAG_MARKER}"
  "${g[@]}" add -A
  "${g[@]}" commit -q -m "after the tag"
}

IFACE_CARGO_REMOTE="${IFACE_DIR}/remote/fixture_cargo_iface"
IFACE_CARGO_ENTRY="fixture_cargo_iface"
IFACE_CARGO_MEMBER="rs_fixture_cargo_core"

iface_make_cargo_remote() {
  if [[ -d "${IFACE_CARGO_REMOTE}/.git" ]]; then
    return 0
  fi
  mkdir -p "${IFACE_CARGO_REMOTE}/rs_fixture_msgs" "${IFACE_CARGO_REMOTE}/core/src"
  cp -a "${RS_FIXTURES}/rs_fixture_msgs/." "${IFACE_CARGO_REMOTE}/rs_fixture_msgs/"
  cat >"${IFACE_CARGO_REMOTE}/Cargo.toml" <<EOF
[workspace]
resolver = "2"
members = ["core"]
EOF
  cat >"${IFACE_CARGO_REMOTE}/core/Cargo.toml" <<EOF
[package]
name = "${IFACE_CARGO_MEMBER}"
version = "0.0.0"
edition = "2021"
EOF
  : >"${IFACE_CARGO_REMOTE}/core/src/lib.rs"
  local -a g=(git -C "${IFACE_CARGO_REMOTE}" -c user.name=spec -c user.email=spec@example.invalid)
  "${g[@]}" init -q -b main
  "${g[@]}" add -A
  "${g[@]}" commit -q -m fixture
  "${g[@]}" tag -a "${IFACE_TAG}" -m "${IFACE_TAG}"
}

iface_build_cargo_once() {
  local ws="${IFACE_DIR}/cargo_ws"
  if [[ ! -f "${ws}.status" ]]; then
    mkdir -p "${IFACE_DIR}"
    iface_make_cargo_remote
    cat >"${IFACE_DIR}/cargo.repos" <<EOF
repositories:
  ${IFACE_CARGO_ENTRY}:
    type: git
    url: file://${IFACE_CARGO_REMOTE}
    version: ${IFACE_TAG}
EOF
    iface_packages "${IFACE_DIR}/cargo_msgs.packages" rs_fixture_msgs
    local rc=0
    interfaces-build "${IFACE_DIR}/cargo.repos" "${IFACE_DIR}/cargo_msgs.packages" "${ws}" \
      >"${ws}.log" 2>&1 || rc=$?
    echo "${rc}" >"${ws}.status"
  fi
}

# iface_repos <file> <version>: a repos file with the one fixture entry.
iface_repos() {
  cat >"$1" <<EOF
repositories:
  ${IFACE_ENTRY}:
    type: git
    url: file://${IFACE_REMOTE}
    version: $2
EOF
}

# iface_packages <file> [names...]: a packages file listing <names>.
iface_packages() {
  local f="$1"
  shift
  printf '# spec packages file\n' >"${f}"
  printf '%s\n' "$@" >>"${f}"
}

# Build the tag-pinned repos file (packages: rs_fixture_msgs only) once
# per run; status + log land next to
# the workspace for the specs below.
iface_build_tag_once() {
  local ws="${IFACE_DIR}/tag_ws"
  if [[ ! -f "${ws}.status" ]]; then
    mkdir -p "${IFACE_DIR}"
    iface_make_remote
    iface_repos "${IFACE_DIR}/tag.repos" "${IFACE_TAG}"
    iface_packages "${IFACE_DIR}/msgs.packages" rs_fixture_msgs
    local rc=0
    interfaces-build "${IFACE_DIR}/tag.repos" "${IFACE_DIR}/msgs.packages" "${ws}" \
      >"${ws}.log" 2>&1 || rc=$?
    echo "${rc}" >"${ws}.status"
  fi
}

setup() {
  load test_helper
  mkdir -p "${IFACE_DIR}"
}

@test "interfaces-build is on PATH in the image" {
  run command -v interfaces-build
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "a tag-pinned entry builds into <workspace>/install" {
  iface_build_tag_once
  cat "${IFACE_DIR}/tag_ws.log"
  [ "$(cat "${IFACE_DIR}/tag_ws.status")" = "0" ]
  [ -f "${IFACE_DIR}/tag_ws/install/setup.bash" ]
}

@test "after sourcing the install tree, ros2 interface show finds the listed package's message" {
  iface_build_tag_once
  [ "$(cat "${IFACE_DIR}/tag_ws.status")" = "0" ] || { cat "${IFACE_DIR}/tag_ws.log"; false; }
  run timeout --signal=INT --kill-after=5 60 bash -c \
    'source "$1/install/setup.bash" && ros2 interface show rs_fixture_msgs/msg/Ping' \
    bash "${IFACE_DIR}/tag_ws"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -q 'seq' <<<"${output}"
}

@test "a branch as version is rejected, naming the entry and the version" {
  iface_make_remote
  iface_repos "${IFACE_DIR}/branch.repos" main
  iface_packages "${IFACE_DIR}/msgs.packages" rs_fixture_msgs
  run interfaces-build "${IFACE_DIR}/branch.repos" "${IFACE_DIR}/msgs.packages" "${IFACE_DIR}/branch_ws"
  echo "${output}"
  [ "${status}" -ne 0 ]
  grep -q "${IFACE_ENTRY}" <<<"${output}"
  grep -q 'main' <<<"${output}"
  # The check runs before anything is imported.
  [ ! -e "${IFACE_DIR}/branch_ws/src/${IFACE_ENTRY}" ]
}

@test "a commit hash as version is rejected, naming the entry and the version" {
  iface_make_remote
  local sha
  sha="$(git -C "${IFACE_REMOTE}" rev-parse HEAD)"
  iface_repos "${IFACE_DIR}/sha.repos" "${sha}"
  iface_packages "${IFACE_DIR}/msgs.packages" rs_fixture_msgs
  run interfaces-build "${IFACE_DIR}/sha.repos" "${IFACE_DIR}/msgs.packages" "${IFACE_DIR}/sha_ws"
  echo "${output}"
  [ "${status}" -ne 0 ]
  grep -q "${IFACE_ENTRY}" <<<"${output}"
  grep -q "${sha}" <<<"${output}"
  [ ! -e "${IFACE_DIR}/sha_ws/src/${IFACE_ENTRY}" ]
}

@test "the tag-pinned build has only the listed package, not the repo's other one" {
  iface_build_tag_once
  [ "$(cat "${IFACE_DIR}/tag_ws.status")" = "0" ] || { cat "${IFACE_DIR}/tag_ws.log"; false; }
  ls "${IFACE_DIR}/tag_ws/install"
  [ -d "${IFACE_DIR}/tag_ws/install/rs_fixture_msgs" ]
  [ ! -e "${IFACE_DIR}/tag_ws/install/${IFACE_BROKEN}" ]
}

@test "a listed package missing from the imported sources fails, naming it" {
  iface_make_remote
  iface_repos "${IFACE_DIR}/tag.repos" "${IFACE_TAG}"
  iface_packages "${IFACE_DIR}/missing.packages" rs_fixture_msgs rs_fixture_not_in_repo
  run interfaces-build "${IFACE_DIR}/tag.repos" "${IFACE_DIR}/missing.packages" "${IFACE_DIR}/missing_ws"
  echo "${output}"
  [ "${status}" -ne 0 ]
  grep -q 'rs_fixture_not_in_repo' <<<"${output}"
}

@test "a non-empty repos file with an empty packages file fails, naming the packages file" {
  iface_make_remote
  iface_repos "${IFACE_DIR}/tag.repos" "${IFACE_TAG}"
  : >"${IFACE_DIR}/none.packages"
  run interfaces-build "${IFACE_DIR}/tag.repos" "${IFACE_DIR}/none.packages" "${IFACE_DIR}/none_ws"
  echo "${output}"
  [ "${status}" -ne 0 ]
  # The message names the packages file that lists nothing.
  grep -q 'none.packages' <<<"${output}"
  [ ! -e "${IFACE_DIR}/none_ws/install/rs_fixture_msgs" ]
}

@test "a non-empty repos file with a comments-only packages file fails, naming the packages file" {
  iface_make_remote
  iface_repos "${IFACE_DIR}/tag.repos" "${IFACE_TAG}"
  iface_packages "${IFACE_DIR}/comments.packages"
  run interfaces-build "${IFACE_DIR}/tag.repos" "${IFACE_DIR}/comments.packages" "${IFACE_DIR}/comments_ws"
  echo "${output}"
  [ "${status}" -ne 0 ]
  # The message names the packages file that lists nothing.
  grep -q 'comments.packages' <<<"${output}"
  [ ! -e "${IFACE_DIR}/comments_ws/install/rs_fixture_msgs" ]
}

@test "an empty repos file with an empty packages file builds, and its install tree can be sourced" {
  : >"${IFACE_DIR}/empty.repos"
  : >"${IFACE_DIR}/empty.packages"
  run interfaces-build "${IFACE_DIR}/empty.repos" "${IFACE_DIR}/empty.packages" "${IFACE_DIR}/empty_ws"
  echo "${output}"
  [ "${status}" -eq 0 ]
  run bash -c 'source "$1/install/setup.bash"' bash "${IFACE_DIR}/empty_ws"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "the repo's interfaces.repos + interfaces.packages build and expose vision_interfaces and pipeline_scheduler_msgs" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  [ -f "${RS_SRC}/interfaces.packages" ]
  run interfaces-build "${RS_SRC}/interfaces.repos" "${RS_SRC}/interfaces.packages" "${IFACE_DIR}/repo_ws"
  echo "${output}"
  [ "${status}" -eq 0 ]
  [ -d "${IFACE_DIR}/repo_ws/install/vision_interfaces" ]
  run timeout --kill-after=5 60 bash -c 'source "$1/install/setup.bash" && ros2 pkg prefix vision_interfaces' bash "${IFACE_DIR}/repo_ws"
  echo "${output}"
  [ "${status}" -eq 0 ]
  [ -d "${IFACE_DIR}/repo_ws/install/pipeline_scheduler_msgs" ]
  run timeout --kill-after=5 60 bash -c 'source "$1/install/setup.bash" && ros2 pkg prefix pipeline_scheduler_msgs' bash "${IFACE_DIR}/repo_ws"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "the image has the interfaces install tree at /opt/interfaces/install" {
  [ -f /opt/interfaces/install/setup.bash ]
}

@test "the test helper sources /opt/interfaces/install (on COLCON_PREFIX_PATH)" {
  echo "COLCON_PREFIX_PATH=${COLCON_PREFIX_PATH:-<unset>}"
  [[ ":${COLCON_PREFIX_PATH:-}:" == *":/opt/interfaces/install:"* ]]
}

@test "the build checks out the pinned tag, not the later commit on main" {
  iface_build_tag_once
  [ "$(cat "${IFACE_DIR}/tag_ws.status")" = "0" ] || { cat "${IFACE_DIR}/tag_ws.log"; false; }
  local src="${IFACE_DIR}/tag_ws/src/${IFACE_ENTRY}"
  [ -d "${src}" ]
  ls -a "${src}"
  [ ! -e "${src}/${IFACE_POST_TAG_MARKER}" ]
}

@test "a lightweight tag passes the tag check" {
  iface_make_remote
  iface_repos "${IFACE_DIR}/light.repos" "${IFACE_LIGHT_TAG}"
  : >"${IFACE_DIR}/light.packages"
  # The tag check runs first; once it passes, the empty packages file is
  # what stops the run (cheaper than a second colcon build).
  run interfaces-build "${IFACE_DIR}/light.repos" "${IFACE_DIR}/light.packages" "${IFACE_DIR}/light_ws"
  echo "${output}"
  [ "${status}" -ne 0 ]
  ! grep -q 'is not a tag' <<<"${output}"
  grep -q 'light.packages lists no packages' <<<"${output}"
}

@test "a version that is a glob matching a tag is rejected as not a tag" {
  iface_make_remote
  iface_repos "${IFACE_DIR}/glob.repos" 'v0.0.*'
  iface_packages "${IFACE_DIR}/msgs.packages" rs_fixture_msgs
  run interfaces-build "${IFACE_DIR}/glob.repos" "${IFACE_DIR}/msgs.packages" "${IFACE_DIR}/glob_ws"
  echo "${output}"
  [ "${status}" -eq 1 ]
  grep -qF "entry ${IFACE_ENTRY}: version v0.0.* is not a tag" <<<"${output}"
  [ ! -e "${IFACE_DIR}/glob_ws/src/${IFACE_ENTRY}" ]
}

@test "an entry with no url is rejected as such, naming the entry" {
  printf 'repositories:\n  %s:\n    type: git\n    version: %s\n' \
    "${IFACE_ENTRY}" "${IFACE_TAG}" >"${IFACE_DIR}/nourl.repos"
  iface_packages "${IFACE_DIR}/msgs.packages" rs_fixture_msgs
  run interfaces-build "${IFACE_DIR}/nourl.repos" "${IFACE_DIR}/msgs.packages" "${IFACE_DIR}/nourl_ws"
  echo "${output}"
  [ "${status}" -eq 1 ]
  grep -qF "entry ${IFACE_ENTRY}: no url" <<<"${output}"
}

@test "an entry with no type is rejected as such, naming the entry" {
  printf 'repositories:\n  %s:\n    url: file://%s\n    version: %s\n' \
    "${IFACE_ENTRY}" "${IFACE_REMOTE}" "${IFACE_TAG}" >"${IFACE_DIR}/notype.repos"
  iface_packages "${IFACE_DIR}/msgs.packages" rs_fixture_msgs
  run interfaces-build "${IFACE_DIR}/notype.repos" "${IFACE_DIR}/msgs.packages" "${IFACE_DIR}/notype_ws"
  echo "${output}"
  [ "${status}" -eq 1 ]
  grep -qF "entry ${IFACE_ENTRY}: type must be git, got ''" <<<"${output}"
}

@test "a repo whose root is a Cargo workspace builds the listed package from its subdirectory (issue #23)" {
  iface_build_cargo_once
  cat "${IFACE_DIR}/cargo_ws.log"
  [ "$(cat "${IFACE_DIR}/cargo_ws.status")" = "0" ]
  [ -d "${IFACE_DIR}/cargo_ws/install/rs_fixture_msgs" ]
}

@test "a repo whose root is a Cargo workspace installs only the listed package, not the workspace members (issue #23)" {
  iface_build_cargo_once
  [ "$(cat "${IFACE_DIR}/cargo_ws.status")" = "0" ] || { cat "${IFACE_DIR}/cargo_ws.log"; false; }
  run find "${IFACE_DIR}/cargo_ws/install" -mindepth 1 -maxdepth 1 -type d -printf '%f\n'
  echo "${output}"
  [ "${output}" = "rs_fixture_msgs" ]
}

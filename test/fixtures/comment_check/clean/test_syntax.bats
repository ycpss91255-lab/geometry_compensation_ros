#!/usr/bin/env bats
# shellcheck shell=bash

@test "a name with # inside" {
  run printf '%s\n' "$#" "${BATS_TEST_NAME#test_}"
  [ "${status}" -eq 0 ]
}

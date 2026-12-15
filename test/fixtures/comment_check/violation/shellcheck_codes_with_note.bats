#!/usr/bin/env bats
@test "x" {
  # shellcheck disable=SC2016,SC2034 # expanded later
  run echo '$HOME'
}

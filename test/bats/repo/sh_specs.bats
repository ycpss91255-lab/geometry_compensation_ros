#!/usr/bin/env bats
# Runs the POSIX sh spec checks of issue #2 in the gate (test-tools image,
# repo mounted read-only). Each script runs from the repo root, prints
# PASS / FAIL lines and exits non-zero on failure; see the scripts for
# what they check.
#   test/sh/node_spec_doc_test.sh      doc/node-spec.md structure
#   test/sh/param_default_lint_test.sh script/lint/param_no_default.sh
#   test/sh/readme_test.sh             README.md (#1: how to create a node
#                                      repo from the template)
#   test/sh/package_names_test.sh      package names only in
#                                      test/package_names.sh (#8)

setup() {
  load test_helper
}

run_spec() {
  cd "${RS_SRC}" || return 1
  run sh "test/sh/$1"
  echo "exit=${status}"
  echo "${output}"
}

@test "doc/node-spec.md covers every #2 spec item (test/sh/node_spec_doc_test.sh)" {
  run_spec node_spec_doc_test.sh
  [ "${status}" -eq 0 ]
}

@test "param default lint passes its fixtures (test/sh/param_default_lint_test.sh)" {
  run_spec param_default_lint_test.sh
  [ "${status}" -eq 0 ]
}

@test "README.md explains the template (test/sh/readme_test.sh)" {
  run_spec readme_test.sh
  [ "${status}" -eq 0 ]
}

@test "package names live only in test/package_names.sh (test/sh/package_names_test.sh)" {
  run_spec package_names_test.sh
  [ "${status}" -eq 0 ]
}

@test "comment check passes its fixtures (test/sh/comment_check_test.sh)" {
  run_spec comment_check_test.sh
  [ "${status}" -eq 0 ]
}

@test "listed paths carry no comments (test/sh/comment_check.sh)" {
  run_spec comment_check.sh
  [ "${status}" -eq 0 ]
}

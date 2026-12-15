#!/bin/sh

CHECK=${CHECK:-test/sh/comment_check.sh}
COMMENT_CHECK_PATHS=${COMMENT_CHECK_PATHS:-test/sh/comment_check.paths}
COMMENT_CHECK_EXCLUDE=${COMMENT_CHECK_EXCLUDE:-test/sh/comment_check.exclude}
FIX=test/fixtures/comment_check
failures=0

fail() {
	echo "FAIL: $*"
	failures=$((failures + 1))
}

finish() {
	if [ "$failures" -ne 0 ]; then
		echo "FAILED: $failures check(s) failed"
		exit 1
	fi
	echo "PASS"
	exit 0
}

run_check() {
	out=$(sh "$CHECK" "$@" 2>&1)
	rc=$?
}

report_lines() {
	printf '%s\n' "$out" | grep -E '^[^:]+:[0-9]+: .+'
}

if [ ! -f "$CHECK" ]; then
	fail "$CHECK does not exist"
	finish
fi

if [ ! -f "$COMMENT_CHECK_PATHS" ]; then
	fail "$COMMENT_CHECK_PATHS does not exist"
else
	grep -qxE "ros/?" "$COMMENT_CHECK_PATHS" || fail "$COMMENT_CHECK_PATHS: missing entry 'ros'"
	if grep -qxE "core/?" "$COMMENT_CHECK_PATHS"; then
		fail "$COMMENT_CHECK_PATHS: unexpected template entry 'core'"
	fi
fi

run_check "$FIX/clean"
[ "$rc" -eq 0 ] || fail "clean fixtures: expected exit 0, got $rc; output:
$out"
if report_lines >/dev/null; then
	fail "clean fixtures: expected no violation lines, got:
$(report_lines)"
fi

WANT_EXCLUDE='test/fixtures/comment_check/violation
test/fixtures/param_lint'

if [ ! -f "$COMMENT_CHECK_EXCLUDE" ]; then
	fail "$COMMENT_CHECK_EXCLUDE does not exist"
else
	got_exclude=$(sed -e 's#/*$##' "$COMMENT_CHECK_EXCLUDE" | grep -v '^$' | sort)
	[ "$got_exclude" = "$(printf '%s\n' "$WANT_EXCLUDE" | sort)" ] ||
		fail "$COMMENT_CHECK_EXCLUDE: expected exactly these entries:
$WANT_EXCLUDE
got:
$got_exclude"
fi

EXPECTED='line_comment.rs|2
doc_outer.rs|1
doc_inner.rs|1
block_comment.rs|3
block_multiline.rs|2
doc_block_outer.rs|5
doc_block_inner.rs|2
trailing_after_code.rs|2
after_string_with_slashes.rs|3
after_raw_string.rs|6
after_char_literal.rs|4
after_lifetime.rs|3
comment_after_spdx.rs|6
line_comment.sh|2
trailing_after_code.sh|2
comment_after_shellcheck.sh|3
after_quoted_hash.sh|2
after_param_expansion.sh|3
after_multiline_string.sh|5
after_heredoc.sh|6
shebang_not_first_line.sh|2
indented_comment.bats|3
comment_in_bash.bash|1
shellcheck_with_note.sh|2
shellcheck_codes_with_note.bats|3
shellcheck_prose.sh|2'

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

nfiles=0
for f in "$FIX"/violation/*; do
	nfiles=$((nfiles + 1))
	name=${f##*/}
	exp=$(printf '%s\n' "$EXPECTED" | grep -F "$name|" | cut -d'|' -f2)
	if [ -z "$exp" ]; then
		fail "test bug: no expected line for fixture $name"
		continue
	fi
	d="$tmpdir/$name"
	mkdir -p "$d"
	cp "$f" "$d/"
	run_check "$d"
	[ "$rc" -eq 1 ] || fail "$name: expected exit 1, got $rc; output:
$out"
	got=$(report_lines)
	if ! printf '%s\n' "$got" | grep -qE "(^|/)$name:$exp: .+"; then
		fail "$name: expected a line '<path>/$name:$exp: <reason>', got:
$out"
	fi
	count=$(printf '%s\n' "$got" | grep -c ':[0-9]*: ')
	[ "$count" -eq 1 ] || fail "$name: expected exactly 1 violation line, got $count:
$got"
done
[ "$nfiles" -eq "$(printf '%s\n' "$EXPECTED" | wc -l)" ] ||
	fail "test bug: expected $(printf '%s\n' "$EXPECTED" | wc -l) violation fixtures, found $nfiles"

run_check "$FIX/violation"
[ "$rc" -eq 1 ] || fail "violation dir: expected exit 1, got $rc"
for spec in $EXPECTED; do
	name=${spec%%|*}
	exp=${spec#*|}
	report_lines | grep -qE "(^|/)$name:$exp: .+" ||
		fail "violation dir: missing report for $name:$exp"
done

run_check "$FIX/clean" "$FIX/violation"
[ "$rc" -eq 1 ] || fail "clean+violation: expected exit 1, got $rc"
if report_lines | grep -q '/clean/'; then
	fail "clean+violation: clean files reported:
$(report_lines | grep '/clean/')"
fi
report_lines | grep -q 'line_comment.rs:2: ' ||
	fail "clean+violation: violation in second path not reported"

run_check "$FIX/violation/doc_outer.rs"
[ "$rc" -eq 1 ] || fail "single file path: expected exit 1, got $rc"
report_lines | grep -qE '(^|/)doc_outer.rs:1: .+' ||
	fail "single file path: missing report for doc_outer.rs:1"

run_check "$FIX/violation/line_comment.sh"
[ "$rc" -eq 1 ] || fail "single sh file path: expected exit 1, got $rc"
report_lines | grep -qE '(^|/)line_comment.sh:2: .+' ||
	fail "single sh file path: missing report for line_comment.sh:2"

for f in shell_syntax.sh test_syntax.bats helper_syntax.bash shellcheck_directives.sh; do
	[ -f "$FIX/clean/$f" ] || fail "test bug: missing clean fixture $f"
done

envdir="$tmpdir/env_paths"
mkdir -p "$envdir/tree"
cp "$FIX/violation/line_comment.rs" "$envdir/tree/"
printf '%s\n' "$envdir/tree" >"$envdir/list"
out=$(COMMENT_CHECK_PATHS="$envdir/list" PATHS="$envdir/missing" sh "$CHECK" 2>&1)
rc=$?
[ "$rc" -eq 1 ] || fail "COMMENT_CHECK_PATHS: expected exit 1 from the listed tree, got $rc; output:
$out"
report_lines | grep -qE '(^|/)line_comment.rs:2: .+' ||
	fail "COMMENT_CHECK_PATHS: missing report for line_comment.rs:2; output:
$out"
out=$(COMMENT_CHECK_PATHS="$envdir/missing" PATHS="$envdir/list" sh "$CHECK" 2>&1)
rc=$?
[ "$rc" -eq 2 ] || fail "PATHS must be ignored: expected exit 2 for a missing COMMENT_CHECK_PATHS list, got $rc; output:
$out"

exdir="$tmpdir/exclude"
mkdir -p "$exdir/tree/keep" "$exdir/tree/skip" "$exdir/tree/skipx"
cp "$FIX/clean/shell_syntax.sh" "$exdir/tree/keep/"
cp "$FIX/violation/line_comment.sh" "$exdir/tree/skip/"
cp "$FIX/violation/line_comment.rs" "$exdir/tree/skip/"
cp "$FIX/violation/trailing_after_code.sh" "$exdir/tree/skipx/"
printf '%s\n' "$exdir/tree" >"$exdir/paths"
: >"$exdir/none"
printf '%s\n' "$exdir/tree/skip" >"$exdir/dir_only"
printf '%s/\n%s\n' "$exdir/tree/skip" "$exdir/tree/skipx/trailing_after_code.sh" >"$exdir/dir_and_file"

run_excluded() {
	out=$(COMMENT_CHECK_PATHS="$exdir/paths" COMMENT_CHECK_EXCLUDE="$1" sh "$CHECK" 2>&1)
	rc=$?
}

run_excluded "$exdir/none"
[ "$rc" -eq 1 ] || fail "exclude none: expected exit 1, got $rc; output:
$out"
[ "$(report_lines | wc -l)" -eq 3 ] || fail "exclude none: expected 3 violation lines, got:
$out"

run_excluded "$exdir/dir_only"
[ "$rc" -eq 1 ] || fail "exclude dir: expected exit 1 for the sibling skipx, got $rc; output:
$out"
if report_lines | grep -q '/skip/'; then
	fail "exclude dir: excluded dir reported:
$(report_lines | grep '/skip/')"
fi
report_lines | grep -qE '/skipx/trailing_after_code.sh:2: .+' ||
	fail "exclude dir: entry must match whole path components, skipx not reported; output:
$out"

run_excluded "$exdir/dir_and_file"
[ "$rc" -eq 0 ] || fail "exclude dir and file: expected exit 0, got $rc; output:
$out"
if report_lines >/dev/null; then
	fail "exclude dir and file: expected no violation lines, got:
$(report_lines)"
fi

for combo in \
	"./$FIX|$FIX/violation" \
	"$FIX|./$FIX/violation" \
	"./$FIX|./$FIX/violation/"; do
	printf '%s\n' "${combo%%|*}" >"$exdir/dot_paths"
	printf '%s\n' "${combo#*|}" >"$exdir/dot_exclude"
	out=$(COMMENT_CHECK_PATHS="$exdir/dot_paths" COMMENT_CHECK_EXCLUDE="$exdir/dot_exclude" sh "$CHECK" 2>&1)
	rc=$?
	[ "$rc" -eq 0 ] || fail "leading ./ (paths '${combo%%|*}', exclude '${combo#*|}'): expected exit 0, got $rc; output:
$out"
	if report_lines | grep -q '/violation/'; then
		fail "leading ./ (paths '${combo%%|*}', exclude '${combo#*|}'): excluded violation fixtures reported:
$(report_lines | grep '/violation/' | head -3)"
	fi
done

out=$(COMMENT_CHECK_PATHS="$exdir/paths" COMMENT_CHECK_EXCLUDE="$exdir/missing" sh "$CHECK" 2>&1)
rc=$?
[ "$rc" -eq 2 ] || fail "missing exclude list: expected exit 2, got $rc; output:
$out"

out=$(COMMENT_CHECK_EXCLUDE="$exdir/dir_only" sh "$CHECK" "$exdir/tree/skip" 2>&1)
rc=$?
[ "$rc" -eq 1 ] || fail "explicit path arguments are not filtered by the exclude list: expected exit 1, got $rc; output:
$out"

run_check "$FIX/does-not-exist"
[ "$rc" -eq 2 ] || fail "nonexistent path: expected exit 2, got $rc"
run_check "$FIX/clean" "$FIX/does-not-exist"
[ "$rc" -eq 2 ] || fail "clean + nonexistent path: expected exit 2, got $rc"

finish

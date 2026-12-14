#!/bin/sh

CHECK=${CHECK:-test/sh/comment_check.sh}
PATHS=${PATHS:-test/sh/comment_check.paths}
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

if [ ! -f "$PATHS" ]; then
	fail "$PATHS does not exist"
else
	for p in core ros; do
		grep -qxE "$p/?" "$PATHS" || fail "$PATHS: missing entry '$p'"
	done
fi

run_check "$FIX/clean"
[ "$rc" -eq 0 ] || fail "clean fixtures: expected exit 0, got $rc; output:
$out"
if report_lines >/dev/null; then
	fail "clean fixtures: expected no violation lines, got:
$(report_lines)"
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
comment_after_spdx.rs|6'

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

nfiles=0
for f in "$FIX"/violation/*.rs; do
	nfiles=$((nfiles + 1))
	name=${f##*/}
	exp=$(printf '%s\n' "$EXPECTED" | grep -F "$name|" | cut -d'|' -f2)
	if [ -z "$exp" ]; then
		fail "test bug: no expected line for fixture $name"
		continue
	fi
	d="$tmpdir/${name%.rs}"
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

run_check "$FIX/does-not-exist"
[ "$rc" -eq 2 ] || fail "nonexistent path: expected exit 2, got $rc"
run_check "$FIX/clean" "$FIX/does-not-exist"
[ "$rc" -eq 2 ] || fail "clean + nonexistent path: expected exit 2, got $rc"

finish

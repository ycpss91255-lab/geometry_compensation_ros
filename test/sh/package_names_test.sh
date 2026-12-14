#!/bin/sh
# Checks that the package names are renameable (ros_node-rs#8): downstream
# repos rename the template's core crate and ROS package to <module>_core and
# <module>_ros, so the tests keep both names in one file,
# test/package_names.sh (variables PKG and CORE), and the README tells how to
# rename them.
# Run: docker run --rm -v "$PWD":/w -w /w alpine:3.20 sh test/sh/package_names_test.sh
# POSIX sh + busybox grep/awk only. Prints FAIL lines, then PASS or FAILED.
#
# The names come from test/package_names.sh itself, so the checks still hold
# after a repo renames them there (as the README says); nothing here spells
# them.

DOC="${DOC:-README.md}"
NAMES_FILE="test/package_names.sh"
failures=0

fail() {
	echo "FAIL: $*"
	failures=$((failures + 1))
}

# Body of section "## <title>": lines after the heading up to the next
# "## " heading (deeper headings belong to the section).
section() {
	awk -v want="## $1" '
		/^## / { insec = ($0 == want); next }
		insec
	' "$DOC"
}

# [package] name of a Cargo.toml.
cargo_name() {
	awk -F'"' '
		/^\[/ { inpkg = ($0 == "[package]"); next }
		inpkg && /^name *=/ { print $2; exit }
	' "$1"
}

if [ ! -f "$NAMES_FILE" ]; then
	echo "FAIL: $NAMES_FILE does not exist"
	echo "FAILED: 1 check(s) failed"
	exit 1
fi
# Plain POSIX sh; it must set both names.
# shellcheck source=SCRIPTDIR/../package_names.sh
. "./$NAMES_FILE"
if [ -z "$PKG" ] || [ -z "$CORE" ]; then
	echo "FAIL: $NAMES_FILE must set PKG and CORE, got PKG='$PKG' CORE='$CORE'"
	echo "FAILED: 1 check(s) failed"
	exit 1
fi
name_re="$PKG|$CORE"

# --- 1. no hard-coded package name in test/ outside test/package_names.sh ----
hits=$(grep -rnIE "$name_re" test | grep -v "^$NAMES_FILE:")
if [ -n "$hits" ]; then
	fail "package names hard-coded in test/ (use PKG / CORE from $NAMES_FILE):"
	printf '%s\n' "$hits" | cut -d: -f1,2 | sed 's/^/  /'
fi
paths=$(find test | grep -E "$name_re")
if [ -n "$paths" ]; then
	fail "package names in file names under test/:"
	printf '%s\n' "$paths" | sed 's/^/  /'
fi

# --- 2. PKG and CORE are the names the manifests declare ----------------------
xml_name=$(sed -n 's:^ *<name>\(.*\)</name> *$:\1:p' ros/package.xml | head -n 1)
[ "$xml_name" = "$PKG" ] ||
	fail "ros/package.xml <name> is '$xml_name', $NAMES_FILE has PKG=$PKG"
[ "$(cargo_name ros/Cargo.toml)" = "$PKG" ] ||
	fail "ros/Cargo.toml [package] name is '$(cargo_name ros/Cargo.toml)', $NAMES_FILE has PKG=$PKG"
[ "$(cargo_name core/Cargo.toml)" = "$CORE" ] ||
	fail "core/Cargo.toml [package] name is '$(cargo_name core/Cargo.toml)', $NAMES_FILE has CORE=$CORE"

# --- 3. README: creating a node repo renames the packages ---------------------
sec='從範本建立 node repo'
if [ ! -f "$DOC" ]; then
	fail "$DOC does not exist"
elif ! grep -qxF "## $sec" "$DOC"; then
	fail "missing heading '## $sec' in $DOC"
else
	body=$(section "$sec")
	if printf '%s\n' "$body" | grep -qF "維持 \`$PKG\`"; then
		fail "section '## $sec' still says to keep (維持) \`$PKG\`"
	fi
	for s in \
		"$CORE" "$PKG" '<module>_core' '<module>_ros' \
		'Cargo.toml' 'core/Cargo.toml' 'ros/Cargo.toml' 'ros/package.xml' \
		'ros/src' 'launch/ros_node.launch.xml' "$NAMES_FILE" \
		'test/fixtures/topic_probe' \
		'cargo update --workspace' 'cargo fmt --all'; do
		printf '%s\n' "$body" | grep -qF -e "$s" ||
			fail "section '## $sec' does not mention '$s'"
	done
	# The rename itself: one line names an old and a new package name.
	printf '%s\n' "$body" | grep -E "$name_re" | grep -qF '<module>_' ||
		fail "section '## $sec' has no line renaming $CORE/$PKG to <module>_core/<module>_ros"
fi

# --- result ---------------------------------------------------------------------
if [ "$failures" -ne 0 ]; then
	echo "FAILED: $failures check(s) failed"
	exit 1
fi
echo "PASS"
exit 0

#!/bin/sh

LIST=${COMMENT_CHECK_PATHS:-test/sh/comment_check.paths}
EXCLUDE=

if [ "$#" -eq 0 ]; then
	if [ ! -f "$LIST" ]; then
		echo "comment_check: $LIST not found" >&2
		exit 2
	fi
	EXCLUDE=${COMMENT_CHECK_EXCLUDE:-test/sh/comment_check.exclude}
	if [ ! -f "$EXCLUDE" ]; then
		echo "comment_check: $EXCLUDE not found" >&2
		exit 2
	fi
	set --
	while IFS= read -r p || [ -n "$p" ]; do
		[ -n "$p" ] && set -- "$@" "$p"
	done <"$LIST"
fi

missing=0
for p in "$@"; do
	if [ ! -e "$p" ]; then
		echo "comment_check: $p does not exist" >&2
		missing=1
	fi
done
[ "$missing" -eq 0 ] || exit 2

files=$(
	for p in "$@"; do
		if [ -d "$p" ]; then
			find "$p" -type f \( -name '*.rs' -o -name '*.sh' -o -name '*.bats' -o -name '*.bash' \)
		else
			printf '%s\n' "$p"
		fi
	done | sed -e 's#//*#/#g' -e 's#^\(\./\)*##' | sort -u | awk -v ex="$EXCLUDE" '
	BEGIN {
		m = 0
		if (ex != "") {
			while ((getline e < ex) > 0) {
				gsub(/\/\/*/, "/", e)
				sub(/^(\.\/)+/, "", e)
				sub(/\/+$/, "", e)
				if (e != "") x[++m] = e
			}
		}
	}
	{
		for (k = 1; k <= m; k++)
			if ($0 == x[k] || index($0, x[k] "/") == 1) next
		print
	}
	'
)

[ -n "$files" ] || exit 0

check_rs() {
	awk -v file="$1" -v q="'" '
	function report(ln, why) {
		print file ":" ln ": " why
		found = 1
	}
	function ident(c) {
		return c ~ /[A-Za-z0-9_]/
	}
	BEGIN { st = "code"; depth = 0; found = 0 }
	{
		s = $0
		n = length(s)
		i = 1
		if (FNR == 1 && substr(s, 1, 2) == "#!" && substr(s, 3, 1) != "[") next
		if (st == "code" && s ~ /^[ \t]*\/\/ SPDX-License-Identifier:/) next
		while (i <= n) {
			c = substr(s, i, 1)
			if (st == "block") {
				if (substr(s, i, 2) == "/*") { depth++; i += 2; continue }
				if (substr(s, i, 2) == "*/") {
					depth--; i += 2
					if (depth == 0) st = "code"
					continue
				}
				i++
				continue
			}
			if (st == "str") {
				if (c == "\\") { i += 2; continue }
				if (c == "\"") st = "code"
				i++
				continue
			}
			if (st == "raw") {
				if (c == "\"" && substr(s, i + 1, hashes) == closer) {
					i += 1 + hashes
					st = "code"
					continue
				}
				i++
				continue
			}
			if (substr(s, i, 2) == "//") {
				report(FNR, "line comment")
				break
			}
			if (substr(s, i, 2) == "/*") {
				report(FNR, "block comment")
				st = "block"; depth = 1; i += 2
				continue
			}
			if (c == "\"") { st = "str"; i++; continue }
			prev = (i > 1) ? substr(s, i - 1, 1) : ""
			if ((c == "r" || (c == "b" && substr(s, i + 1, 1) == "r")) && !ident(prev)) {
				j = i + (c == "b" ? 2 : 1)
				h = 0
				while (substr(s, j, 1) == "#") { h++; j++ }
				if (substr(s, j, 1) == "\"") {
					hashes = h
					closer = ""
					for (k = 0; k < h; k++) closer = closer "#"
					st = "raw"
					i = j + 1
					continue
				}
			}
			if (ident(c)) {
				while (i <= n && ident(substr(s, i, 1))) i++
				continue
			}
			if (c == q) {
				nx = substr(s, i + 1, 1)
				if (nx ~ /[A-Za-z_]/ && substr(s, i + 2, 1) != q) {
					i++
					while (i <= n && ident(substr(s, i, 1))) i++
					continue
				}
				i++
				while (i <= n) {
					d = substr(s, i, 1)
					if (d == "\\") { i += 2; continue }
					i++
					if (d == q) break
				}
				continue
			}
			i++
		}
	}
	END { exit found }
	' "$1"
}

check_sh() {
	awk -v file="$1" -v q="'" '
	function report(ln, why) {
		print file ":" ln ": " why
		found = 1
	}
	function wordstart(s, i) {
		return i == 1 || index(meta, substr(s, i - 1, 1)) > 0
	}
	function heredoc(s, i, n,    j, strip, d, c, quote) {
		j = i + 2
		strip = 0
		if (substr(s, j, 1) == "-") { strip = 1; j++ }
		while (j <= n && index(" \t", substr(s, j, 1)) > 0) j++
		d = ""
		quote = ""
		while (j <= n) {
			c = substr(s, j, 1)
			if (quote != "") {
				if (c == quote) quote = ""
				else d = d c
				j++
				continue
			}
			if (c == q || c == "\"") { quote = c; j++; continue }
			if (c == "\\") { d = d substr(s, j + 1, 1); j += 2; continue }
			if (index(meta, c) > 0) break
			d = d c
			j++
		}
		if (d != "") {
			nh++
			hdel[nh] = d
			hstrip[nh] = strip
		}
		return j
	}
	BEGIN { meta = " \t;&|()<>"; st = "code"; depth = 0; nh = 0; hi = 0; found = 0 }
	{
		s = $0
		n = length(s)
		if (st == "heredoc") {
			t = s
			if (hstrip[hi]) sub(/^\t+/, "", t)
			if (t == hdel[hi]) {
				hi++
				if (hi > nh) { st = "code"; nh = 0; hi = 0 }
			}
			next
		}
		if (FNR == 1 && substr(s, 1, 2) == "#!") next
		i = 1
		while (i <= n) {
			c = substr(s, i, 1)
			if (st == "sq") {
				if (c == q) st = "code"
				i++
				continue
			}
			if (st == "dsq" || st == "dq") {
				if (c == "\\") { i += 2; continue }
				if ((st == "dsq" && c == q) || (st == "dq" && c == "\"")) st = "code"
				i++
				continue
			}
			if (st == "param" || st == "arith") {
				if (c == "\\") { i += 2; continue }
				if (c == opener) depth++
				else if (c == closer) {
					depth--
					if (depth == 0) st = "code"
				}
				i++
				continue
			}
			if (c == "\\") { i += 2; continue }
			if (c == q) { st = "sq"; i++; continue }
			if (c == "\"") { st = "dq"; i++; continue }
			if (c == "$" && substr(s, i + 1, 1) == q) { st = "dsq"; i += 2; continue }
			if (c == "$" && substr(s, i + 1, 1) == "{") {
				st = "param"; opener = "{"; closer = "}"; depth = 1; i += 2
				continue
			}
			if (substr(s, i, 3) == "$((" || (substr(s, i, 2) == "((" && wordstart(s, i))) {
				st = "arith"; opener = "("; closer = ")"; depth = 1; i++
				if (c == "$") i++
				continue
			}
			if (substr(s, i, 2) == "<<" && substr(s, i + 2, 1) != "<") {
				i = heredoc(s, i, n)
				continue
			}
			if (substr(s, i, 3) == "<<<") { i += 3; continue }
			if (c == "#" && wordstart(s, i)) {
				t = substr(s, i)
				if (t !~ /^#[ \t]*shellcheck([ \t]+[A-Za-z][A-Za-z0-9_-]*=[^ \t]*)+[ \t]*$/) report(FNR, "line comment")
				break
			}
			i++
		}
		if (st == "code" && nh > 0) { st = "heredoc"; hi = 1 }
	}
	END { exit found }
	' "$1"
}

printf '%s\n' "$files" | while IFS= read -r f; do
	case $f in
	*.sh | *.bats | *.bash) check_sh "$f" ;;
	*) check_rs "$f" ;;
	esac || echo FOUND
done | {
	rc=0
	while IFS= read -r line; do
		if [ "$line" = FOUND ]; then
			rc=1
		else
			printf '%s\n' "$line"
		fi
	done
	exit "$rc"
}

#!/bin/sh

LIST=${PATHS:-test/sh/comment_check.paths}

if [ "$#" -eq 0 ]; then
	if [ ! -f "$LIST" ]; then
		echo "comment_check: $LIST not found" >&2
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
			find "$p" -type f -name '*.rs'
		else
			printf '%s\n' "$p"
		fi
	done | sort -u
)

[ -n "$files" ] || exit 0

printf '%s\n' "$files" | while IFS= read -r f; do
	awk -v file="$f" -v q="'" '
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
	' "$f" || echo FOUND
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

#!/bin/sh
awk '
	# inside a quoted awk program
	{ print }
' "$0" # trailing comment

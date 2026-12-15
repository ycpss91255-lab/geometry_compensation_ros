#!/bin/sh
# shellcheck disable=SC2034
count=$#
base=${0##*/}
rest=${1#*:}
len=${#base}
tag='base#2590'
title="## $base"
word=a#b
esc=\#
printf '%s\n' "$count" "$base" "$rest" "$len" "$tag" "$title" "$word" "$esc"
awk '
	/^## / { insec = 1; next }
	# inside a quoted awk program
	insec { print }
' "$0"
cat <<EOT
# inside a heredoc body
EOT

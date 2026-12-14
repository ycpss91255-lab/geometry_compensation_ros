#!/usr/bin/env bash
# shellcheck disable=SC2034
items=(a b c)
n=${#items[@]}
nl=$'#\n'
echo "${n}${nl}"

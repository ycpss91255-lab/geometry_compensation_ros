#!/bin/sh

repo=${GITHUB_REPOSITORY:-}
if [ -z "${repo}" ]; then
  repo=$(git remote get-url origin 2>/dev/null) || repo=
fi
repo=${repo%/}
repo=${repo%.git}
repo=${repo##*/}
repo=${repo##*:}
if [ -z "${repo}" ]; then
  echo "image_name_check: cannot determine the repo name: set GITHUB_REPOSITORY (owner/repo) or a git remote named origin" >&2
  exit 1
fi

rc=0

mismatch() {
  echo "$1: $2: expected $3, got $4" >&2
  rc=1
}

toml=setup.toml
first=$(yq -p toml -oy '.image.rules[0].rule // ""' "${toml}") || rc=1
if [ "${first}" != "@basename" ]; then
  mismatch "${toml}" "first [[image.rules]] rule" "@basename" "${first:-no rule}"
fi
strings=$(yq -p toml -oy '.image.rules[].rule | select(test("^string:"))' "${toml}") || rc=1
while IFS= read -r rule; do
  [ -n "${rule}" ] || continue
  mismatch "${toml}" "[[image.rules]] rule" "no string: rule" "${rule}"
done <<EOF
${strings}
EOF

yaml=.github/workflows/main.yaml
fields=$(yq '.. | select(key == "image_name" or key == "archive_name_prefix") | (path | join(".")) + " " + (. | tostring)' "${yaml}") || rc=1
while read -r field value; do
  [ -n "${field}" ] || continue
  [ "${value}" = "${repo}" ] || mismatch "${yaml}" "${field}" "${repo}" "${value}"
done <<EOF
${fields}
EOF

exit "${rc}"

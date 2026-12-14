#!/usr/bin/env bash
# interfaces-build <repos file> <packages file> [<workspace>]
#
# Builds the interface packages a node repo pins in interfaces.repos into
# <workspace>/install (default /opt/interfaces, the tree the images and
# the test helper source). Installed in rust-base as
# /usr/local/bin/interfaces-build; the devel chain runs it on the repo's
# own interfaces.repos + interfaces.packages.
#
#   <repos file>     vcstool format. Every entry's version must be a tag
#                    on its remote: a branch or a commit hash is rejected
#                    before anything is imported, so a rebuild always gets
#                    the same sources.
#   <packages file>  the packages to build, one name per line, # comments.
#                    Only these and their dependencies are built
#                    (colcon --packages-up-to): a repo may hold more than
#                    its msgs package.
#
# Both files empty (or comments only) still builds: <workspace>/install
# then holds only colcon's setup scripts, so it can always be sourced.
set -euo pipefail

usage() {
  echo "usage: interfaces-build <repos file> <packages file> [<workspace>]" >&2
  exit 2
}

die() {
  echo "interfaces-build: $*" >&2
  exit 1
}

(($# >= 2 && $# <= 3)) || usage
repos_file="$1"
packages_file="$2"
ws="${3:-/opt/interfaces}"

[[ -f "${repos_file}" ]] || die "repos file not found: ${repos_file}"
[[ -f "${packages_file}" ]] || die "packages file not found: ${packages_file}"

# "<name>\x1f<type>\x1f<url>\x1f<version>" per entry of the repos file.
# \x1f, not a tab: read collapses runs of whitespace IFS characters, so
# an empty field would shift the ones after it.
entries="$(
  python3 - "${repos_file}" <<'EOF'
import sys
import yaml

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    doc = yaml.safe_load(f)
if doc is None:
    sys.exit(0)
repos = doc.get("repositories") if isinstance(doc, dict) else None
if repos is None:
    sys.exit(0)
if not isinstance(repos, dict):
    sys.exit(f"{path}: 'repositories' must be a mapping")
for name, spec in repos.items():
    if not isinstance(spec, dict):
        sys.exit(f"{path}: entry {name}: must be a mapping")
    fields = [str(spec.get(k) or "") for k in ("type", "url", "version")]
    print("\x1f".join([str(name)] + fields))
EOF
)" || die "cannot read ${repos_file}"

# Package names: one per line, # comments and blank lines dropped.
mapfile -t packages < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "${packages_file}" | grep -v '^$' || true)

# Every version must be a tag on the entry's remote.
while IFS=$'\x1f' read -r name type url version; do
  [[ -n "${name}" ]] || continue
  [[ "${type}" == git ]] || die "entry ${name}: type must be git, got '${type}'"
  [[ -n "${url}" ]] || die "entry ${name}: no url"
  [[ -n "${version}" ]] || die "entry ${name}: no version (pin it to a tag)"
  # From /: the caller's cwd may be a checkout git cannot open (a
  # worktree's .git pointing outside a container), which ls-remote reads.
  # ls-remote's patterns are globs ("v1.*" would match tag v1.0), so the
  # listed refs are compared exactly instead. --refs drops the peeled ^{}
  # lines of annotated tags.
  tags="$(cd / && git ls-remote --tags --refs "${url}")" ||
    die "entry ${name}: cannot list the tags of ${url}"
  cut -f2 <<<"${tags}" | grep -xF -- "refs/tags/${version}" >/dev/null ||
    die "entry ${name}: version ${version} is not a tag of ${url} (a branch or commit is not a pin; use a tag)"
done <<<"${entries}"

if [[ -n "${entries}" && ${#packages[@]} -eq 0 ]]; then
  die "${packages_file} lists no packages, but ${repos_file} imports repositories: list the packages to build"
fi

mkdir -p "${ws}/src"
if [[ -n "${entries}" ]]; then
  vcs import --input "${repos_file}" "${ws}/src"
fi

# ROS's setup scripts read unset variables.
set +u
# shellcheck disable=SC1090
source "/opt/ros/${ROS_DISTRO:?ROS_DISTRO is not set}/setup.bash"
set -u

# colcon writes its logs under the workspace, not the caller's cwd.
export COLCON_LOG_PATH="${ws}/log"
cd "${ws}"

mapfile -t pkg_dirs < <(find "${ws}/src" -name package.xml -type f -printf '%h\n' | sort -u)
path_args=(--paths "${ws}/src")
if ((${#pkg_dirs[@]} > 0)); then
  path_args=(--paths "${pkg_dirs[@]}")
fi

if ((${#packages[@]} > 0)); then
  listed="$(colcon list "${path_args[@]}" --names-only)" ||
    die "colcon list failed in ${ws}/src"
  mapfile -t found <<<"${listed}"
  missing=()
  for p in "${packages[@]}"; do
    printf '%s\n' "${found[@]}" | grep -qx -- "${p}" || missing+=("${p}")
  done
  if ((${#missing[@]} > 0)); then
    die "${packages_file} lists packages not in the sources of ${repos_file}: ${missing[*]}"
  fi
fi

select_args=()
if ((${#packages[@]} > 0)); then
  select_args=(--packages-up-to "${packages[@]}")
fi
colcon build \
  "${path_args[@]}" \
  --build-base "${ws}/build" \
  --install-base "${ws}/install" \
  --event-handlers console_direct+ \
  "${select_args[@]}"

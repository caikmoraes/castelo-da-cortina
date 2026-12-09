#!/usr/bin/env bash
# Print the version tag a published commit gets, or nothing when it gets none.
#
#   scripts/next-version.sh <commit>
#
# Versions are tags vMAJOR.MINOR.PATCH. The commit gets:
#   - nothing if it already has a version tag (one version per commit);
#   - v1.0.0 if no version tag exists yet;
#   - nothing if it is part of the latest version's history (a rollback to
#     older code: versions only go up with newer code);
#   - otherwise the latest version bumped by the commits since it:
#       major  a subject like `type!:` / `type(scope)!:`, or a body line
#              starting `BREAKING CHANGE:` / `BREAKING-CHANGE:`;
#       minor  a subject `feat:` / `feat(scope):`;
#       patch  anything else.
# Why a commit gets no tag is printed on stderr.
#
# Exit codes: 0 ok (tag or nothing printed), 64 usage or unknown commit.
set -euo pipefail

[ "$#" -eq 1 ] || { echo "usage: scripts/next-version.sh <commit>" >&2; exit 64; }
if ! commit=$(git rev-parse --verify --quiet "${1}^{commit}"); then
  echo "error: unknown commit: $1" >&2
  exit 64
fi

version_re='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
versions() { git tag "$@" | grep -E "$version_re" | sort -V || true; }

existing=$(versions --points-at "$commit" | tail -n 1)
if [ -n "$existing" ]; then
  echo "No new tag: $commit is already $existing." >&2
  exit 0
fi

latest=$(versions -l 'v*' | tail -n 1)
if [ -z "$latest" ]; then
  echo v1.0.0
  exit 0
fi

if git merge-base --is-ancestor "$commit" "$latest"; then
  echo "No new tag: $commit is older code than $latest (rollback)." >&2
  exit 0
fi

bump="patch"
while IFS= read -r -d '' message; do
  subject=${message%%$'\n'*}
  if [[ $subject =~ ^[A-Za-z]+(\([^\)]*\))?!: ]] ||
     grep -qE '^BREAKING[ -]CHANGE:' <<<"$message"; then
    bump=major
    break
  fi
  [[ $subject =~ ^feat(\([^\)]*\))?: ]] && bump=minor
done < <(git log -z --format='%B' "$latest..$commit")

IFS=. read -r major minor patch <<<"${latest#v}"
case "$bump" in
  major) echo "v$((major + 1)).0.0" ;;
  minor) echo "v$major.$((minor + 1)).0" ;;
  patch) echo "v$major.$minor.$((patch + 1))" ;;
esac

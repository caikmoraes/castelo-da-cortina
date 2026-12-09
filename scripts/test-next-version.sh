#!/usr/bin/env bash
# Test scripts/next-version.sh in a throwaway repository.
#
#   scripts/test-next-version.sh
#
# Needs git and bash only (no network). Prints one line per check and exits 1
# if any check fails.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/next-version.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q -b master
git config user.name test
git config user.email test@example.com

failed=0
commit() { git commit -q --allow-empty -m "$1"; git rev-parse HEAD; }
check() { # <name> <commit> <expected stdout>
  local got
  got=$("$script" "$2" 2>/dev/null)
  if [ "$got" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected '$3', got '$got'"
    failed=1
  fi
}

c1=$(commit "Adiciona página")
check "first version is v1.0.0" "$c1" v1.0.0
git tag v1.0.0 "$c1"
check "a tagged commit gets no new tag" "$c1" ""

c2=$(commit "fix: corrige link")
check "fix bumps the patch" "$c2" v1.0.1
c3=$(commit "Merge pull request #12 from x/y")
check "a plain message bumps the patch" "$c3" v1.0.1
c4=$(commit "feat(galeria): nova categoria")
check "feat bumps the minor" "$c4" v1.1.0
c5=$(commit "feat!: novo layout")
check "type! bumps the major" "$c5" v2.0.0
git tag v1.1.0 "$c4"
check "the bump counts only commits after the latest version" "$c5" v2.0.0
c6=$(commit $'chore: atualiza\n\nBREAKING CHANGE: muda URLs')
check "BREAKING CHANGE in the body bumps the major" "$c6" v2.0.0
git tag v2.0.0 "$c6"

check "an older untagged commit gets no tag (rollback)" "$c2" ""
check "an older tagged commit gets no new tag" "$c4" ""

git tag v10.0.0-rc1 "$c6"
git tag v9.9.9 "$c6"
c7=$(commit "docs: README")
check "versions compare numerically and odd tags are ignored" "$c7" v9.9.10

if "$script" not-a-commit >/dev/null 2>&1; then
  echo "FAIL an unknown commit is refused"; failed=1
else
  echo "ok   an unknown commit is refused"
fi

exit "$failed"

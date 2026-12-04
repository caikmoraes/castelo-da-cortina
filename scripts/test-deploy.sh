#!/usr/bin/env bash
# Local test of scripts/deploy.sh against a folder target (file://), not run in CI.
#
#   scripts/test-deploy.sh
#
# Builds a fake server root with host files and stale site files, publishes the
# remote master into it and checks the deletion boundary, the published paths,
# the log lines, the master-only refusal, a rollback and the dry run.
# Prints PASS/FAIL per check and exits non-zero if any check fails.
#
# Requires git, bash and lftp, and network access to fetch origin/master.
set -euo pipefail

cd "$(dirname "$0")/.."
repo=$(pwd)
deploy="$repo/scripts/deploy.sh"

tmp=$(mktemp -d)
untracked="$repo/img/untracked-test.jpg"
trap 'rm -rf "$tmp" "$untracked"' EXIT
www="$tmp/www"

failures=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; failures=$((failures + 1)); }
check() { # check <description> <command...>
  local desc=$1; shift
  if "$@"; then pass "$desc"; else fail "$desc"; fi
}

# --- fake server root -------------------------------------------------------
mkdir -p "$www/extra" "$www/img/old"
echo 'Options -Indexes' > "$www/.htaccess"
echo 'google-site-verification: google123.html' > "$www/google123.html"
echo 'host file' > "$www/extra/keep.txt"
echo 'stale' > "$www/img/stale.webp"
echo 'stale nested' > "$www/img/old/x.webp"

host_sums() { (cd "$www" && sha256sum .htaccess google123.html extra/keep.txt); }
sums_before=$(host_sums)

tree_sums() { (cd "$www" && find . -type f -print0 | sort -z | xargs -0 sha256sum); }

# --- run 1: publish the remote master (default ref) -------------------------
echo 'untracked' > "$untracked"
echo "== run 1: deploy.sh file://<tmp>/www"
out1="$tmp/run1.log"
rc=0
start=$(date +%s)
"$deploy" "file://$www" > "$out1" 2>&1 || rc=$?
secs=$(( $(date +%s) - start ))
rm -f "$untracked"
sed 's/^/    | /' "$out1"

check "run 1 exits 0" test "$rc" -eq 0

check "a line says Removing old file 'img/stale.webp'" grep -qxF "Removing old file 'img/stale.webp'" "$out1"
check "a line says Removing old directory 'img/old'" grep -qxF "Removing old directory 'img/old'" "$out1"
check "no other Removing line" test "$(grep -c '^Removing ' "$out1" || true)" -eq 2
check "img/stale.webp is gone" test ! -e "$www/img/stale.webp"
check "img/old/ is gone" test ! -e "$www/img/old"

check "a Transferring line names css/style.css" grep -qF "Transferring file 'css/style.css'" "$out1"
for f in index.html robots.txt sitemap.xml; do
  check "a Transferring line names $f" grep -qF "Transferring file '$f'" "$out1"
done
check "no output line contains the temporary folder" bash -c "! grep -qF '$tmp' '$out1'"

check "host files keep their checksums" test "$(host_sums)" = "$sums_before"

for f in index.html robots.txt sitemap.xml css/style.css; do
  check "www/$f exists" test -f "$www/$f"
done
for f in README.md CLAUDE.md scripts .specs; do
  check "www/$f is not published" test ! -e "$www/$f"
done
check "an untracked working-tree file is not published" test ! -e "$www/img/untracked-test.jpg"
check "run 1 takes under 60 s (took ${secs}s)" test "$secs" -lt 60

# --- run 2: same publish again lists nothing in the site folders ------------
echo "== run 2: deploy.sh file://<tmp>/www (again)"
out2="$tmp/run2.log"
rc=0
"$deploy" "file://$www" > "$out2" 2>&1 || rc=$?
sed 's/^/    | /' "$out2"
check "run 2 exits 0" test "$rc" -eq 0
check "run 2 has no Removing line" bash -c "! grep -q '^Removing ' '$out2'"
check "run 2 has exactly the three top-level Transferring lines" \
  test "$(grep '^Transferring file ' "$out2" | sort)" = "$(printf "%s\n" "Transferring file 'index.html'" "Transferring file 'robots.txt'" "Transferring file 'sitemap.xml'" | sort)"

# --- run 3: a commit not on master is refused -------------------------------
dangling=$(git commit-tree "$(git hash-object -t tree /dev/null)" -m test)
echo "== run 3: deploy.sh --ref <dangling commit> file://<tmp>/www"
out3="$tmp/run3.log"
before=$(tree_sums)
rc=0
"$deploy" --ref "$dangling" "file://$www" > "$out3" 2>&1 || rc=$?
sed 's/^/    | /' "$out3"
check "run 3 exits 64 (got $rc)" test "$rc" -eq 64
check "run 3 says refusing: $dangling is not on master" grep -qF "refusing: $dangling is not on master" "$out3"
check "run 3 leaves www/ unchanged" test "$(tree_sums)" = "$before"

# --- run 4: rollback to an older master commit, then forward again ---------
last=$(git log -1 --format=%H origin/master -- javascript/script.js)
old=$(git rev-parse "$last^")
echo "== run 4: deploy.sh --ref <parent of $last> file://<tmp>/www"
out4="$tmp/run4.log"
rc=0
"$deploy" --ref "$old" "file://$www" > "$out4" 2>&1 || rc=$?
sed 's/^/    | /' "$out4"
check "run 4 exits 0" test "$rc" -eq 0
check "run 4 says Transferring file 'javascript/script.js'" grep -qxF "Transferring file 'javascript/script.js'" "$out4"
check "www/javascript/script.js is the older version" \
  bash -c "git show '$old:javascript/script.js' | cmp -s - '$www/javascript/script.js'"
rc=0
"$deploy" "file://$www" > "$tmp/run4b.log" 2>&1 || rc=$?
check "a following default run exits 0" test "$rc" -eq 0
check "a following default run restores master's script.js" \
  bash -c "git show origin/master:javascript/script.js | cmp -s - '$www/javascript/script.js'"
check "overwriting files leaves no backup copies in www/" \
  test -z "$(find "$www" -name '*~*~' -print -quit)"
# File times come from history, so only files changed between the two commits
# are sent again (AC-4.4), not every file of the commit.
check "a following default run transfers only the files changed since the rollback commit" \
  test "$(grep "^Transferring file '[a-z]*/" "$tmp/run4b.log" | sed "s/^Transferring file '\(.*\)'$/\1/" | sort)" \
     = "$(git diff --name-only "$old" origin/master -- css fonts img javascript jsons pages | sort)"

# --- run 5: dry run changes nothing -----------------------------------------
echo 'stale 2' > "$www/img/stale2.webp"
echo 'changed on the server' > "$www/css/style.css"
echo "== run 5: deploy.sh --dry-run file://<tmp>/www"
out5="$tmp/run5.log"
before=$(tree_sums)
rc=0
"$deploy" --dry-run "file://$www" > "$out5" 2>&1 || rc=$?
sed 's/^/    | /' "$out5"
check "run 5 exits 0" test "$rc" -eq 0
check "run 5 names img/stale2.webp" grep -qF "img/stale2.webp" "$out5"
check "run 5 names css/style.css" grep -qxF "Transferring file 'css/style.css'" "$out5"
check "img/stale2.webp still exists" test -f "$www/img/stale2.webp"
check "run 5 changes no file in www/" test "$(tree_sums)" = "$before"
check "no run 5 line contains the target or the temporary folder" bash -c "! grep -qF '$tmp' '$out5'"
check "no run 5 line contains a file: URL" bash -c "! grep -qF 'file:' '$out5'"

# --- missing site file ------------------------------------------------------
root=$(git rev-list --max-parents=0 HEAD)
echo "== missing site file: deploy.sh --ref <root commit> file://<tmp>/www"
rc=0
"$deploy" --ref "$root" "file://$www" > "$tmp/missing.log" 2>&1 || rc=$?
sed 's/^/    | /' "$tmp/missing.log"
check "a commit without robots.txt/sitemap.xml exits 64 (got $rc)" test "$rc" -eq 64

echo
if [ "$failures" -eq 0 ]; then
  echo "All checks passed."
else
  echo "$failures check(s) failed."
  exit 1
fi

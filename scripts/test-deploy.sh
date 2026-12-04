#!/usr/bin/env bash
# Local test of scripts/deploy.sh against a folder target (file://), not run in CI.
#
#   scripts/test-deploy.sh
#
# Builds a fake server root with host files and stale site files, publishes into
# it and checks the deletion boundary, the published paths and the log lines.
# Prints PASS/FAIL per check and exits non-zero if any check fails.
#
# Requires git, bash and lftp.
set -euo pipefail

cd "$(dirname "$0")/.."
repo=$(pwd)
deploy="$repo/scripts/deploy.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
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

# --- run 1: publish HEAD ----------------------------------------------------
echo "== run 1: deploy.sh --ref HEAD file://<tmp>/www"
out1="$tmp/run1.log"
rc=0
"$deploy" --ref HEAD "file://$www" > "$out1" 2>&1 || rc=$?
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

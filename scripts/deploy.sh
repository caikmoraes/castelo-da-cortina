#!/usr/bin/env bash
# Publish the site files of one commit to the server root.
#
#   scripts/deploy.sh [--dry-run] [--ref <commit>] <target>
#
#   <target>  lftp URL of the server root, e.g. sftp://<user>@<host>/<path>
#             (production) or file:///abs/path (local test).
#   --ref     commit to publish (default: origin/master).
#   --dry-run show what would be uploaded and deleted, change nothing.
#
# Only the site files below are published, taken from the commit with
# `git archive` (never from the working tree). The three top-level files are
# always uploaded and never deleted; each site folder is mirrored with
# deletion, so removals can only happen inside those folders.
#
# Environment:
#   LFTP_PASSWORD            account password (if unset, lftp prompts)
#   DEPLOY_KNOWN_HOSTS_FILE  pinned known_hosts file for the SFTP host key
#
# Exit codes: 0 ok, 64 usage/refusal/missing site file, otherwise lftp's code.
#
# Requires git, tar and lftp.
set -euo pipefail

# The site files. Keep in step with the list in README.md.
SITE_TOP_FILES=(index.html robots.txt sitemap.xml)
SITE_FOLDERS=(css fonts img javascript jsons pages)

usage() {
  echo "usage: scripts/deploy.sh [--dry-run] [--ref <commit>] <target>" >&2
  exit 64
}

dry_run=0
ref=origin/master
target=
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --ref) [ "$#" -ge 2 ] || usage; ref=$2; shift 2 ;;
    -*) usage ;;
    *) [ -z "$target" ] || usage; target=$1; shift ;;
  esac
done
[ -n "$target" ] || usage

cd "$(git rev-parse --show-toplevel)"

if ! commit=$(git rev-parse --verify --quiet "${ref}^{commit}"); then
  echo "error: unknown commit: $ref" >&2
  exit 64
fi

missing=()
for path in "${SITE_TOP_FILES[@]}" "${SITE_FOLDERS[@]}"; do
  git cat-file -e "$commit:$path" 2>/dev/null || missing+=("$path")
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "error: commit $commit lacks site files: ${missing[*]}" >&2
  exit 64
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
site="$work/site"
mkdir "$site"
git archive "$commit" -- "${SITE_TOP_FILES[@]}" "${SITE_FOLDERS[@]}" | tar -x -C "$site"

# Build the lftp session. Paths are relative: lftp's remote cwd is the target
# folder after `open`, and its local cwd is the extracted copy after `lcd`.
script="set cmd:fail-exit yes
set net:timeout 20
set net:max-retries 2
"
if [ -n "${DEPLOY_KNOWN_HOSTS_FILE:-}" ]; then
  script+="set sftp:connect-program \"ssh -a -x -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$DEPLOY_KNOWN_HOSTS_FILE\"
"
fi
open_opts=
[ -n "${LFTP_PASSWORD:-}" ] && open_opts=--env-password
script+="open $open_opts \"$target\"
lcd \"$site\"
"
mirror_opts="--reverse --delete --overwrite --verbose=1 --parallel=4"
if [ "$dry_run" -eq 1 ]; then
  mirror_opts+=" --dry-run"
else
  script+="mput ${SITE_TOP_FILES[*]}
"
  for f in "${SITE_TOP_FILES[@]}"; do
    script+="echo \"@@file $f\"
"
  done
fi
for dir in "${SITE_FOLDERS[@]}"; do
  # mirror cannot create a missing relative target folder itself (file://).
  [ "$dry_run" -eq 1 ] || script+="mkdir -p -f $dir
"
  script+="echo \"@@folder $dir\"
mirror $mirror_opts $dir $dir
"
done
script+="bye
"

echo "Publishing commit $commit"

# lftp prints mirror paths relative to the mirrored folder and quotes them as
# `name'. Rewrite each line as 'folder/name' so paths are relative to the
# server root, and turn the markers into log lines for the top-level files.
lftp_rc=0
printf '%s' "$script" > "$work/session.lftp"
lftp -f "$work/session.lftp" | awk '
  /^@@file / { print "Transferring file \047" substr($0, 8) "\047"; next }
  /^@@folder / { folder = substr($0, 10); next }
  match($0, /`[^\047]*\047$/) {
    name = substr($0, RSTART + 1, RLENGTH - 2)
    print substr($0, 1, RSTART - 1) "\047" folder "/" name "\047"
    next
  }
  { print }
' || lftp_rc=$?
if [ "$lftp_rc" -ne 0 ]; then
  echo "error: lftp failed (exit $lftp_rc)" >&2
  exit "$lftp_rc"
fi

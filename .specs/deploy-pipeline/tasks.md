---
feature: deploy-pipeline
artifact: tasks
status: approved
approved: 2026-12-04
---

# Deploy pipeline: Tasks

Based on: spec.md (approved 2026-12-04, amended 2026-12-08), design.md (approved 2026-12-04, amended 2026-12-08: plain FTP, D-9). Read both in full before any task. The IDs cited here (AC-, BR-, NFR-, D-, A-, R-) are defined there.

**How the work is organised**
- **Branch and PR:** everything happens on one feature branch, `deploy-pipeline`. Each code task is one commit, and one pull request carries the whole feature. The owner merges it in T-9.
- **Owner-run tasks** need the hosting panel, the account password or the GitHub repository settings. Claude prepares the exact commands, the owner runs them, and the outcome is written into the task's **Result** line in this file. Any checklist or snippet a task calls for also goes into its Result line.
- **Placeholders** stand for values that must never be written in committed files: `<host>` is the FTP server name (the `DEPLOY_HOST` secret), `<deploy-user>` is the dedicated deploy account, and `<main-user>` is the owner's existing hosting login. `git grep` for the real server name must find nothing in the repository, `.specs/` included.
- **Site files**, the list held in `scripts/deploy.sh`:
  - top-level files: `index.html`, `robots.txt`, `sitemap.xml`;
  - site folders: `css`, `fonts`, `img`, `javascript`, `jsons`, `pages`.
- **Check URLs** (AC-4.1): `https://www.castelodacortina.com.br/` and `https://www.castelodacortina.com.br/sitemap.xml`.
- **Local prerequisites:** `git`, `bash`, `lftp` and `curl`. On Arch, install lftp with `sudo pacman -S lftp`. `shellcheck` and `actionlint` are optional.

## Coverage
| Spec / design ID | Tasks |
|------------------|-------|
| AC-1.1 | T-6, T-9 |
| AC-1.2 | T-9 |
| AC-1.3 | T-6, T-10 |
| AC-1.4 | T-3, T-8 |
| AC-2.1, AC-2.2, AC-2.3 | T-3 |
| AC-3.1 | T-6, T-9 |
| AC-3.2 | T-10 |
| AC-3.3 | T-5, T-10 |
| AC-4.1, AC-4.3 | T-6, T-9 |
| AC-4.2 | T-6 |
| AC-4.4 | T-3, T-4, T-9 |
| AC-4.5 | T-6, T-9 |
| AC-5.1, AC-5.2 | T-6, T-9 |
| AC-5.3, AC-5.4 | T-6 |
| BR-1 | T-3, T-7 |
| BR-2, BR-5 | T-3 |
| BR-3 | T-4, T-5 |
| BR-4 | T-6, T-10 |
| BR-6 | T-6, T-7 |
| BR-7 | T-5, T-6, T-7 |
| BR-8 | T-7 |
| BR-9 | T-4, T-7 |
| BR-10 | T-4, T-6, T-7, T-10 |
| NFR-1 | T-6, T-9, T-10 |
| NFR-2 | T-6 |
| NFR-3 | T-5, T-6 |
| NFR-4 | T-10 |
| NFR-5 | T-5, T-10 |
| D-1 | T-1, T-3 |
| D-2 | T-5, T-6 |
| D-3 | T-1, T-5 |
| D-4 | T-3, T-7 |
| D-5 | superseded by D-9 |
| D-6 | T-3, T-4 |
| D-7 | T-5, T-6, T-10 |
| D-8 | T-3, T-4 |
| D-9 | T-1, T-11 |
| A-1, A-2, A-3 | T-1 |
| A-4 | T-2, T-9 |
| A-5 | T-1, T-3, T-4, T-9 |
| A-6 | T-1, T-9 |
| A-7 | T-2, T-10 |
| A-8 | done in design (2026-12-04) |
| R-1, R-6 | T-1, T-8 |

## S-1: Assumptions confirmed

### T-1: Create the deploy account; check FTP login, the target URL, write rights over existing files and file times (Owner-run)
- **Status:** done
- **Commit:** — (no code; result recorded here)
- **Implements:** A-1, A-2, A-3, A-5 (the FTP part), A-6 (user-name length), D-1, D-3, D-9, R-6
- **Depends on:** —
- **Account:** in the hosting provider's control panel, the owner creates an extra FTP account whose home folder is the site root (`www/`) or the folder above it.
  - The user name must be distinctive, with at least 8 characters and not an ordinary word such as `deploy`. GitHub masks every occurrence of the value in logs, and a short or common name would blank out unrelated log text (A-6).
  - `<main-user>` is the existing login the owner uses today.
- **Tests first** (each check passes only if its expected output is seen):
  1. **Server identity (dropped).** The SFTP host-key check was run on 2026-12-08 and matched, but it no longer applies: the account is FTP-only (D-9).
  2. **A-1, FTP login.** `lftp -u <deploy-user> -e 'set cmd:fail-exit yes; ls; bye' ftp://<host>` asks for the password and lists a folder.
  3. **A-3, landing folder.** In that listing, either `www/` appears (`DEPLOY_PATH=www`) or the live `index.html` appears directly (`DEPLOY_PATH=.`).
  4. **The exact target URL form that `deploy.sh` uses.** `lftp -e 'set cmd:fail-exit yes; cls -l index.html; bye' "ftp://<deploy-user>@<host>/<DEPLOY_PATH>"` lists the live `index.html`. This shows whether lftp reads the URL path relative to the account's home folder.
     - If the user name contains `@` or other special characters, record whether it must be URL-encoded (`%40`).
     - If the path turns out to be absolute, record the form that works, for example `/~/www`, and use it as `DEPLOY_PATH`.
  5. **A-2, write rights over files the main account uploaded.** In the deploy-account session:
     - `get <DEPLOY_PATH>/robots.txt -o /tmp/r.txt`, then `put /tmp/r.txt -o <DEPLOY_PATH>/robots.txt`. The `put` succeeds; the file content is unchanged.
     - `put /tmp/r.txt -o <DEPLOY_PATH>/img/.deploy-check`, then `rm <DEPLOY_PATH>/img/.deploy-check`. Both succeed inside an existing site folder.
     - `mkdir` and `rmdir` of `<DEPLOY_PATH>/.deploy-check` both succeed.
  6. **A-5, file times over FTP.**
     - Make a local folder `chk/` holding `a.txt` with an old time (`touch -d 2020-01-01 chk/a.txt`).
     - `mirror --reverse --verbose=1 chk <DEPLOY_PATH>/.deploy-check`, run twice: the first prints `Transferring file`, the second prints nothing.
     - `cls -l --time-style=%Y-%m-%d <DEPLOY_PATH>/.deploy-check` shows 2020-01-01.
     - Then `touch -d 2019-01-01 chk/a.txt` and mirror again. It prints `Transferring file`: an *older* local time still uploads, which a rollback relies on.
     - Finish with `rm -r <DEPLOY_PATH>/.deploy-check`.
- **Done when:**
  - Checks 2–6 pass.
  - **Result** records `DEPLOY_PATH`, whether the user name needs encoding, and the date. It records no host, user name or password.
  - Stop if check 5 fails: the account's rights must be fixed in the panel first.
  - Stop if check 6 fails, and ask the owner whether to accept full uploads (AC-4.4).
- **Result:** 2026-12-08, partial. The SFTP login of the deploy account failed: the account is FTP-only, and the FTP server answers `AUTH TLS`/`AUTH SSL` with `500 This security scheme is not implemented` (no FTPS). Back to design: the owner chose plain FTP with the dedicated account (D-9), and approved the design and spec amendment the same day. Checks 2–6, rerun over FTP on 2026-12-08:
  - 2–3: login works; the listing shows the site files directly, so **`DEPLOY_PATH=.`**.
  - 4: `ftp://<deploy-user>@<host>/.` lists the live `index.html`; the user name needs **no URL encoding**.
  - 5: overwrite of `robots.txt`, put/rm in `img/`, mkdir/rmdir all succeed (`ALL-OK`).
  - 6: the first mirror transfers, the second transfers nothing, and the server shows the 2020-01-01 time (the server supports `MLSD` and `MFMT`). The older-time upload **failed at first**: against a remote target lftp keeps a newer server file by default. Fixed with `mirror --upload-older` in `deploy.sh` (design changelog); rerun with it, the 2019-01-01 file was uploaded and the server showed 2019-01-01. Test folder removed.

### T-2: Desk-check the runner and concurrency assumptions
- **Status:** done
- **Commit:** — (no code; result recorded here)
- **Implements:** A-4, A-7
- **Depends on:** —
- **Tests first:**
  - **A-4:** GitHub's `ubuntu-latest` runner-image documentation, or `apt-cache policy lftp` in an `ubuntu:24.04` container, shows that lftp can be installed from the Ubuntu archive.
  - **A-7:** GitHub's "Control the concurrency of workflows and jobs" documentation states that with `cancel-in-progress: false`, only the newest pending job in a group is kept and older pending ones are cancelled.
- **Done when:**
  - Both are confirmed, with the source quoted in **Result**.
  - If either is false, stop and go back to design.
- **Result:** 2026-12-04. A-4 confirmed: `ubuntu:24.04` container, `apt-cache policy lftp` → candidate 4.9.2-2ubuntu1.1; `apt-get install -y lftp` took ~6 s. A-7 confirmed: GitHub docs "Control the concurrency of workflows and jobs": "By default, any existing `pending` job or workflow in the same concurrency group will be canceled and the new queued job or workflow will take its place." Also quoted for T-10: "Write access to the repository is required to perform these steps." (manually running a workflow, AC-3.2); "You can re-run a workflow run … up to 30 days after its initial run." and re-runs "use the same `GITHUB_SHA` (commit SHA) and `GITHUB_REF` (git ref) of the original event" (BR-10).

## S-2: `deploy.sh` publishes a master commit correctly to a local target

### T-3: `deploy.sh` publishes a commit's site files within the deletion boundary, plus `test-deploy.sh` run 1
- **Status:** done
- **Commit:** c29ed1b
- **Implements:** D-1, D-4, D-6, D-8 (the `git archive` part), BR-1, BR-2, BR-5, AC-1.4, AC-2.1, AC-2.2, AC-2.3, AC-4.4 (paths and the top-level listing), A-5 (the `file://` part)
- **Depends on:** T-1 (it confirms that lftp works for this host)
- **Tests first:**
  - Create `scripts/test-deploy.sh`. It uses `bash` with `set -euo pipefail`, prints PASS/FAIL per check and exits non-zero on any FAIL.
  - It builds `<tmp>/www/` containing `.htaccess`, `google123.html`, `extra/keep.txt`, `img/stale.webp` and `img/old/x.webp`.
  - **Run 1** is `scripts/deploy.sh --ref HEAD file://<tmp>/www`. T-4 switches it to the default ref. It asserts:
    - The output has `Removing old file 'img/stale.webp'` and `Removing old directory 'img/old'` (folder-prefixed; a deleted folder is one line), and both are gone from `www/` (AC-2.1, AC-2.2, AC-4.4).
    - At least one `Transferring file` line names a folder-prefixed path, for example `css/style.css` (AC-4.4).
    - The output has `Transferring file` lines for `index.html`, `robots.txt` and `sitemap.xml` (AC-4.4 exception).
    - No output line contains `<tmp>` (AC-4.4).
    - `.htaccess`, `google123.html` and `extra/keep.txt` keep the same `sha256sum` (AC-2.3, BR-2).
    - `www/index.html`, `www/robots.txt`, `www/sitemap.xml` and `www/css/style.css` exist (AC-1.4, BR-1).
    - `www/README.md`, `www/CLAUDE.md`, `www/scripts` and `www/.specs` do not exist (BR-1).
  - **Missing-file case:** `deploy.sh --ref $(git rev-list --max-parents=0 HEAD) file://…` exits 64. The root commit predates `robots.txt` and `sitemap.xml`.
  - Confirm that the tests fail first, because `deploy.sh` doesn't exist yet.
- **Code:** create `scripts/deploy.sh` following the design:
  - It holds the site-files list as the single code copy.
  - It parses `--dry-run`, `--ref` and `<target>`.
  - It runs `git archive <ref> -- <site files> | tar -x -C <tmp>`, and exits 64 if any site file is missing from the commit.
  - It runs one lftp session with `cmd:fail-exit yes`, `net:timeout 20` and `net:max-retries 2`.
    - When `LFTP_PASSWORD` is set, it passes `--env-password`.
    - When `DEPLOY_KNOWN_HOSTS_FILE` is set, it sets `sftp:connect-program` to `ssh -a -x -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$DEPLOY_KNOWN_HOSTS_FILE`.
  - In that session it uploads the three top-level files with `mput -O <path>` and prints a `Transferring file '<name>'` line for each one.
  - It runs one `mirror --reverse --delete --verbose=1 --parallel=4` per site folder, with output paths prefixed by the folder name.
  - It exits 0 on success, 64 for usage, refusal or missing files, and with lftp's own code otherwise.
  - It is executable.
- **Done when:**
  - All T-3 tests pass.
  - `bash -n` succeeds on both scripts.
  - `shellcheck` is clean, if installed.

### T-4: `deploy.sh` publishes only master commits, keeps history file times and supports `--dry-run`; plus test runs 2–5
- **Status:** done
- **Commit:** 4c99b58
- **Implements:** D-6, D-8 (file times), BR-3, BR-9 (the fallback publishes the remote `master` whatever the working tree holds), BR-10 (an older commit's files are uploaded), AC-4.4, A-5 (the `file://` part)
- **Depends on:** T-3
- **Tests first:** extend `test-deploy.sh`.
  - **Run 1** now uses the default ref (`origin/master`). It also checks that `img/untracked-test.jpg`, created in the working tree before the run and removed after it, does **not** appear in `www/` (BR-9).
  - **Run 2** repeats run 1. Its output has no `Transferring file` or `Removing old file` line for any path inside the six site folders. It has exactly the three top-level `Transferring` lines (AC-4.4).
  - **Run 3 (refusal):**
    - Create a dangling commit with `git commit-tree $(git hash-object -t tree /dev/null) -m test`.
    - `deploy.sh --ref <it> file://…` exits 64, prints `refusing: … is not on master`, and leaves `www/` unchanged (BR-3).
  - **Run 4 (rollback, BR-10):**
    - Let `old` be the parent of the last `origin/master` commit that changed `javascript/script.js`.
    - `deploy.sh --ref <old> file://…` prints `Transferring file 'javascript/script.js'`, and `www/javascript/script.js` then equals `git show <old>:javascript/script.js`.
    - A following default run restores `git show origin/master:javascript/script.js`.
  - **Run 5 (dry run):**
    - Add a new stale file `img/stale2.webp` to `www/`.
    - `deploy.sh --dry-run file://…` names it in the output.
    - It still exists afterwards, and no file in `www/` changed (compare checksums of the whole tree before and after).
    - No output line contains the target URL or its `<tmp>` path: lftp's dry-run lines (`mkdir`, `rm`) print full URLs, which for SFTP would include the user and host, so `deploy.sh` must rewrite them to site-relative paths too (AC-4.5).
  - Confirm that the new checks fail before the code changes.
- **Code:**
  - The default ref is `origin/master`, after `git fetch origin master`.
  - A ref that is neither `origin/master` nor an ancestor of it exits 64 with `refusing: <commit> is not on master`.
  - Each extracted file's time is set to `git log -1 --format=%ct <ref> -- <path>`.
  - `--dry-run` skips the `mput` and its listing, and passes `--dry-run` to each `mirror`.
- **Done when:**
  - Runs 1–5 and the T-3 tests pass.
  - `shellcheck` is clean, if installed.
  - Run 1 takes under 60 s on the maintainer's machine, as a proxy for NFR-1.

## S-3: The workflow publishes from GitHub

### T-5: Create the `production` environment, its branch rule, secrets and variable (Owner-run)
- **Status:** done
- **Commit:** — (repository settings; result recorded here)
- **Implements:** D-2, D-3, D-7, D-9, BR-3, BR-7, NFR-3, NFR-5, AC-3.3 (the block mechanism)
- **Depends on:** T-1, which provides `DEPLOY_PATH` and the URL-encoding finding.
- **Tests first:**
  - `gh api repos/caikmoraes/castelo-da-cortina/environments/production` shows `deployment_branch_policy` with `custom_branch_policies: true`.
  - `gh api …/environments/production/deployment-branch-policies` lists exactly one policy, `master`, of type `branch`.
  - `gh secret list --env production` lists `DEPLOY_HOST`, `DEPLOY_USER` and `DEPLOY_PASSWORD`, and no `DEPLOY_KNOWN_HOSTS` (D-9).
  - `gh variable list --env production` lists `DEPLOY_PATH`.
  - `gh secret list` at repository level lists none of them.
- **Steps:**
  - Create the environment and its branch policy, in the UI or with `gh api`. Claude prepares the commands.
  - Set `DEPLOY_USER` URL-encoded if T-1 found that necessary.
  - Set every secret with `gh secret set <name> --env production`, which reads the value from a prompt or stdin, never from an argument.
  - **`DEPLOY_PASSWORD` is set to a deliberately wrong value for now.** T-9 uses it to exercise a failing first run before setting the real one.
- **Done when:** every check above shows the expected result, and **Result** records the date and no secret values.
- **Result:** 2026-12-08. Owner created the environment with `gh api` and set the values from shell variables (never as arguments). Checked: `deployment_branch_policy` is `{custom_branch_policies: true, protected_branches: false}`; the only policy is `master` (`branch`); `gh secret list --env production` shows `DEPLOY_HOST`, `DEPLOY_PASSWORD` (deliberately wrong for T-9), `DEPLOY_USER`; `gh variable list --env production` shows `DEPLOY_PATH` = `.`; repository-level secrets and variables are empty.

### T-6: Add `.github/workflows/deploy.yml`
- **Status:** done
- **Commit:** 5050aa6
- **Implements:** D-2, D-5, D-7 (no extra branch job), BR-4, BR-6, BR-7, BR-10 (rollback warning), AC-1.1, AC-1.3, AC-3.1, AC-4.1, AC-4.2, AC-4.3, AC-4.5, AC-5.1, AC-5.2, AC-5.3, AC-5.4, NFR-1, NFR-2, NFR-3
- **Depends on:** T-4
- **Tests first:**
  - **Check snippet (AC-4.1, AC-4.2).** First write the check step's bash in the Result line. Run it locally and confirm:
    - `https://www.castelodacortina.com.br/` passes with 200;
    - `https://www.castelodacortina.com.br/nao-existe-404` fails with `::error::… answered 404`;
    - `https://nao-existe.invalid/` fails with `answered no answer`.

    Then use the same snippet in the step, with the two check URLs.
  - **Lint.** `actionlint .github/workflows/deploy.yml`, using a one-off binary or `docker run --rm -v "$PWD":/repo -w /repo rhysd/actionlint:latest`, reports nothing. Nothing is added to the repository for it.
  - **Static assertions:**
    - `grep -nE 'pull_request|tags:' deploy.yml` finds nothing (AC-1.3, NFR-2).
    - No `${{` appears inside any `run:` block (NFR-3). Check with actionlint's script-injection rule plus a manual read.
    - `grep -nE 'git push|DELETE|PATCH|force' deploy.yml` finds nothing (AC-5.3).
    - `grep -n 'Site published but tag' deploy.yml` finds the message, and its branch ends in `exit 1` (AC-5.4).
    - `actions/checkout@` is followed by a 40-character SHA.
  - Confirm that the lint and the asserts fail or report missing items before the file exists.
- **Code:** a single job, `deploy`, following the design:
  - Triggers: `push` with `branches: [master]`, and `workflow_dispatch`.
  - Permissions: `contents: read` at the top level, `contents: write` on the job.
  - `environment: production`, `concurrency: { group: production-deploy, cancel-in-progress: false }`, `timeout-minutes: 10`.
  - Steps, in order:
    1. Checkout with `fetch-depth: 0` and `persist-credentials: false`.
    2. `sudo apt-get install -y lftp`.
    3. Announce the commit. If it isn't `master`'s head (`git ls-remote origin refs/heads/master`), print `::warning::` naming both SHAs.
    4. Publish:
       - write `DEPLOY_KNOWN_HOSTS` to a mode-600 file;
       - export `DEPLOY_KNOWN_HOSTS_FILE` and `LFTP_PASSWORD`;
       - run `scripts/deploy.sh --ref "$GITHUB_SHA" "sftp://$DEPLOY_USER@$DEPLOY_HOST/$DEPLOY_PATH"`.
    5. Run the check snippet.
    6. Tag `deploy-$(date -u +%Y%m%d-%H%M%S)` with `gh api repos/$GITHUB_REPOSITORY/git/refs`. On failure, print `::error::Site published but tag <name> was not created` and `exit 1`.
  - Secrets and `github.*` values reach `run:` only through `env:`.
- **Done when:** every test above passes.
- **Result:** 2026-12-08. actionlint (rhysd/actionlint:latest, run by the owner) reported nothing. Check snippet, run locally 2026-12-04: `/` → 200 (rc 0); `/nao-existe-404` → `::error::… answered 404` (rc 1); `https://nao-existe.invalid/` → `answered no answer` (rc 1):
  ```bash
  failed=0
  for url in <urls>; do
    code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 20 --retry 2 "$url") || code="no answer"
    if [ "$code" = "200" ]; then echo "$url answered 200"
    else echo "::error::$url answered $code"; failed=1; fi
  done
  exit "$failed"
  ```
  Static asserts passed (no `pull_request`/`tags:`, no `${{` in `run:`, no push/delete/patch/force, AC-5.4 message + `exit 1`, checkout pinned to d23441a = actions/checkout v6). Coordinator added `apt-get update` before installing lftp.

### T-7: Document the pipeline in README.md and CLAUDE.md
- **Status:** done
- **Commit:** 1cef43c
- **Implements:** BR-1, BR-6, BR-7, BR-8, BR-9, BR-10, D-4
- **Depends on:** T-6
- **Tests first:** write this checklist in the Result line, and confirm that it **fails** against the current README.

  The README section "Publicação (deploy)" must state each item below, in Portuguese like the rest of the README:
  1. when it publishes: on every merge to `master`, and through "Run workflow";
  2. how to retry: "Run workflow", or re-run the latest failed run;
  3. how to roll back: re-run an earlier successful run and see its warning; GitHub allows re-runs only up to 30 days after a run, so for older versions, push a revert on `master`;
  4. what the version tags mean, and that a manual publish leaves no tag;
  5. the `production` environment, its four secrets and `DEPLOY_PATH`, and how to refresh the password or host key;
  6. the site-files list and the deletion boundary: only inside the six folders, never at the top of `www/`;
  7. that the Cloudflare cache is not purged, and when to purge by hand (Caching → Purge Everything);
  8. the one-time setup from T-1 and T-5, with `<host>`/`<usuário>` placeholders;
  9. the manual fallback: install `lftp`, run `scripts/deploy.sh --dry-run sftp://<usuário>@<servidor>/<path>`, then run it without `--dry-run`; it publishes the remote `master`;
  10. how to run `scripts/test-deploy.sh`.

  CLAUDE.md "Known quirks" must:
  - no longer say "No deployment config is committed";
  - name the workflow, `scripts/deploy.sh` and the tags;
  - state that a new top-level site file or folder must be added to the list in `deploy.sh` and in the README.
- **Result:** 2026-12-08. Checklist script (31 checks over the README section and CLAUDE.md, one marker per item 1–10 plus: no `scp -r`, old CLAUDE.md note gone, CLAUDE.md names workflow/deploy.sh/tags and the list rule): 26 FAIL before, 0 FAIL after. `git grep -i` for the real server name (run by the coordinator, value not recorded) found nothing. Coordinator removed a README sentence offering `--ref <tag>` as a manual rollback, which contradicts the owner decision (old versions are rolled back by a revert on `master`).
- **Done when:**
  - Every item is present.
  - The old scp instructions are gone.
  - `git grep -n -i '<real server name>'` (run locally with the real value) finds nothing anywhere in the repository, `.specs/` included (BR-7, owner decision).

## S-4: Live on production

### T-8: Dry run against production and review the first-publish deletions (Owner-run)
- **Status:** done
- **Commit:** — (result recorded here)
- **Implements:** R-1, R-6, AC-1.4, A-3 (confirmation)
- **Depends on:** T-1, T-4, T-11
- **Tests first:**
  - On the feature branch, run `scripts/deploy.sh --dry-run "ftp://<deploy-user>@<host>/<DEPLOY_PATH>"`.
    - It publishes the remote `master` content using the working tree's script.
  - **Positive target check (R-6):** in the same target, `lftp … -e 'cls -l index.html; bye'` lists the live `index.html`.
    - Stop if it doesn't.
    - Also stop if the dry run shows zero `Removing old file` lines and transfers every file, which suggests an empty or wrong folder.
  - The owner reviews every `Removing old file` line (R-1).
- **Done when:**
  - The owner confirms the listed deletions, or first rescues files they want to keep (for example by adding them to the repository).
  - **Result** records the number of deletions, the decision, and no host or user.
- **Result:** 2026-12-08. Dry run of `origin/master` c7bc78a against `ftp://<deploy-user>@<host>/.`: **0 deletions** (no `rm`/`rmdir` lines), so R-1 does not materialise. All 373 folder files are listed as `Overwriting old file` + `Transferring file` (css 1, fonts 5, img 349, javascript 1, jsons 13, pages 4): every path already exists on the server, which is the positive target check (R-6, A-3); they differ only in time because the server copies carry manual-upload times, not commit times. The "every file transferred" stop condition was written for an empty or wrong folder; here `Overwriting` shows the live files, so it does not apply. The owner confirmed the folder is `castelo-da-cortina/` (the account's home). Nothing to rescue.

### T-9: Merge, watch the deliberate failing first run, then the first real publish (Owner-run, with Claude checking logs)
- **Status:** todo
- **Commit:** — (merge commit hash recorded here)
- **Implements:** AC-1.1, AC-1.2, AC-3.1, AC-4.1, AC-4.3, AC-4.4, AC-4.5, AC-5.1, AC-5.2, NFR-1, A-4, A-5 (the FTP part), A-6
- **Depends on:** T-5, T-6, T-7, T-8, T-11
- **Tests first** (expected observations, written before merging):
  1. **The merge push starts a run on the merge commit (AC-1.1).** It fails at login because of the wrong password:
     - the run shows red, and the person who merged gets GitHub's failure e-mail if their notification settings allow it (AC-4.3);
     - no new version tag exists (AC-5.2);
     - in `gh run view <id> --log`, a grep finds 0 matches for the host, the user name and the password (AC-4.5, A-6);
     - `scripts/deploy.sh` appears unmasked, which shows masking doesn't garble other text (A-6).
  2. **The owner sets the real `DEPLOY_PASSWORD` and clicks "Run workflow" on `master` (AC-3.1).** This is "run A".
     - It shows green in under 10 min (A-4).
     - The log shows `Publishing commit <head sha>` with no rollback warning.
     - The log shows folder-prefixed `Transferring`/`Removing` lines (AC-4.4) and 200 for both check URLs (AC-4.1). *Dropped 2026-12-09: the check step was removed.*
     - A `v1.0.0` tag points at that SHA (AC-5.1), and it appears unmasked in the log.
     - The log grep again finds 0 matches (AC-4.5).
  3. **Freshness (AC-1.2).** `curl -s 'https://www.castelodacortina.com.br/css/style.css?v=<sha>'` and the same for `pages/contato.html` are identical to `git show <sha>:<path>`.
  4. **A second "Run workflow" ("run B") lists only the three top-level files** (A-5 over FTP, AC-4.4).
- **Done when:** every observation matches, and **Result** records the run IDs (failed, A, B) and the tag names.
- **Result:**

### T-10: Exercise the remaining behaviours on GitHub
- **Status:** todo
- **Commit:** — (result recorded here)
- **Implements:** AC-1.3, AC-3.2, AC-3.3, BR-4, BR-10, NFR-1, NFR-4, NFR-5, D-7, A-7
- **Depends on:**
  - T-9;
  - at least one newer commit on `master` after T-9, for example the PR that records T-9's results. Its push-triggered run publishes and tags it automatically.
- **Tests first** (expected observations):
  1. **NFR-1:** the push-triggered run of that newer commit is green, and the time from the push to the end of the run is under 10 min (record both times).
  2. **AC-1.3:**
     - pushing a throwaway branch `deploy-test` starts no run;
     - `gh run list --workflow deploy.yml --json event` shows only `push` and `workflow_dispatch` events. The version tags started nothing.
  3. **AC-3.3, D-7:**
     - `gh workflow run deploy.yml --ref deploy-test` produces a failed run with GitHub's message that the branch is not allowed to deploy to production, and no step ran;
     - then delete `deploy-test`.
  4. **BR-10:**
     - re-run T-9's "run A", which is now an older commit. It publishes that SHA, logs the rollback warning naming both SHAs, and creates no tag (its log says the commit already has a version, AC-5.1);
     - for a site file that differs between run A's SHA and the head, `curl …?v=<run A sha>` matches `git show <run A sha>:<path>`. If no site file differs, record that the content check was not applicable;
     - a following "Run workflow" on `master` publishes the head again, with no warning, and the same `curl` matches the head version.
  5. **BR-4, A-7:**
     - three "Run workflow" calls in quick succession: the first runs, the second shows "cancelled", and the third runs after the first;
     - re-running the cancelled one publishes its own SHA (BR-10, the cancelled-run case).
  6. **Static checks:**
     - AC-3.2: quote GitHub's documentation that `workflow_dispatch` requires write access;
     - NFR-4: record the repository's Actions log retention from the settings page;
     - NFR-5: re-run T-5's checks; they still hold.
- **Done when:** every observation matches, and **Result** records the run IDs.
- **Result:**

### T-11: Switch `deploy.sh`, the workflow and the docs to plain FTP
- **Status:** done
- **Commit:** (this commit)
- **Implements:** D-9, D-1, R-8, spec AC-4.5 (port 21), NFR-3 (exception)
- **Depends on:** the owner decision of 2026-12-08 (design D-9)
- **Tests first:**
  - `git grep -niE 'sftp|known_hosts|connect-program' -- scripts .github README.md CLAUDE.md` finds nothing but the CLAUDE.md note that the host offers no SFTP.
  - `scripts/test-deploy.sh` still passes every check (the `file://` target is protocol-independent).
  - shellcheck on both scripts and actionlint on the workflow report nothing.
- **Steps:**
  - `deploy.sh`: drop `DEPLOY_KNOWN_HOSTS_FILE` and the `sftp:connect-program` setting; the usage example becomes `ftp://<user>@<host>/<path>`.
  - Workflow: drop the `DEPLOY_KNOWN_HOSTS` secret and its file; the target becomes `ftp://$DEPLOY_USER@$DEPLOY_HOST/$DEPLOY_PATH`.
  - README: FTP instead of SFTP, the unencrypted-transfer warning and password advice (R-8), three secrets, port 21, no host-key steps. CLAUDE.md: FTP.
- **Done when:** the tests above pass.
- **Result:** 2026-12-08. The grep finds only the CLAUDE.md note; `test-deploy.sh` passes all 43 checks; shellcheck (koalaman/shellcheck:stable) and actionlint (rhysd/actionlint:latest) report nothing.

## Owner decisions
- 2026-12-09 — Raised (owner, T-9): semver tags instead of `deploy-YYYYMMDD-HHMMSS`. Decided: `scripts/next-version.sh` computes them from commit messages (spec AC-5.1); T-9 and T-10 expectations updated.
- 2026-12-09 — Raised (T-9): run 48168501979 ("run A") published every file, then failed at the check step because Cloudflare answers 403 to GitHub's runners; the site was live and matched `master`. Decided: remove the check step for now; AC-4.1/AC-4.2 suspended. T-9 run A is repeated after this change merges.
- 2026-12-08 — Raised (T-1): the deploy account is FTP-only and the server has no FTPS. Decided: plain FTP with the dedicated account (design D-9). T-1 check 1 dropped, T-11 added, T-5/T-8/T-9 updated.
- 2026-12-04 — Raised (goldfish critic): the server address is guessable public DNS but hidden in logs, and was written in the design docs. Decided: it stays secret. It is replaced by `<host>` in every committed file, and T-7 checks that it appears nowhere in the repository.

## Changelog
- 2026-12-08 — T-1 done over FTP (`DEPLOY_PATH=.`, no URL encoding); `deploy.sh` mirror gets `--upload-older`, found by T-1 check 6 — Execute (T-1).
- 2026-12-08 — Plain FTP (D-9): T-1 rewritten for FTP with its partial result, T-11 added, the known-hosts file and secret removed from T-5 and T-8, T-7 commit recorded — owner decision on a T-1 finding — Execute (T-1).
- 2026-12-04 — T-3 expects one line for a deleted folder (owner decision, AC-4.4); T-4 run 5 checks that dry-run lines carry no target URL — implementer findings — Execute (T-3).
- 2026-12-04 — Revised after the goldfish review:
  - preamble additions: site-files list, check URLs, placeholders, and a known-hosts file kept outside `/tmp`;
  - the coverage table matches the tasks again (R-1, R-6, D-6, D-7);
  - T-1 checks the exact target URL, overwrites a file the main account uploaded, confirms that an older time still uploads, and requires a distinctive user name;
  - T-3 asserts folder-prefixed paths, the top-level listing and the missing-file exit code;
  - T-4 adds the rollback content run, and run 2 is narrowed to the site folders;
  - T-6 adds tests for AC-5.4 and the `${{` check;
  - T-8 adds a positive target check;
  - T-9 and T-10 name their runs, check masking side effects, add a rollback content check, re-run the cancelled run, and time NFR-1 on a push-triggered run.

  Found in: Tasks.

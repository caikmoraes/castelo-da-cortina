---
feature: deploy-pipeline
artifact: design
status: approved
approved: 2026-12-04
amended: 2026-12-08 (plain FTP, D-9; approved by the owner)
---

# Deploy pipeline: Design

Based on: spec.md (approved 2026-12-04, amended 2026-12-04: US-5, BR-10, AC-4.5)

## Overview
The design has three new files.

1. `scripts/deploy.sh` is a shell script that publishes **one commit of `master`**. It never publishes the working tree. It extracts the site files of that commit into a temporary folder and gives each file the time of the last commit that changed it. It then uses `lftp` over plain FTP (D-9) to upload the three top-level site files and run `mirror --reverse --delete` for each of the six site folders. Because each mirror is scoped to one site folder, deletions can only happen inside those folders, and nothing else directly in `www/` is ever touched (BR-2). Because file times come from git history, only files whose content changed in git are uploaded and listed (AC-4.4).
2. A GitHub Actions workflow, `.github/workflows/deploy.yml`, runs that script on every push to `master` and on manual dispatch. It then tags the published commit with its semver version, computed by `scripts/next-version.sh` (US-5).
3. `scripts/test-deploy.sh` proves the deletion boundary and the change detection locally, against a folder target.

GitHub provides the rest:
- a `production` environment restricted to `master` holds the credentials (NFR-5);
- `concurrency` runs one publish at a time (BR-4);
- secret masking and failure e-mails (AC-4.5, AC-4.3);
- the "Re-run" button, which republishes a run's own commit, is the rollback path (BR-10).

`lftp` is the only new tool, and it is needed. The host accepts passwords only, scp cannot delete (US-2), and lftp handles FTP password logins and scoped mirroring.

## Architecture & components

```mermaid
flowchart LR
  push[push to master] --> wf
  manual[Run workflow] --> wf
  rerun[Re-run of an earlier run = rollback] --> wf
  subgraph wf[".github/workflows/deploy.yml"]
    deploy["job: deploy (environment: production - master only, concurrency: production-deploy, timeout 10 min)"]
  end
  deploy --> script["scripts/deploy.sh --ref SHA"]
  script -->|lftp over plain FTP, password| www[(server castelo-da-cortina/)]
  deploy -->|curl| prod[production / and /sitemap.xml]
  deploy -->|GitHub API| tag[tag vX.Y.Z]
  human[maintainer: manual fallback] --> script
  test[scripts/test-deploy.sh] -->|file:// target| script
```

### `scripts/deploy.sh` (new)
Serves BR-1, BR-2, BR-3, BR-5, BR-9, AC-1.2, AC-1.4, AC-2.1–2.3, AC-4.4.

**Usage:** `scripts/deploy.sh [--dry-run] [--ref <commit>] <target>`, run from anywhere inside the repository.
- `<target>` is an lftp URL. For production it is `ftp://<user>@<host>/<path>` (D-9). For the test it is `file:///<abs path>`. `<path>` is the folder that is the site root, as seen by the deploy account (see A-3).
- `--ref` defaults to `origin/master`. Without `--ref`, the script first runs `git fetch origin master`, so the manual fallback always publishes the remote `master`, whatever branch or local changes the maintainer has (BR-3, BR-9).

**Steps:**
1. **Refuse non-master commits.** Fetch `origin master`. If the commit is not `origin/master` itself or an ancestor of it (`git merge-base --is-ancestor`), exit 64 with `refusing: <commit> is not on master` (BR-3). An ancestor is allowed so that a rollback (BR-10) or the manual fallback with `--ref v1.0.0` works.
2. **Build a clean copy.** `git archive <commit> -- <site files> | tar -x -C <tmp>`. Untracked or modified files in the working tree, such as JPEG originals waiting for `optimize-images.sh`, can never be published.
3. **Set file times from history.** For each extracted file, set its modification time to `git log -1 --format=%ct <commit> -- <path>`, the last commit that changed it. Unchanged files then keep the same time as the copy already on the server (A-5). For 380 files this takes a few seconds.
4. **One `lftp` session.** Connection settings come from the caller (below). The session does:
   - `mput -O <path> index.html robots.txt sitemap.xml`: always uploaded, never deleted (BR-2). `mput` prints nothing, so `deploy.sh` prints `Transferring file '<name>'` for each of the three. They are listed every time (accepted deviation; see D-8).
   - For each site folder `F` in `css fonts img javascript jsons pages`: `mirror --reverse --delete --verbose=1 --parallel=4 <tmp>/F <path>/F`. lftp compares size and modification time. It uploads files that differ in either, creates missing folders, deletes files and folders under `<path>/F` that the commit lacks (AC-2.1, AC-2.2), and sets each uploaded file's remote time to the local one. Its `--verbose=1` output, `Transferring file …` and `Removing old file …`, is the AC-4.4 log. lftp prints paths relative to the mirrored folder, so `deploy.sh` prefixes each line's path with the folder name (`img/stale.webp`), giving paths relative to the server root. A whole deleted folder appears as one `Removing old directory '<folder>'` line (spec AC-4.4). `mirror` also gets `--upload-older`, because against a remote target lftp by default keeps a server file that is newer than the local one, which would stop a rollback from restoring it (found in T-1), and `--overwrite`, so a changed file is replaced in place instead of being logged as removed and re-uploaded, and the session sets `xfer:make-backup no`, because lftp would otherwise leave publicly reachable `<file>~<date>~` backup copies next to every overwritten file. The session opens the full target URL and works with paths relative to it, creating each site folder (`mkdir -p -f`) before mirroring into it, except in a dry run.
   - `--dry-run` passes `--dry-run` to `mirror` and skips the `mput`. It prints what would be uploaded and deleted (rollout step 3).
5. **Exit codes:** `0` on success, `64` for usage, refusal or a missing site file in the commit, and lftp's own non-zero code otherwise.

**Credentials come only from the environment**, so the script holds no host, user or password:
- `LFTP_PASSWORD`: used with `open --env-password`. If unset, lftp prompts, which is the manual-fallback case.
- It always sets `net:timeout 20`, `net:max-retries 2` and `cmd:fail-exit yes`, so any failed command ends the session with a non-zero exit.

**The site-files list** (`index.html robots.txt sitemap.xml css fonts img javascript jsons pages`) appears once in the code, at the top of `deploy.sh`. The README documents the same list for people (spec BR-1). CLAUDE.md states that both must change together.

### `.github/workflows/deploy.yml` (new)
Serves US-1, US-3, US-4, US-5, BR-3, BR-4, BR-6, BR-7, BR-10, NFR-1–5.
- **Triggers:** `push` with `branches: [master]`, and `workflow_dispatch` with no inputs. There is no `pull_request*` trigger (AC-1.3, NFR-2).
- **Top-level permissions:** `contents: read`.
- **Single job `deploy`.** A manual run from another branch is blocked by the `production` environment's branch rule before any step runs; GitHub marks it failed with its own message (AC-3.3, D-7). The job has `environment: production`, `concurrency: { group: production-deploy, cancel-in-progress: false }` (BR-4), `timeout-minutes: 10` (NFR-1) and `permissions: contents: write`, which only this job gets, to create the tag. Its steps:
  1. `actions/checkout` pinned to a full commit SHA, with `fetch-depth: 0` (the full history is needed for step 3 of `deploy.sh`) and `persist-credentials: false`. It checks out `github.sha`, the run's own commit. A re-run keeps its original `github.sha`, which is the rollback mechanism (BR-10).
  2. `sudo apt-get update -qq && sudo apt-get install -y -qq lftp` (A-4).
  3. **Announce:** print `Publishing commit $GITHUB_SHA`. Read the current head of `master` with `git ls-remote origin refs/heads/master`. If it differs, print `::warning::Publishing <sha>, which is not the current head of master (<head>): this is a rollback` (BR-10).
  4. **Publish**, a single step so that the environment carries over:
     - export `LFTP_PASSWORD=$DEPLOY_PASSWORD`;
     - run `scripts/deploy.sh --ref "$GITHUB_SHA" "ftp://$DEPLOY_USER@$DEPLOY_HOST/$DEPLOY_PATH"`.

     The secrets reach the step only through `env:`.
  5. **Check** (AC-4.1, AC-4.2). *Removed 2026-12-09: Cloudflare answers 403 to GitHub's runners; the tag now follows the publish directly.* For each of `https://www.castelodacortina.com.br/` and `…/sitemap.xml`:
     - run `curl -sS -o /dev/null -w '%{http_code}' --max-time 20 --retry 2`. The 20 s limit applies to each attempt, and curl retries only timeouts and 5xx, so the check takes at most about 60 s per URL;
     - capture curl's exit status explicitly (`code=$(curl …) || code="no answer"`), then require `code == 200`, or fail with `::error::<url> answered <code>`;
     - redirects are not followed, so a 301 fails.
  6. **Tag** (AC-5.1, AC-5.4). This runs only if every step before it succeeded:
     - compute the name with `scripts/next-version.sh "$GITHUB_SHA"` (AC-5.1; it reads the tags that the full-history checkout fetched). If it prints nothing, the commit gets no tag: the reason is in the log and the step succeeds;
     - create a lightweight tag on `$GITHUB_SHA` with `gh api repos/$GITHUB_REPOSITORY/git/refs -f ref=refs/tags/<name> -f sha=$GITHUB_SHA`, using `GH_TOKEN: ${{ github.token }}`;
     - if that fails, report `::error::Site published but tag <name> was not created` and exit 1.

     The pipeline only ever creates refs, so existing tags are never moved or deleted (AC-5.3). Tags made with `GITHUB_TOKEN` do not trigger workflows, and the workflow has no tag trigger anyway.
- Any failing step fails the job, and GitHub sends its standard notification (AC-4.3). If any step before the tag step fails, no tag is created (AC-5.2). Nothing retries (BR-6).

### `scripts/test-deploy.sh` (new)
Serves the tests for AC-1.4, AC-2.1–2.3, AC-4.4 and BR-3. It runs locally (needs `lftp`, `git` and `bash`) and is not part of CI.
1. It creates `<tmp>/www/` with these files: `.htaccess`, `google123.html`, `extra/keep.txt`, a stale file `img/stale.webp` and a stale nested folder `img/old/x.webp`.
2. It runs `scripts/deploy.sh file://<tmp>/www` (default ref `origin/master`) and asserts:
   - the stale file and folder are gone; the file appears in a `Removing old file` line and the folder in one `Removing old directory` line;
   - `.htaccess`, `google123.html` and `extra/keep.txt` are unchanged, compared by checksum;
   - `www/index.html` and `www/css/style.css` exist directly in `www/`.
3. It runs the same command a second time and asserts that the output has **no** `Transferring file` or `Removing` lines for the six folders (AC-4.4: unchanged files are not listed).
4. It runs `scripts/deploy.sh --ref <a commit not on master> file://…` and asserts exit code 64 with the refusal message (BR-3). It uses `git commit-tree` on an empty tree to make a dangling commit, so the branch is not changed.

It prints `PASS`/`FAIL` for each check and exits non-zero on any failure.

### Documentation (changed)
Serves BR-8 and BR-9.
- **`README.md`, "Publicação (deploy)":**
  - when the pipeline runs: on every merge to `master`, and through the "Run workflow" button;
  - how to retry (use "Run workflow", or re-run the *latest* failed run);
  - how to roll back: re-run an earlier successful run and check the warning in its log; when that run is older than 30 days, push a revert commit to `master` instead (spec BR-10);
  - what the version tags (`vX.Y.Z`) mean: a record of pipeline publishes only. The manual fallback creates no tag, so after a manual publish the newest tag may not be what is live (spec US-5);
  - the `production` environment, with its secrets and variable;
  - the BR-2 boundary and the site-files list;
  - that the Cloudflare cache is not purged: after a publish, use Caching → Purge Everything when the change must show at once (BR-8);
  - the one-time setup;
  - the manual fallback: `scripts/deploy.sh --dry-run ftp://<user>@<host>/<path>`, then the same command without `--dry-run`.
- **`CLAUDE.md`, "Known quirks":** the "No deployment config is committed" note is replaced with a description of the workflow, `scripts/deploy.sh` and the tags. A rule is added: a new top-level site file or folder must be added to the list in `deploy.sh` and in the README.

## Interfaces & error handling
**The `production` environment** has a deployment-branch rule that allows `master` only (NFR-5). It holds these secrets, none of which are in the repository (BR-7):
- `DEPLOY_HOST` (the FTP server name; secret, and never written in committed files);
- `DEPLOY_USER`, the dedicated FTP account;
- `DEPLOY_PASSWORD`.

There is no host-key secret: plain FTP has no way to check the server's identity (D-9).

It has one variable, which is not secret: `DEPLOY_PATH`, the site root as the deploy account sees it, `.`, because the account opens directly in the site folder (A-3, T-1). The port is the FTP default, 21, and is not configured (AC-4.5).

| Failure | What the maintainer sees | Spec |
|---|---|---|
| Manual run on another branch | GitHub blocks the job: "Branch … is not allowed to deploy to production due to environment protection rules"; run failed | AC-3.3 |
| Environment rule or missing secret | `deploy` fails before connecting; failure e-mail | AC-4.3 |
| Wrong password, account refused | lftp login error; host and user shown as `***`; failure e-mail | AC-4.3, AC-4.5 |
| Connection drop mid-upload | lftp error after 2 retries; partial update stays; retry | BR-6, AC-4.3 |
| Check gets non-200 or no answer | `::error::<url> answered <code>`; no tag; failure e-mail | AC-4.2, AC-5.2 |
| Published, tag creation fails | `::error::Site published but tag … was not created`; failure e-mail | AC-5.4 |
| Run exceeds 10 min | GitHub cancels it as failed; no tag | NFR-1, AC-5.2 |
| Superseded while waiting | Shows "cancelled", not a failure | BR-4 |
| Re-run of an earlier run | Publishes that commit with a rollback warning, then a new tag | BR-10 |

## Data model, migrations & rollout
There is no data model change.

**Rollout:**
1. The owner creates the dedicated FTP account in the hosting panel and runs the checks for A-1, A-2 and A-3 with it.
2. The owner creates the `production` environment with the branch rule `master`, the three secrets and `DEPLOY_PATH`.
3. Locally, run `scripts/deploy.sh --dry-run ftp://<user>@<host>/<path>`. The owner reviews what the **first** publish will delete (R-1) and confirms that the paths land in the site root.
4. Merge the feature to `master`. That push is the first publish. Check its log, the site and the new version tag.

**Rollback:**
- For a content change: re-run the run of the earlier version (BR-10), or push a revert commit to `master`.
- For the pipeline itself: reverting the commit that added the workflow publishes nothing, because that push no longer has the workflow. Disable the workflow in the GitHub UI and use the manual fallback.

## Decisions
### D-1: Upload with lftp, one scoped `mirror --delete` per site folder
- **Context:** The host accepts only password logins. The owner wanted "something like scp", but scp cannot delete (US-2). Deletion must stay inside the site folders (BR-2).
- **Decision:** lftp, using `mput` for the three top-level files and one `mirror --reverse --delete` per site folder.
- **Rejected:**
  - rsync with sshpass: it needs rsync and a full shell on the server, which an FTP-only account lacks.
  - scp plus a hand-written delete step: more custom code, and it needs a shell.
  - scp only: it fails US-2.
- **Decided by:** owner, 2026-12-04. The protocol was SFTP until 2026-12-08; it is now plain FTP (D-9).

### D-2: GitHub Actions with a `production` environment restricted to `master`
- **Context:** The spec's owner decisions chose GitHub Actions and credentials usable only from `master` (NFR-5).
- **Decision:** All deploy secrets live in the `production` environment, whose deployment-branch rule is `master`.
- **Rejected:** repository-level secrets, because any branch's workflow can read them (that fails NFR-5).
- **Decided by:** owner, 2026-12-04 (spec).

### D-3: A dedicated FTP account with a password
- **Context:** The host does not accept SSH keys, so a password must be stored.
- **Decision:** A separate account limited to the site folder. Its password is stored only in the environment.
- **Rejected:**
  - the owner's main account password: a leak would expose the whole hosting account;
  - waiting for SSH keys from the host.
- **Decided by:** owner, 2026-12-04.

### D-4: The deploy logic lives in `scripts/deploy.sh`, shared by the workflow and the manual fallback
- **Context:** BR-9 requires that the fallback leave the same server state as the pipeline. The fallback creates no tag (US-5).
- **Decision:** One script holds the site-files list and all the transfer logic. The workflow and the README both call it.
- **Rejected:** putting it inline in the workflow, because the README would then have to repeat the commands and they could drift.
- **Decided by:** owner, 2026-12-04.

### D-5: Pin the server's host key (superseded by D-9, 2026-12-08)
- **Context:** Without pinning, an impostor server would receive the account password (NFR-3).
- **Decision:** The `DEPLOY_KNOWN_HOSTS` secret, used with `StrictHostKeyChecking=yes`.
- **Rejected:** trusting any key, or running `ssh-keyscan` during the run.
- **Decided by:** owner, 2026-12-04.
- **Superseded:** the deploy account can't use SFTP, so there is no host key to pin (D-9).

### D-6: A local test script
- **Context:** The project has no tests, and the deletion boundary is the rule that can do damage (BR-2, US-2).
- **Decision:** `scripts/test-deploy.sh`, run locally against a `file://` target. It is not run in CI.
- **Rejected:** also running it in CI, which would need a second workflow; having no test at all.
- **Decided by:** owner, 2026-12-04.

### D-7: The environment's branch rule alone blocks other branches
- **Context:** AC-3.3: a manual run on another branch must stop without touching the server and show as failed.
- **Decision:** No extra job. The `production` environment's branch rule blocks the job, and GitHub's wording is the message (AC-3.3 amended accordingly).
- **Rejected:** a separate `check-branch` job printing a custom message, one more job for wording only; an `if:` on the job, which shows as skipped, not failed.
- **Decided by:** owner, 2026-12-04.

### D-8: Publish one commit from `git archive`, with file times from git history
- **Context:** Three goals meet here:
  - the manual fallback must not publish untracked or modified files, or another branch (BR-3, BR-9);
  - the log must list only changed files (AC-4.4);
  - lftp decides what changed by size and time, and a fresh checkout gives every file a new time.
- **Decision:**
  - extract the commit with `git archive` and set each file's time to its last commit;
  - CI checks out the full history (`fetch-depth: 0`);
  - the three top-level files are always uploaded, because `mput` has no comparison. They are only three small files, so the AC-4.4 deviation is that these three always appear in the log.
- **Rejected:**
  - publishing the working tree, which fails BR-3 and BR-9 for the manual fallback;
  - comparing by size only (`--ignore-time`), which misses same-size edits such as changing one digit of a phone number;
  - uploading every file every run, which fails AC-4.4.
- **Decided by:** owner, 2026-12-04 (AC-4.4 exception added to the spec).

### D-9: Plain FTP, without encryption or a server identity check
- **Context:** T-1 (2026-12-08) found that the dedicated account can't use SFTP, and that the FTP server offers no encryption (FTPS): it answers `AUTH TLS` and `AUTH SSL` with `500 This security scheme is not implemented`.
- **Decision:** `deploy.sh` publishes to an `ftp://` target with the dedicated account (D-3). lftp's defaults are kept: it asks for encryption first and, when the server refuses, carries on unencrypted. If the host ever enables FTPS, lftp then uses it and checks the certificate, and a bad certificate fails the publish loudly.
- **Consequences:** the user name, the password and the files cross the network unencrypted, and the server's identity is not checked (R-8). D-5 and the `DEPLOY_KNOWN_HOSTS` secret are dropped.
- **Rejected:**
  - asking the hosting provider to enable SFTP for the deploy account, and waiting for it;
  - SFTP with the owner's main account, which would put full-account credentials in GitHub.
- **Decided by:** owner, 2026-12-08.

## Assumptions
These are checked first, in this order.
- **A-1** — The dedicated account can log in over **plain FTP** (port 21) to the hosting server (`<host>`, the `DEPLOY_HOST` value; never written in committed files).
  - Found 2026-12-08: the account gets FTP only (its SFTP login is refused), and the FTP server answers both `AUTH TLS` and `AUTH SSL` with `500 This security scheme is not implemented`, so FTPS is not available either. The owner chose plain FTP (D-9).
  - Check: `lftp -u <user> ftp://<host> -e 'ls; bye'`.
- **A-2** — The dedicated account can create, overwrite, delete and set file times in the site root and its folders.
  - Check: in the A-1 session, `put` a test file, `rm` it, and `mkdir`/`rmdir` a folder; then run a `--dry-run` deploy.
  - If false: the account's permissions in the hosting panel need fixing. The design does not change.
- **A-3** — The site root as the account sees it is known: `.` if the account opens in the site folder (`castelo-da-cortina/` on the server, corrected from `www/` on 2026-12-08), or the folder name otherwise. T-1 found `.`.
  - Check: `ls` in the A-1 session shows either `www/` or `index.html` directly.
  - If wrong, the site would be published into a subfolder and the old site would keep serving, so the check would still pass (R-6). That is why the dry run in rollout step 3 is mandatory.
- **A-4** — `lftp` installs on GitHub's `ubuntu-latest` runner with `apt-get` within NFR-1.
  - Check: during the first workflow run, or `apt-cache policy lftp` on Ubuntu.
  - If false: use a container image that already has lftp. That is a new dependency, so the owner decides.
- **A-5** — `lftp mirror --reverse` sets the remote file's modification time to the local one over FTP (with the server's `MFMT` or `SITE UTIME` command). It uploads when size **or** time differs in either direction, so an older file from a rollback is still uploaded. It deletes only under the mirrored target folder, and it does that after transferring.
  - Check: `test-deploy.sh` covers the `file://` behaviour (runs 1 and 2). For FTP, T-1 check 6 tests it, and run `--dry-run` twice against production after the first real publish: the second run must list nothing.
  - If times are not kept over FTP: every file is uploaded on every run. AC-4.4 then fails, but nothing breaks, and the owner decides whether to accept that.
- **A-6** — GitHub masks `DEPLOY_HOST`, `DEPLOY_USER` and `DEPLOY_PASSWORD` in lftp error output. The values are long enough that masking does not garble other output.
  - Check: one deliberate failed run (wrong `DEPLOY_PATH`, or before the password is set) and a grep of its log.
  - If false: redirect lftp's stderr through a filter that removes the values.
- **A-7** — With `concurrency` and `cancel-in-progress: false`, GitHub keeps only the newest pending run and cancels older pending ones (BR-4).
  - Check: GitHub documentation; in verify, start three manual runs back to back.
  - If false: runs are serial. The end state is the same, but BR-4 changes, so the owner decides.
- **A-8** — Production answers 200 without redirects for `/` and `/sitemap.xml`.
  - Check: `curl` against both. Done on 2026-12-04: both answered 200.

## Test strategy
| Spec ID | Level | Approach |
|---------|-------|----------|
| AC-1.1 | e2e | Merge the feature to `master`. A `deploy` run starts on that commit by itself, and its log shows `Publishing commit <sha>`. |
| AC-1.2 | e2e | After a publish, compare `curl …/css/style.css?v=<sha>` with `git show <sha>:css/style.css`, and do the same for one `pages/` file. |
| AC-1.3 | static + e2e | The workflow's only triggers are `push` with `branches: [master]` (which excludes tag pushes) and `workflow_dispatch`. Push a test branch and confirm that no run starts. After the first green run, confirm that its version tag started no run. |
| AC-1.4 | local test + e2e | `test-deploy.sh` checks `www/index.html` and `www/css/style.css`. The dry run in rollout step 3 shows the real paths. |
| AC-2.1, AC-2.2, AC-2.3 | local test | `test-deploy.sh` run 1: the stale file and folder are deleted, and the top-level extras keep the same checksums. |
| AC-3.1 | e2e | "Run workflow" on `master`. The published commit is the head of `master`, and the log shows no rollback warning. |
| AC-3.2 | static | GitHub only lets users with write access run `workflow_dispatch` (cite GitHub's docs in verify). |
| AC-3.3 | e2e | "Run workflow" on a test branch. The run fails with GitHub's environment-protection message, and no step of `deploy` runs. |
| AC-4.1 | e2e | A green run includes the check step, which shows 200 for both URLs. |
| AC-4.2 | local | Run the check step's exact snippet locally against a URL that answers 404 and one that does not resolve, and confirm that both fail with the message. |
| AC-4.3 | e2e | The AC-3.3 run, or the A-6 failure run, shows red and produces GitHub's notification. |
| AC-4.4 | local test + e2e | `test-deploy.sh` run 2 lists no files in the folders. The log of the first real publish shows the files that changed and were deleted. |
| AC-4.5 | e2e | Grep the logs of a green run and of the A-6 failure run for the host, user and password. Only `***` appears. |
| AC-5.1 | e2e | After a green run, `git ls-remote --tags origin 'deploy-*'` shows a new tag on the published SHA, with a UTC name. |
| AC-5.2 | e2e | The A-6 failure run creates no new tag. |
| AC-5.3 | static | The workflow only calls the create-ref API. It never uses `git push --force`, a delete call or an update call. |
| AC-5.4 | static | The tag step's failure branch prints the message and exits 1 (code review). Forcing a tag failure live would need breaking the token on purpose, which is not done. |
| BR-3 | local test | `test-deploy.sh` run 3: a commit not on `master` is refused with exit 64. |
| BR-10 | e2e | Re-run an earlier green run. It publishes its own SHA, logs the rollback warning and creates a new tag. Then "Run workflow" restores the latest `master`. |
| NFR-1 | e2e | The run time shown on GitHub is under 10 min, and `timeout-minutes: 10` enforces the limit. |
| NFR-2 | static | There are no `pull_request*` triggers. The secrets live only in the environment. |
| NFR-3 | static + e2e | The secrets reach steps only through `env:`; review the workflow for no `echo` of them and no inline `${{ secrets.* }}` in `run:`. Plain FTP has no server identity check and no encryption (D-9, an owner decision), so NFR-3 covers the GitHub side only. |
| NFR-4 | static | Run logs are kept for the repository's retention period (default 90 days). |
| NFR-5 | static | `gh api repos/{owner}/{repo}/environments/production` shows a deployment-branch policy that allows `master` only. `gh secret list --env production` lists the three secrets, and the repository-level `gh secret list` lists none of them. |

## Risks
- **R-1** — The first publish deletes everything stale in the site folders, which has piled up under manual scp. That may include files someone uploaded by hand. Mitigation: the dry run in rollout step 3.
- **R-2** — A bad commit's deletions are mirrored to production; there is no content guard (BR-5, an owner decision). Mitigation: re-run the previous run (BR-10) or revert.
- **R-3** — Someone presses "Re-run" on an old run, meaning to retry, and rolls the site back (BR-10, an owner decision). Mitigation: the rollback warning in the log, the README wording, and the next merge restoring `master`.
- **R-4** — The account password changes, and publishes fail until the secret is updated. Mitigation: the failure is loud (AC-4.3), and the README explains how to refresh the secrets.
- **R-5** — The pinned `actions/checkout` SHA ages. It is the only third-party action, and updating it is a one-line change.
- **R-6** — A wrong `DEPLOY_PATH` publishes into a subfolder while the old site keeps answering 200 (the BR-8 cache makes this worse). Mitigation: the mandatory dry run, and AC-1.2's cache-busted comparison in verify.
- **R-7** — The account password is stored in GitHub. Mitigation: it is a dedicated account limited to the site (D-3), it is usable only from `master` runs (NFR-5), and it can be revoked in the panel.
- **R-8** — Plain FTP sends the user name, the password and the files unencrypted on every publish, and does not check the server's identity (D-9). Anyone on the network path between GitHub and the host could read the password, or a forged server could receive it. Mitigation: the account is dedicated and limited to the site (D-3), so a leak exposes the site files only; change its password from time to time and at once if a leak is suspected, and revoke it in the panel if needed.

## Owner decisions
- 2026-12-04 — Raised: how the pipeline logs in. The first proposal was an SSH key. Decided: the host does not accept keys. Use a dedicated (S)FTP account limited to `www/`, with a password (D-3). The owner's main account was not chosen, because its password would expose the whole hosting account.
- 2026-12-04 — Raised: rsync was the proposed transfer tool. Decided: the owner prefers an scp-like tool. Since scp cannot delete, lftp over SFTP was chosen (D-1).
- 2026-12-04 — Raised: where the deploy command lives. Decided: `scripts/deploy.sh`, shared by the workflow and the fallback (D-4).
- 2026-12-04 — Raised: separate job for the "only master" message (D-7) and the AC-4.4 deviation for top-level files (D-8). Decided: rely on GitHub's block; accept the deviation.
- 2026-12-04 — Raised (tasks phase): the server address is guessable public DNS, yet hidden in logs. Decided: keep it secret, and keep it out of committed files too.
- 2026-12-04 — Raised: trusting the server's host key. Decided: pin it in a secret (D-5).
- 2026-12-04 — Raised: the project has no tests, but the deletion boundary is risky. Decided: a local `scripts/test-deploy.sh`, not run in CI (D-6).
- 2026-12-08 — Raised (T-1): the deploy account gets plain FTP only, and the server offers no FTPS. Decided: plain FTP with the dedicated account (D-9), accepting R-8. Rejected: asking the host to enable SFTP for the account; SFTP with the owner's main account.
- 2026-12-04 — Raised (goldfish critic): re-running an old run republishes an old commit. Decided: auto-tag every publish and treat re-run as rollback. Recorded in the spec (US-5, BR-10). For runs older than 30 days, roll back with a revert commit on `master`; the manual fallback does not tag.

## Changelog
- 2026-12-09 — Tag step uses `scripts/next-version.sh` (semver from commit messages, tested by `scripts/test-next-version.sh`) instead of a date-time name — owner decision — Execute (T-9).
- 2026-12-09 — Check step (5) removed from the workflow, AC-4.1/AC-4.2 suspended: Cloudflare answers 403 to GitHub's runners — owner decision — Execute (T-9).
- 2026-12-08 — The site folder on the server is `castelo-da-cortina/`, not `www/` (owner correction); the deploy account opens in it, so `DEPLOY_PATH` stays `.` — Execute (T-8).
- 2026-12-08 — `mirror --upload-older`: over FTP, lftp skipped an older same-size file, which a rollback needs to upload (A-5) — Execute (T-1).
- 2026-12-08 — Switched from SFTP to plain FTP: D-9 added, D-5 superseded, `DEPLOY_KNOWN_HOSTS` dropped, A-1 and A-5 updated, R-8 added — owner decision after T-1 found the account is FTP-only — Execute (T-1).
- 2026-12-08 — `apt-get update` before installing lftp, so a stale runner package index can't fail the install — Execute (T-6).
- 2026-12-04 — Recorded `xfer:make-backup no` (found in T-4: overwrites left backup copies) and that `deploy.sh` always fetches `origin master`, so its test needs network access — Execute (T-4).
- 2026-12-04 — Recorded implementation details found in T-3: the folder-deletion log line, `--overwrite`, opening the target URL with relative paths, and `mkdir -p` before each mirror — Execute (T-3).
- 2026-12-04 — `deploy.sh` prefixes mirror output paths with the folder and prints the three top-level uploads, so the log meets AC-4.4 — tasks-phase goldfish critic — Tasks.
- 2026-12-04 — Replaced the server name with `<host>`; the owner decided the address stays secret, including in committed files — tasks-phase goldfish critic — Tasks.
- 2026-12-04 — Dropped the `check-branch` job (D-7 reversed); D-8 confirmed with the AC-4.4 exception — owner decisions at the design gate — Design.
- 2026-12-04 — Reworked from rsync, an SSH key and an inline check to lftp over SFTP, a dedicated account password, `git archive` with history times (D-8), deploy tags and the rollback warning. This addresses goldfish findings: the working-tree publish, the re-run of old runs, the port masking, the step-scoped `export`, the `${{ }}` inline in `run:`, curl's exit status, the README/list contradiction, the NFR-3 test, the job name clash with "guard", the exit-code clash, and the rollback wording. It also reflects owner answers (password-only host, scp-like tool, tags). Found in: Design.

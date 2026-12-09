---
feature: deploy-pipeline
artifact: spec
status: approved
approved: 2026-12-04
amended: 2026-12-08 (AC-4.5 port 21, NFR-3 FTP exception; approved by the owner)
---

# Deploy pipeline: Specification

## Problem
The Castelo da Cortina site (https://www.castelodacortina.com.br, behind Cloudflare) is published by hand: a maintainer updates their local `master`, copies the site files to the hosting server's `castelo-da-cortina/` folder over SSH, and checks the site in a browser (see "Publicação (deploy)" in `README.md`). Every change merged to `master` therefore waits until someone remembers to publish it, the copy depends on one person's machine and credentials, and files removed from the repository are never removed from the server, so old photos and pages stay publicly reachable. The owner wants `master` to reach the server automatically, the same way it is done by hand today, with a record of each published version and a way back to an earlier one.

## Goals
- G-1: Every update to `master` is published to the production server without anyone running commands.
- G-2: After a successful publish, the files inside the site folders on the server match the published `master` commit exactly, removals included; the top-level site files (`index.html`, `robots.txt`, `sitemap.xml`) are created or overwritten but never deleted (BR-2).
- G-3: A maintainer learns when a publish failed or left the site unreachable, at the latest when the publish ends (within the NFR-1 time).
- G-4: Each version the pipeline publishes is recorded, and an earlier version can be published again (rollback).

## Non-goals
- Purging the Cloudflare cache. It stays a manual step; the pipeline holds no Cloudflare credentials (owner decision 2026-12-04).
- Publishing any branch other than `master` to production.
- An all-or-nothing switch to the new version (accepted: a failed publish can leave a mix of old and new files until the next successful one).
- Content checks on `master` before publishing (no tests, no "looks broken" guard: `master` is the truth; owner decision 2026-12-04).
- Changing the GitHub Pages test deployment (it serves `master` at its own URL and keeps doing so, unchanged).
- Notifications other than GitHub's own.

## Definitions
- **Site files**: exactly these paths at the repository root: `index.html`, `robots.txt`, `sitemap.xml`, and the folders `css/`, `fonts/`, `img/`, `javascript/`, `jsons/`, `pages/` with everything inside them. Nothing else in the repository is published (not `.git`, `.github`, `.specs`, `scripts/`, `README.md`, `CLAUDE.md`, or any other file or folder).
- **Site folders**: the six folders in the list above.
- **Server root**: the `castelo-da-cortina/` folder on the hosting server, which is the root of the site.
- **Publish**: one run of the pipeline that copies one `master` commit to the server. A run that stops before touching the server (AC-3.3) or is dropped while waiting (BR-4) is not a publish.
- **Maintainer**: anyone with write access to the GitHub repository.
- **Server step succeeded**: the publish finished copying, deleting and the AC-4.1 check without error. ACs that say "the publish succeeds" mean this. The **run** is shown as successful only when the server step succeeded and its tag was created (US-5).

## User stories

### US-1: Automatic publish on master
As a maintainer, I want every update to `master` to be published to the server automatically so that what is merged goes live without manual steps.

**Acceptance criteria**
- **AC-1.1** — Given a commit is pushed or merged to `master`, When the push completes, Then a publish of that commit is requested without any human action, and it runs at once or waits as described in BR-4.
- **AC-1.2** — Given a publish of commit C succeeds, When anyone requests any site file from the production URL with a cache-busting query string (e.g. `/css/style.css?v=<commit>`), so that the Cloudflare cache is bypassed, Then they receive that file's content as it is in commit C.
- **AC-1.3** — Given a push to any branch other than `master`, a pull request (from the repository or from a fork), or the creation or push of any tag (including version tags), When it happens, Then no publish starts.
- **AC-1.4** — Given a publish succeeds, When a maintainer looks at the server root, Then the site files sit directly in `castelo-da-cortina/` (e.g. `castelo-da-cortina/index.html`, `castelo-da-cortina/css/style.css`), never in a subfolder of it.

### US-2: Removed files disappear from the site
As the owner, I want files removed from the site folders in `master` to be removed from the server so that old photos and pages are no longer reachable.

**Acceptance criteria**
- **AC-2.1** — Given a file inside a site folder exists on the server but not in the published commit (e.g. `img/img_toldos/x.webp` was deleted from the repo), When the publish succeeds, Then that file no longer exists on the server.
- **AC-2.2** — Given a folder nested inside a site folder exists on the server but not in the published commit (e.g. `img/img_cortinas/old-category/`), When the publish succeeds, Then that folder and its contents no longer exist on the server.
- **AC-2.3** — Given the top level of the server root (directly inside `castelo-da-cortina/`) contains a file or folder that is not a site file or site folder (e.g. `.htaccess`, a search-engine verification file, a hosting-panel folder), When any publish runs, Then that item is left unchanged.

### US-3: Manual re-publish
As a maintainer, I want to start a publish of the current `master` by hand so that I can restore the site after a server problem or a failed publish without making a new commit.

**Acceptance criteria**
- **AC-3.1** — Given a maintainer starts a publish manually from GitHub, When it runs, Then it publishes the latest commit of `master` at the moment it was started, with the same behaviour as an automatic publish (including BR-4).
- **AC-3.2** — Given someone without write access to the repository, When they try to start a publish manually, Then they cannot.
- **AC-3.3** — Given a maintainer starts the manual run on a branch other than `master`, When the run starts, Then it stops without touching the server, shows as failed, and GitHub reports that the branch is not allowed to publish to production (GitHub's own wording, e.g. "Branch … is not allowed to deploy to production due to environment protection rules").

### US-4: Knowing the result
As a maintainer, I want to see what a publish did and be warned when it fails so that a broken site doesn't go unnoticed.

**Acceptance criteria**
- **AC-4.1** — *Suspended 2026-12-09 (owner decision): Cloudflare answers 403 to GitHub's runners, so the check step was removed and the publish succeeds without it.* Given a publish has finished copying and then deleting files, When it then requests `https://www.castelodacortina.com.br/` and `https://www.castelodacortina.com.br/sitemap.xml`, Then the publish is marked successful only if both answer with HTTP status 200.
- **AC-4.2** — *Suspended 2026-12-09 with AC-4.1.* Given either of those two addresses answers with anything other than 200 (e.g. 403) or doesn't answer, When the check runs, Then the publish is marked failed.
- **AC-4.3** — Given a publish fails at any step (connection, copy, deletion, check), When it ends, Then the run shows as failed on GitHub, and GitHub sends its standard failure notification to the user who triggered it (for a merged pull request, the person who merged it), according to that user's GitHub notification settings. For a re-run (BR-6, BR-10), GitHub's own rule for re-runs decides who is notified.
- **AC-4.4** — Given a publish runs, When a maintainer opens its log, Then the log shows the published commit, the list of files created or changed on the server (unchanged files are not listed), and the list of files and folders deleted on the server (a folder deleted as a whole is one line naming the folder, not each file inside it), each path written relative to the server root (e.g. `css/style.css`). Exception: the three top-level site files (`index.html`, `robots.txt`, `sitemap.xml`) are uploaded and listed on every publish, changed or not.
- **AC-4.5** — Given a publish runs, When anyone reads its log, Then the server address, the server account's user name and its password do not appear in it. The port is not secret: it is the standard FTP port 21.

### US-5: A version for every published commit
As a maintainer, I want every newly published commit to get a semver version tag (`vMAJOR.MINOR.PATCH`) so that I can see which version the pipeline last published and when each version first went out. Tags record pipeline publishes only: a publish done with the manual fallback (BR-9) creates no tag, so after one the newest tag may not be what is live; the README says so.

**Acceptance criteria**
- **AC-5.1** — Given a publish of commit C succeeds, When it ends, Then (changed 2026-12-09, owner decision; previously a `deploy-YYYYMMDD-HHMMSS` tag on every publish):
  - if no `vX.Y.Z` tag exists yet, C is tagged `v1.0.0`;
  - if C already has a `vX.Y.Z` tag, no tag is created and the log names that version;
  - if C is part of the latest version's history (a rollback to older code), no tag is created and the log says so;
  - otherwise C is tagged with the latest version bumped by the commit messages after it: the major for a subject `type!:` / `type(scope)!:` or a body line `BREAKING CHANGE:`, else the minor for a subject `feat:` / `feat(scope):`, else the patch.
- **AC-5.2** — Given a publish fails at any step, When it ends, Then no tag is created for it.
- **AC-5.3** — Given tags already exist, When any publish runs, Then no existing tag is moved or deleted.
- **AC-5.4** — Given a publish succeeded on the server but creating its tag fails, When the run ends, Then the run is marked failed and its log says that the site was published but the tag was not created.

## Business rules
- **BR-1** — Only site files (see Definitions) are published. A new top-level file or folder in the repository is not published until it is added to the site-files list (and the README).
  - Edge: a new file inside an existing site folder (e.g. a new photo in `img/`) → published automatically.
- **BR-2** — Deletion happens only inside the site folders. At the top of the server root, the pipeline creates or overwrites `index.html`, `robots.txt`, `sitemap.xml` and the six site folders, and never deletes anything.
  - Edge: `robots.txt` or `sitemap.xml` removed from the repository → it stays on the server; a maintainer deletes it by hand.
  - Edge: a whole site folder removed from the repository and from the list → it stays on the server; deleted by hand.
- **BR-3** — Only commits of `master` are ever published, whether the publish was automatic or manual.
- **BR-4** — At most one publish touches the server at a time. If a publish is running and more publishes are requested, only the most recently requested one waits and then runs; older waiting ones are dropped. A running publish is never interrupted.
  - Edge: three merges in quick succession → the first runs, the second is dropped, the third runs after the first ends. The third publish contains the second commit's changes, since it is a later commit of `master`.
  - Edge: a dropped request shows as cancelled on GitHub, not as failed, and is not a failure under AC-4.3.
- **BR-5** — No content guard: whatever site files `master` contains are mirrored, even if that means deleting many files.
- **BR-6** — A failed publish is not retried automatically. The site is restored by starting a manual publish of the latest `master` (US-3), by re-running the failed run when it was for the latest `master` commit (re-running an older run is a rollback, BR-10), or by the next `master` update.
  - Edge: a publish failed midway → the server may hold a mix of old and new files until the next successful publish (accepted).
- **BR-7** — Credentials for the server are never stored in the repository (which is public) and never printed in logs.
- **BR-8** — The Cloudflare cache is not purged by the pipeline. After a publish, a maintainer purges it by hand when the change must show at once.
  - Edge: without a purge, visitors may see old CSS, scripts or photos until the cache expires; the AC-4.1 check may also be answered from the cache, so it proves the site is reachable, not that the new version is live.
- **BR-9** — `README.md` describes the automatic publish (when it runs, how to retry it, how to roll back (re-running an earlier run, or a revert on `master` when the run is too old to re-run) and what the version tags mean (and don't mean after a manual publish), what credentials it needs and where they are kept, the BR-2 deletion boundary and the manual cache purge) and keeps the manual deploy steps as a fallback, updated so that they leave the server in the same state as the pipeline (BR-1, BR-2). `CLAUDE.md` is updated too: its "No deployment config is committed" note is replaced by where the pipeline lives and the rule that the site-files list must be kept in step with the README.
- **BR-10** — Rollback: re-running an earlier run on GitHub (its "Re-run" button) publishes the commit that the original run resolved, even if `master` has moved on since. This holds for runs started by a push, by "Run workflow" and for runs that were cancelled while waiting (BR-4). This is the intended way to go back to an earlier version.
  - Edge: the commit being published is not the current head of `master` → the log shows a warning naming both commits (published and current head), and the publish otherwise behaves normally, including its own new tag (US-5).
  - Edge: after a rollback, the next `master` update publishes the latest `master` again, undoing the rollback.
  - Edge: the earlier run can no longer be re-run (GitHub allows re-runs only up to 30 days after the original run, and not after its logs are deleted) → roll back by pushing a revert commit to `master`, which is published and tagged normally. The README describes this path.

## Non-functional requirements
- **NFR-1** — Speed: a publish triggered by a push to `master` finishes (including the check of AC-4.1) within 10 minutes of the push, not counting time spent waiting behind another publish (BR-4), and excluding GitHub or hosting-server outages.
- **NFR-2** — Security: nothing triggered by a pull request or a fork can reach the server credentials or start a publish (AC-1.3).
- **NFR-3** — Security: the server credentials are readable only by the publish process; they are not visible to maintainers in logs or in the repository (BR-7, AC-4.5). Exception, an owner decision of 2026-12-08: the server offers plain FTP only, so the user name and password cross the network unencrypted on each publish.
- **NFR-4** — Observability: each publish's log keeps the AC-4.4 listing (commit, files sent, files and folders deleted) for as long as GitHub keeps the run.
- **NFR-5** — Security: the server credentials can be used only by publishes of `master`. A run from any other branch cannot obtain them, even if that branch changes the pipeline itself.
- Privacy and data retention: not applicable — the site and its files are public and no personal data is handled (confirmed by owner on 2026-12-04).

## Open questions
None.

## Owner decisions
- 2026-12-08 — Raised (T-1): the deploy account gets plain FTP only and the server offers no FTPS. Decided: publish over plain FTP with the dedicated account, accepting that the user name and password cross the network unencrypted (NFR-3 exception; AC-4.5 port is now 21).
- 2026-12-04 — Raised: purging the Cloudflare cache automatically so changes show at once. Decided: no; the pipeline copies files only, like the manual process, and holds no Cloudflare credentials. Why: owner wants the pipeline to do what is done by hand, without Cloudflare access.
- 2026-12-04 — Raised: mirroring deletes files; a broken commit would remove many live files. Proposed a guard (abort if `index.html` missing or more than 25% of live files would be deleted). Decided: no guard, `master` is the truth.
- 2026-12-04 — Raised: an exclusion list would publish new top-level files/folders automatically. Decided: fixed site-files list as in the README. Why: owner prefers an explicit list.
- 2026-12-04 — Raised: mirroring goes beyond today's manual process (scp never deletes). Decided: mirror, limited to the site folders, so host files at the top of `www/` are never at risk.
- 2026-12-04 — Raised (goldfish critic): the spec assumed the publish runs on GitHub without an owner choice. Decided: GitHub Actions. Why: the code is already on GitHub; free for a public repo, with secret storage, manual runs and failure e-mails built in.
- 2026-12-04 — Raised (goldfish critic): a maintainer could edit the pipeline on a branch and use the server credentials from it. Decided: credentials usable only by `master` publishes (NFR-5), rather than fully trusting everyone with write access.
- 2026-12-04 — Raised (goldfish comprehension): whether the README's manual fallback must also delete removed files. Decided: yes, the fallback leaves the server in the same state as the pipeline (BR-9).
- 2026-12-04 — Raised (goldfish critic, design phase): GitHub's "Re-run" of an old run republishes an outdated commit. Proposed refusing it. Decided: no — every successful publish is tagged (US-5) and re-running an old run is the deliberate rollback path (BR-10), with a log warning. Why: owner wants each published version recorded and re-publishable.
- 2026-12-04 — Raised (design phase): the host does not accept SSH keys; masking a short port value would garble the log. Decided: the publish logs in with a password of a dedicated (S)FTP account limited to `www/`; the port (22) is not secret (AC-4.5).
- 2026-12-04 — Raised (goldfish critic): GitHub can't re-run runs older than 30 days. Proposed the manual script with `--ref <tag>`. Decided: roll back old versions with a revert commit on `master` (BR-10 edge).
- 2026-12-04 — Raised (goldfish critic): manual fallback publishes leave no tag, so the newest tag may not be live. Decided: tags record pipeline publishes only; the manual fallback doesn't tag; README states it (US-5).
- 2026-12-04 — Raised (design): the three top-level files can't be compared cheaply. Decided: they are uploaded and listed on every publish (AC-4.4 exception).
- 2026-12-04 — Raised (design): a separate job to print the spec's own "only master" message. Decided: rely on GitHub's environment block and its wording (AC-3.3 reworded).
- 2026-12-09 — Raised (owner, T-9): tags should follow semver (`v1.0.0`). Decided: bump from commit messages (conventional commits); start at v1.0.0; a commit that already has a version gets no new tag; a rollback to code older than the latest version gets no tag (US-5, AC-5.1).
- 2026-12-09 — Raised (execute, T-9): Cloudflare answers 403 to GitHub's runners, so the AC-4.1 check fails although the upload succeeded. Options: a Cloudflare rule letting a secret header through, accepting 403, or dropping the check. Decided: drop the check for now (AC-4.1, AC-4.2 suspended).
- 2026-12-04 — Raised (execute, T-3): lftp logs a whole deleted folder as one line, not each file inside. Decided: the folder line is enough (AC-4.4).

## Changelog
- 2026-12-09 — US-5/AC-5.1: semver version tags computed from commit messages instead of `deploy-YYYYMMDD-HHMMSS`; first v1.0.0; one version per commit; no tag for rollbacks to older code — owner decision — Execute (T-9).
- 2026-12-09 — AC-4.1 and AC-4.2 suspended: the first real publish (run 48168501979) uploaded every file but the check got 403 from Cloudflare, which blocks GitHub's runners — owner decision — Execute (T-9).
- 2026-12-08 — The server root is the `castelo-da-cortina/` folder, not `www/` (owner correction); glossary, AC-1.4 and AC-2.3 updated — Execute (T-8).
- 2026-12-08 — AC-4.5 port 21 (FTP); NFR-3 exception for unencrypted FTP — owner decision on a T-1 finding — Execute (T-1).
- 2026-12-04 — AC-4.4: deleted folders are listed as one line — owner decision on an implementer finding — Execute (T-3).
- 2026-12-04 — AC-4.4 exception for the three top-level files; AC-3.3 uses GitHub's environment-block wording — owner decisions at the design gate — Design.
- 2026-12-04 — BR-10 edge for runs too old to re-run; US-5 states what tags mean; BR-9 README items updated — owner decisions on goldfish critic findings — Design.
- 2026-12-04 — Added G-4, the "Server step succeeded" definition; AC-1.3 now covers tags; AC-4.4 paths are relative; AC-4.3 covers re-runs; BR-10 covers manual and cancelled runs; BR-6 cross-references BR-10 — goldfish critic on the amendment — Design.
- 2026-12-04 — Added US-5 (AC-5.1–5.4, deploy tags) and BR-10 (rollback by re-run); BR-6 and BR-9 updated to match; AC-4.5 now names the account user and password and makes the port non-secret — owner decisions on design-phase findings (re-run of old runs, password-only host) — Design.
- 2026-12-04 — Added NFR-5 (credentials usable only by `master`), confirmed the privacy line — owner decisions on goldfish findings — Specify.
- 2026-12-04 — Clarified G-2, G-3, Publish definition, AC-1.1, AC-1.2, AC-2.3, AC-3.1, AC-3.3, AC-4.1, AC-4.3, AC-4.4, BR-4, BR-9 (adds CLAUDE.md), NFR-1; removed a false claim about GitHub Pages — goldfish findings — Specify.

# FORK

This is a personal fork of [`nexu-io/open-design`](https://github.com/nexu-io/open-design) maintained by Jonas Höglund. It carries a small, surgical patch on top of upstream main; everything else is intended to track upstream exactly. The goal is a durable workflow for running Open Design against multiple projects, without rebase pain.

If you're reading this as a contributor to upstream Open Design: this file is fork-local and not intended for upstream merge.

## Status

- **Patch:** project-path support — let an Open Design "project" use an existing directory on disk (e.g. an existing git repo) instead of always creating `.od/projects/<id>/`.
- **State at time of writing:** planned, not yet implemented. See `docs/fork/patch-rationale.md` for the why, the alternatives considered, and the intended patch shape.
- **Upstream PR:** none yet (will be opened as draft as soon as the patch compiles).
- **Fork branch:** `feat/project-path` — all patch commits live here. `main` tracks `upstream/main` and stays clean.

## Fork layout

Two git remotes, distinct roles:

| Remote | URL | Role |
|---|---|---|
| `origin` | `https://github.com/jhoglund/open-design.git` | Personal fork. `main` mirrors `upstream/main` plus this fork's meta files (`FORK.md`, `docs/fork/`, `bin/od-sync.sh`). `feat/project-path` branches from `main` and carries the patch. |
| `upstream` | `https://github.com/nexu-io/open-design.git` | Read-only source of truth. Never pushed to. |

> **Note on the fork URL.** This assumes the GitHub username `jhoglund` and HTTPS (matching `gh auth`'s default). If your fork lives elsewhere, or you prefer SSH, update both remotes with `git remote set-url` and search-replace the URL in this file and in `bin/od-sync.sh`.

### One-time setup (after creating the fork on GitHub)

```bash
cd ~/dev/open-design
gh repo fork nexu-io/open-design --remote=false --clone=false
git remote rename origin upstream
git remote add origin https://github.com/jhoglund/open-design.git
git fetch --all
git checkout -b feat/project-path main
git push -u origin main
git push -u origin feat/project-path
```

After this, `git remote -v` should show both remotes as described in the table above.

## Daily workflow

The working branch is `feat/project-path`. Open Design is started from this branch in the normal way (see `QUICKSTART.md`).

Before a work session — or any time upstream has moved — run:

```bash
./bin/od-sync.sh
```

This is the **S1 procedure** described in `docs/fork/patch-rationale.md`:

1. `git fetch upstream`
2. `git checkout feat/project-path`
3. `git rebase upstream/main` — surfaces conflicts immediately
4. `git push --force-with-lease origin feat/project-path`

The script halts cleanly on conflicts; resolve by hand, then re-run.

The cadence is **manual on purpose**. We start with S1 to learn how often upstream actually touches the files the patch modifies. If conflicts turn out to be rare, escalate to S2 (sync as a pre-start hook on `pnpm tools-dev`). If drift becomes chronic, escalate to S3 (scheduled launchd job). Escalation criteria and tradeoffs are in `docs/fork/patch-rationale.md`.

## Conflict handling

If `git rebase upstream/main` stops on a conflict:

1. The sync script exits non-zero with a clear message — do not re-run it blindly.
2. Resolve the conflict in the working tree, then `git add` the resolved files.
3. `git rebase --continue`. If you want to bail out entirely, `git rebase --abort` returns you to the pre-rebase state.
4. Once the rebase completes, push with `git push --force-with-lease origin feat/project-path`.

Force-push is **required** after a rebase (the branch history has been rewritten). `--force-with-lease` protects against clobbering work pushed from another machine.

## When upstream merges the patch

If/when the project-path patch lands in `upstream/main`:

1. Verify the upstream implementation covers your use cases.
2. `git checkout main && ./bin/od-sync.sh` to pull it in.
3. Delete `feat/project-path` locally and on `origin`.
4. Optionally delete the fork — switch the local `origin` back to `upstream` and you're on a plain upstream checkout again.

This file and `docs/fork/` can stay in the fork for posterity, or be deleted along with the branch.

## File map (fork additions)

| Path | Purpose |
|---|---|
| `FORK.md` (this file) | Operational guide: status, remotes, daily workflow, conflict handling, exit. |
| `docs/fork/patch-rationale.md` | Reasoning: problem statement, alternatives considered, patch shape, scope discipline, sync-cadence escalation. |
| `bin/od-sync.sh` | Manual sync script implementing the S1 procedure. |

Everything else in the repo belongs to upstream. The fork additions are deliberately self-contained so a rebase rarely touches them.

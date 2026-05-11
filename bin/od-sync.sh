#!/usr/bin/env bash
# od-sync.sh — S1 manual sync for the open-design fork.
#
# Rebases the patch branch (default: feat/project-path) onto upstream/main and
# pushes to origin with --force-with-lease. Halts cleanly on conflicts.
#
# Expected remotes (see FORK.md):
#   origin   -> personal fork  (default assumed: https://github.com/jhoglund/open-design.git)
#   upstream -> nexu-io/open-design (https://github.com/nexu-io/open-design.git)
#
# Usage:
#   ./bin/od-sync.sh                       # sync the default branch
#   ./bin/od-sync.sh feat/some-other-branch
#
# Override with environment variables:
#   OD_FORK_BRANCH     (default: feat/project-path)
#   OD_UPSTREAM_REMOTE (default: upstream)
#   OD_UPSTREAM_BRANCH (default: main)
#   OD_ORIGIN_REMOTE   (default: origin)

set -euo pipefail

BRANCH="${1:-${OD_FORK_BRANCH:-feat/project-path}}"
UPSTREAM_REMOTE="${OD_UPSTREAM_REMOTE:-upstream}"
UPSTREAM_BRANCH="${OD_UPSTREAM_BRANCH:-main}"
ORIGIN_REMOTE="${OD_ORIGIN_REMOTE:-origin}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

log() { printf '[od-sync] %s\n' "$*"; }
die() { printf '[od-sync] ERROR: %s\n' "$*" >&2; exit 1; }

# --- preflight -------------------------------------------------------------

git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
  || die "not inside a git work tree (cwd: $PWD)"

git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1 \
  || die "remote '$UPSTREAM_REMOTE' is not configured. See FORK.md → 'One-time setup'."

git remote get-url "$ORIGIN_REMOTE" >/dev/null 2>&1 \
  || die "remote '$ORIGIN_REMOTE' is not configured. See FORK.md → 'One-time setup'."

if ! git show-ref --verify --quiet "refs/heads/$BRANCH"; then
  die "local branch '$BRANCH' does not exist. Create it with: git checkout -b $BRANCH $UPSTREAM_REMOTE/$UPSTREAM_BRANCH"
fi

if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  die "working tree has uncommitted tracked changes. Commit or stash before syncing."
fi

if [[ -d .git/rebase-merge || -d .git/rebase-apply ]]; then
  die "a rebase is already in progress. Resolve it (git rebase --continue / --abort) before re-running."
fi

# --- sync ------------------------------------------------------------------

log "fetching $UPSTREAM_REMOTE..."
git fetch "$UPSTREAM_REMOTE"

log "checking out $BRANCH..."
git checkout "$BRANCH"

UPSTREAM_REF="$UPSTREAM_REMOTE/$UPSTREAM_BRANCH"
BEFORE_SHA="$(git rev-parse "$BRANCH")"
UPSTREAM_SHA="$(git rev-parse "$UPSTREAM_REF")"

if [[ "$BEFORE_SHA" == "$UPSTREAM_SHA" ]]; then
  log "$BRANCH is already at $UPSTREAM_REF — nothing to do."
  exit 0
fi

# Fast-forward shortcut: if the branch hasn't diverged, just fast-forward.
MERGE_BASE="$(git merge-base "$BRANCH" "$UPSTREAM_REF")"
if [[ "$MERGE_BASE" == "$BEFORE_SHA" ]]; then
  log "$BRANCH is strictly behind $UPSTREAM_REF — fast-forwarding."
  git merge --ff-only "$UPSTREAM_REF"
else
  log "rebasing $BRANCH onto $UPSTREAM_REF..."
  if ! git rebase "$UPSTREAM_REF"; then
    cat >&2 <<EOF
[od-sync] rebase stopped on conflict.
[od-sync] Resolve conflicts, then:
[od-sync]   git add <files>
[od-sync]   git rebase --continue
[od-sync] Or abort with:
[od-sync]   git rebase --abort
[od-sync] After the rebase completes, push manually:
[od-sync]   git push --force-with-lease $ORIGIN_REMOTE $BRANCH
EOF
    exit 1
  fi
fi

AFTER_SHA="$(git rev-parse "$BRANCH")"

# Decide whether to push: compare local to the origin's view of this branch,
# not to the pre-rebase local SHA. A no-op rebase can still leave the local
# branch ahead of origin (e.g. local commits made between syncs).
ORIGIN_REF="$ORIGIN_REMOTE/$BRANCH"
if git show-ref --verify --quiet "refs/remotes/$ORIGIN_REF"; then
  ORIGIN_SHA="$(git rev-parse "$ORIGIN_REF")"
else
  ORIGIN_SHA=""
fi

if [[ -n "$ORIGIN_SHA" && "$AFTER_SHA" == "$ORIGIN_SHA" ]]; then
  log "$BRANCH already matches $ORIGIN_REF — nothing to push."
  exit 0
fi

log "pushing $BRANCH to $ORIGIN_REMOTE with --force-with-lease..."
git push --force-with-lease "$ORIGIN_REMOTE" "$BRANCH"

if [[ "$BEFORE_SHA" == "$AFTER_SHA" ]]; then
  log "done. $BRANCH unchanged locally; only origin was updated (now at $AFTER_SHA)."
else
  log "done. $BRANCH: $BEFORE_SHA -> $AFTER_SHA (now tracks $UPSTREAM_REF)."
fi

# Patch rationale: project-path support

This document explains **why** this fork exists, **what** the patch changes, and the **discipline** that keeps the patch small enough to rebase comfortably on upstream main. Operational concerns (remotes, daily workflow, conflict handling) live in `../../FORK.md`.

## Problem

Open Design treats every "project" as a directory it owns under `.od/projects/<id>/`. The daemon creates that directory on first spawn and uses it as both the agent's CWD and the value of `OD_PROJECT_DIR`. This is fine for one-off experiments, but it makes it awkward to use Open Design alongside an existing codebase:

- The agent spawned by Open Design (e.g. Claude Code) cannot see the codebase's `CLAUDE.md`, PRDs, source tree, design assets, or conventions without manual copying or symlinking on every project.
- Anything the agent generates lives outside the project repo unless explicitly moved across.
- Open Design and a standalone Claude Code session on the same project see two different file trees, defeating the "the repo is the shared brain" pattern.

The relevant upstream code paths (verified at the time of forking):

| Concern | Upstream location |
|---|---|
| Project record schema (no `path` / `dir` column) | `apps/daemon/src/db.ts:41-50` |
| Project creation endpoint (no `path` in payload) | `POST /api/projects` in `apps/daemon/src/server.ts` |
| Agent spawn site (CWD = `ensureProject(...)`, always under `.od/projects/`) | `apps/daemon/src/server.ts:3646-3651` |
| "New Project" panel (no folder picker) | `apps/web/src/components/NewProjectPanel.tsx` |

## Alternatives considered

Before deciding to patch, three workarounds were evaluated.

**A1. Symlink files from the repo into the Open Design project dir.**
For each existing project, manually link `PRD.md`, `CLAUDE.md`, `src/`, `design/`, etc. into `.od/projects/<id>/`. The agent sees them as if they were in CWD; edits flow back to the real repo through the symlinks.

- Pros: zero changes to Open Design; reversible per project.
- Cons: every new project = a fresh symlink ritual; the agent's CWD is still a contrived directory, not the repo root; `CLAUDE.md` discovery only sees what's been symlinked, not the natural repo hierarchy.

**A2. Replace `.od/projects/<id>/` with a symlink to the repo root.**
After Open Design creates the project dir, swap it for a symlink that points at the existing repo. The agent's CWD effectively becomes the repo root; behavior matches standalone Claude Code.

- Pros: no per-file symlinks; full repo visibility.
- Cons: any files Open Design writes into the project dir (saved renders, generated assets) land inside the real repo and must be managed by `.gitignore`; if upstream's behavior in this area changes (e.g. writing more bookkeeping into the project dir), the fork carries hidden risk.

**A3. Patch Open Design to accept an existing path on project creation.**
Add a `path` column to the project schema, accept it on `POST /api/projects`, use it as CWD when present, fall back to current behavior when absent. A minimal "Existing directory (optional)" text field in the New Project panel makes it reachable from the UI.

- Pros: durable across projects; one-time cost; behavior is opt-in (default unchanged); plausible upstream PR.
- Cons: requires maintaining a fork until/unless upstream accepts the change.

## Decision

A3, with a strict scope discipline (see below). Rationale:

- Open Design is meant to be used over time, across many projects. Per-project symlink rituals amortise poorly.
- A3's behavior change is **purely additive**: the default code path is unchanged when no `path` is supplied. This minimises the chance of upstream conflicts on the parts of the codebase we touch, and makes the upstream PR easy to reason about.
- The patch surface is small enough to keep rebasable on upstream main with reasonable cadence (see "Sync cadence" below).

A1 stays as a per-project fallback for cases where the patch can't be used (e.g. on a different machine without this fork installed). A2 is rejected as load-bearing primary because the implicit coupling between Open Design's bookkeeping and the user's repo is the kind of thing that breaks silently.

## Patch shape

Four steps, ordered by surface area:

1. **DB migration.** Add nullable `path TEXT` to the `projects` table. New migration file, no edits to existing migration files. Should rarely conflict.
2. **API.** `POST /api/projects` accepts optional `path`. Validate it: absolute path, exists, is a directory, not inside the Open Design install dir. Store on the project record.
3. **Spawn site.** When the project record has a non-null `path`, use it as the agent's CWD and as `OD_PROJECT_DIR` instead of calling `ensureProject(...)`. Otherwise keep current behavior unchanged.
4. **UI.** Add one text input to the New Project panel labeled "Existing directory (optional)". Pass it through to the API on submit. **No native folder picker** — keep the diff tiny.

Estimated patch size: roughly 50-100 lines across these four touch points, plus the migration file.

## Scope discipline

The single biggest risk to this fork is scope creep. The following are **out of scope** for the patch and should not be added to the fork without explicit reconsideration:

- A native directory picker in the UI (Electron file dialogs, drag-and-drop folder targets, recent-paths memory). A plain path input is enough to validate the design; a real picker is a separate, larger feature that belongs upstream.
- Migration of existing `.od/projects/<id>/` projects to use a `path`. Existing projects keep their current behavior.
- Multi-root projects, workspace-style references, monorepo-aware path resolution.
- Path-translation logic for sandboxes, containers, or remote development setups.
- Any refactor of `ensureProject(...)` or the surrounding spawn machinery beyond the minimal branch needed to choose between the two CWDs.

Every additional line is a line that has to be rebased. The patch wins by staying boring.

## Sync cadence and escalation

Default cadence is **S1: manual sync** (`./bin/od-sync.sh`), run before work sessions or on demand. Reasoning:

- Manual sync surfaces conflicts at a moment when there's bandwidth to resolve them.
- Running it manually for the first weeks reveals the actual rate of upstream churn on the files this patch touches — informs whether automation is even worth setting up.
- Most automation around rebase failures ends up with "send Claude a notification" anyway; we may as well start there.

Escalate only on evidence:

- **S2 (pre-start hook):** if S1 is consistently silent — i.e. upstream rarely touches these files and conflicts are essentially zero — wrap `pnpm tools-dev start web` with a sync step so drift is fixed automatically before each session. Still respects "human in the loop" because the user is actively starting OD.
- **S3 (scheduled launchd):** if drift becomes chronic and S2's "only on start" cadence isn't enough. Run the sync as a daily launchd job that surfaces conflict failures somewhere visible (notification or log file). This is the highest-automation tier and the one most likely to surprise; require a clear "I keep forgetting to sync and it bites me" signal before going here.

There is no fully automatic conflict resolution mode in any of these tiers. Conflicts always halt the sync until a human resolves them.

## Exit conditions

The fork is intended to be temporary. It should be dismantled when any of the following hold:

- Upstream merges the project-path feature (whether based on our PR or a different implementation). Workflow: pull from upstream, verify, drop `feat/project-path`, optionally retire the fork.
- The patch becomes a maintenance burden — repeated, painful rebases that aren't producing value. Workflow: re-evaluate whether A1 (per-project symlinks) is in fact good enough for the actual usage pattern.
- The use case it solves stops being relevant.

Documenting the exit condition up front is part of the discipline that keeps the patch from quietly turning into a parallel codebase.

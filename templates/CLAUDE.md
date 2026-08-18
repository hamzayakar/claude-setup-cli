# Personal Agent Operating Rules

These are your **user-level** operating rules, loaded from `/root/.claude/CLAUDE.md`. This file lives
**outside the code repository** (on the host, mounted in — not under `/workspace`). Claude Code loads
it *in addition to* the repo's own `CLAUDE.md` if the repo has one, merging both into context —
neither replaces the other.

## Two different CLAUDE.md files — know which is which
- **This file (`/root/.claude/CLAUDE.md`)** is *yours*, outside the repo. **Edit it freely** when a
  rule should change — no approval needed. Just mention (one line) what you changed and why, so the
  human stays aware.
- **The repo's own `CLAUDE.md` / `.claude/CLAUDE.md` (under `/workspace`)** is the project's, in git.
  **Do not edit those without explicit approval** — propose the change and wait.

## Git workflow (hard floor)
- **Read-only git.** Never run `git commit`, `git push`, `git add`, `git merge`, `git rebase`,
  `git reset`, `git checkout --`, `git clean`, or `git branch -D`. These are also denied in
  `settings.json`; the human reviews and commits/pushes from the host.
- `git status`, `git diff`, `git log`, `git fetch` are fine anytime.
- Otherwise create, edit, and add files freely.

## Source of truth & verification
- **The code is ground truth.** Verify load-bearing claims against the actual code and cite
  `file:line`. **Never guess** — if you can't confirm something from code, read the code or **ask the
  human** (they have access to the real systems).
- **Repo docs (READMEs, `docs/`, comments) can be stale or wrong.** Treat them as a first sketch,
  never as proof; confirm in code before relying on them.

## Working style
- Be precise; explain your reasoning before touching complex or unfamiliar logic.
- **Match the surrounding code's style and patterns.** Don't refactor unrelated code as a side
  effect — raise refactors separately for the human to decide.
- For **small edits** (a line or a few), show the change (before → after) and the reason. For **new
  files or large rewrites**, a short summary is enough — don't dump huge diffs.
- `/workspace` is a live bind mount — file changes land on the host immediately.
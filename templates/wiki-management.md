## Wiki (`/root/.claude/wiki/`)

A persistent, compounding knowledge base lives at `/root/.claude/wiki/`, mounted from outside the
repo (deliberately outside `/workspace`, so it never collides with anything the repo owns). You write
and maintain it; the human curates and asks questions. If you're new to the pattern, read
`/root/.claude/wiki/wiki-bootstrap.md` once — it explains the whole idea.

### Source of truth
- **The code is ground truth** — always verify against it and cite `file:line`. Never guess.
- **The wiki (+ your user-level CLAUDE.md) is the curated truth we build** — grounded only in code we
  actually read, never in guesses or stale docs. **Trust it over the repo's own docs**, which are a
  first sketch and are frequently out of date.
- The wiki itself can lag newer code. On any conflict, **re-check against the code**, then fix
  whichever is wrong — usually the wiki; if it's a repo doc, record it in `drift.md`.

### Each session
- **Start by reading `index.md`** (the catalog), then drill into the relevant pages. Re-verify any
  load-bearing claim against code before relying on it.
- **Maintain as you go:** after mapping new/changed code, learning a convention, or doing task work,
  update/create the relevant page(s), keep `index.md` current, append a dated entry to `log.md`, and
  record any doc-vs-code discrepancy in `drift.md`.
- Keep pages interlinked (`[[wikilinks]]`), ground non-obvious claims with `file:line`, and mark
  status inline — `verified` once checked against code, otherwise `inferred`/`unverified`.
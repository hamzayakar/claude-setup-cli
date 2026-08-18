# claude-setup-cli

A shell script for bootstrapping isolated Claude Code development environments using a standard Claude subscription (Pro/Max/Team) — no Google Cloud / Vertex AI required.

This setup provides a **Unified Agent Architecture**. It mounts your code repository and a personal configuration layer into a single Docker container, while guaranteeing zero pollution to your Git repository — the repo's own `CLAUDE.md` and `.claude/` directory, if it has them, are never touched or hidden.

## Requirements

- Bash
- Docker (running)
- Git (configured on your host machine for SSH or HTTPS cloning)
- The `acl` package (`setfacl`/`getfacl`) — most Debian/Ubuntu hosts already have this;
  otherwise `sudo apt install acl`. Used to grant your host user direct read/write access
  to the files the container writes (see [Host File Access](#host-file-access)).
- A Claude subscription (Pro, Max, or Team) or API/enterprise access

## Setup & Usage

```bash
# New project, empty repository
bash claude-setup.sh --project my-project

# New project with an existing Git repository (uses your host's SSH keys)
bash claude-setup.sh --project my-project --repo git@gitlab.company.com:group/repo.git

# With a personal wiki knowledge base and internal logs exposed
bash claude-setup.sh --project my-project --wiki=true --internals=true
```

### Adding Features Later (Day 2 Operations)

```bash
# Add a Wiki directory
bash claude-add-wiki.sh --project my-project

# Expose Claude's internal files
bash claude-add-internals.sh --project my-project
```

Safely updates `docker-compose.yml`, creates the necessary directories, and wires the new rules or mounts — no existing content is ever overwritten.

### Tearing Down a Project (Day 2 Operations)

```bash
# Stop the container and remove its Docker volume(s). Repo, config, wiki,
# memory-and-sessions/ and internals/ are left untouched on disk.
bash claude-destroy.sh --project my-project

# Also permanently delete the entire project directory, including the git repo.
# Irreversible — prompts you to re-type the project name to confirm.
bash claude-destroy.sh --project my-project --purge
```

Use the first form for a clean reinstall (`docker compose up -d --build` afterwards rebuilds
against the same files). Use `--purge` only when you're actually done with the project.

## Authentication

This setup uses Claude Code's normal subscription login flow — no separate cloud CLI or service account needed.

```bash
cd ~/projects/my-project/infra
docker compose up -d --build
docker compose exec -it claude claude
```

The first time, `claude` will print a browser login URL. Open it, sign in, and paste the resulting code back into the terminal. Your login is then cached inside the container's `claude-home` Docker volume — persisted across restarts, but never written anywhere on your host filesystem.

Each project has its **own, separate** `claude-home` volume — this is intentional (see
[Git Isolation & Security](#git-isolation--security)), so you'll log in once per project,
not once overall.

Your login also depends on a stable `machineID`, persisted via the `claude-json-state` volume
— see [Persisting Claude Code's Own State](#persisting-claude-codes-own-state). Without it,
every rebuild would silently force you to log in again even though your token hadn't expired.

## Directory Architecture: Host vs. Container

### 1. The Host View (Your Machine)

```text
~/projects/my-project/
  repo/                    # The actual Git repository (clean code only)
    .git/
    src/
    package.json
  config/                  # Your personal agent layer — separate from the repo entirely
    CLAUDE.md
    settings.json
    wiki-management.md     # (wiki only) wiki rules, imported into CLAUDE.md
  memory-and-sessions/     # Full conversation transcripts + auto-memory — host-visible, durable
    memory/
    <session-id>.jsonl
  internals/               # (Optional) Claude Code's own internal state, exposed for visibility
    user-messages/
      history.jsonl        # Your own prompt history (not Claude's replies)
    file-history/          # Versioned snapshots of files Claude has edited (undo/diff source)
    paste-cache/           # Large pastes you've dropped into the prompt
  wiki/                    # (Optional) Personal knowledge base
    index.md
    wiki-bootstrap.md
  infra/                   # Docker infrastructure
    Dockerfile
    docker-compose.yml
```

### 2. The Container View (Claude's Perspective)

```text
/workspace/                        # = repo/, and ONLY repo/ — nothing else is ever mounted here
  .git/
  src/
  package.json
  CLAUDE.md                        # (if the repo itself has one — untouched, fully visible)

/root/.claude/
  CLAUDE.md                        # Mounted from ../config/CLAUDE.md (your personal, user-level rules)
  settings.json                    # Mounted from ../config/settings.json
  wiki-management.md               # Mounted from ../config/wiki-management.md, imported by CLAUDE.md (when --wiki)
  projects/-workspace/             # Mounted from ../memory-and-sessions/ (transcripts + memory/)
  history.jsonl                    # Mounted from ../internals/user-messages/history.jsonl (if enabled)
  file-history/                    # Mounted from ../internals/file-history/ (if enabled)
  paste-cache/                     # Mounted from ../internals/paste-cache/ (if enabled)
  wiki/                            # Mounted from ../wiki/ (if enabled)
  .claude.json                     # Symlink to /root/claude-state/.claude.json (see
                                   # "Persisting Claude Code's Own State" below) — stable
                                   # across rebuilds, never bind-mounted to host
  .credentials.json                # Your login token — lives only in the claude-home Docker volume
  plugins/                         # Also stays in claude-home only
```

There are **two distinct `CLAUDE.md` files**, and Claude Code loads *both*, merging them into context (neither replaces the other):

- **`/root/.claude/CLAUDE.md`** — your **user-level** personal rules, mounted from `config/`, outside the repo. The agent is allowed to **edit this one freely** (it's yours, not the project's).
- **`/workspace/CLAUDE.md`** — the **repo's own** rules, if it has them. Git-tracked, untouched by this setup, and the agent must not edit it without your approval.

Nothing is shadowed, and `git status` inside the container always reflects the repo's true state.

## Host File Access

Everything under `repo/`, `memory-and-sessions/`, `internals/` (when enabled), and `wiki/`
(when enabled) is written to by the container, which runs as root — by default that would
leave those files owned by root on your host disk, unreadable/uneditable (and, for `repo/`,
un-`git commit`-able) by your own user without `sudo`.

`claude-setup.sh` fixes this with a POSIX ACL (`setfacl -m u:$(whoami):rwx ...` plus a
*default* ACL so it also applies to files the container creates later) — no changes to the
container's user, no group to join, takes effect immediately.

**One caveat, handled automatically:** a directory's default ACL is applied when a file is
*created*, but a file that the tool creates as `0600` (owner-only) ends up with an empty ACL
**mask**, which masks out the granted host-user entry — so it stays root-only/unreadable despite
the default ACL. Claude Code writes some internal files this way (session `.jsonl` transcripts,
`paste-cache/`). To keep them host-readable without any manual step, `templates/settings.json`
ships a **`Stop` hook** that runs `chmod -R g+rwX` over the mounted internal directories at the end
of every turn — re-opening the mask so those files (existing and new) are readable/writable from the
host. If you ever hit a stray permission error, re-run the same `setfacl`/`chmod` against the
affected folder.

## Persisting Claude Code's Own State

`/root/.claude.json` (a sibling of `/root/.claude/`, not inside it) holds Claude Code's own
CLI state: `userID`, `machineID`, onboarding flags, and model/feature caches. Docker can only
mount a named volume onto a *directory*, not a single file — so `templates/Dockerfile` seeds
a small `/root/claude-state/` directory with an empty `{}` file and symlinks
`/root/.claude.json` to it. `docker-compose.yml` mounts a dedicated `claude-json-state` named
volume onto `/root/claude-state/`, keeping this file's real content off your host disk (same
as `claude-home`) while still surviving `docker compose down` + `up --build`.

This matters beyond avoiding a "configuration file not found" message on every rebuild: Claude
Code's login session appears to be tied to `machineID`. Before this file persisted, every
container rebuild generated a fresh `machineID`, silently invalidating your still-valid login
token and forcing a real re-authentication. With `machineID` now stable, rebuilding no longer
requires logging in again — only the login token's own natural expiry does.

## Git Isolation & Security

1. **Host-Side Cloning:** `claude-setup.sh` runs `git clone` using your host machine's SSH keys. The container never receives your SSH keys — it's physically unable to push to the remote.
2. **Commit Restrictions:** `settings.json` denies Git mutation commands (`git commit`, `git push`, `git add`, `git rebase`, `git merge`, `git reset`, `git checkout --`, `git clean`, `git branch -D`) as a hard, unconditional floor — a human always reviews and commits from the host.
3. **The hard floor can't be self-edited.** The agent may freely edit its *user-level* `CLAUDE.md` (personal rules), but `settings.json` — which holds the git-deny floor — is itself denied to the agent's `Read`, `Write`, and `Edit`. So the agent cannot loosen its own guardrails; only you, on the host, can.
4. **Nothing shadows the repo.** Unlike setups that bind-mount a personal `CLAUDE.md` directly onto the repo's own path, this setup never places anything inside `/workspace` except the repo itself. The only `.git/info/exclude` entry ever needed is `CLAUDE.local.md` — Claude Code's own native personal-notes file, which isn't auto-gitignored by the tool itself.

## Known limitations

- Credentials live in a file (`.credentials.json`), protected by a `settings.json` deny rule blocking the `Read` tool from that path — this is solid for the `Read` tool specifically, but Bash retains a narrow, hard-to-fully-close residual gap (a sufficiently creative shell command could in principle still reach it). Accepted as proportionate for a single-developer dev container; not something a "smarter" settings.json can fully close.
- Claude Code's OS-level sandbox feature does not currently work inside this container (Docker's default security profile blocks the underlying kernel operation it needs) and hasn't been enabled.
- Session `.jsonl` files under `memory-and-sessions/` use an internal, undocumented format that Claude Code doesn't guarantee to keep stable across versions. You can hand-edit one to prune bad turns from a conversation, but this isn't officially supported: worst case, `--resume` breaks for **that one session only**. Prefer Claude Code's own `/rewind` and `/branch` when they cover what you need.
- `plugins/` (installed marketplace registry + clones) is deliberately **not** exposed to the host. Manage marketplaces from inside a session (`/plugin marketplace add <source>`) instead.

## templates/

| File | Purpose |
|------|---------|
| `Dockerfile` | Container image based on `node:20-slim`, installing Claude CLI, git, and curl — also seeds `/root/claude-state/.claude.json` and symlinks it into place (see [Persisting Claude Code's Own State](#persisting-claude-codes-own-state)). |
| `docker-compose.yml` | Template for the unified agent — volume mounts, no cloud-provider env vars. |
| `settings.json` | Default permissions — git mutations denied, file access scoped to the repo (+ wiki), a `Stop` hook that keeps host-written internal files readable, and a self-lock so the agent can't edit `settings.json` itself. |
| `CLAUDE.md` | Personal, **user-level** agent rules (editable by the agent, unlike the repo's own `CLAUDE.md`), loaded as Claude Code's user-level memory. |
| `wiki-management.md` | Wiki rules — copied to `config/`, imported into `CLAUDE.md`, and mounted to `/root/.claude/wiki-management.md`, only when `--wiki=true`. |
| `wiki-bootstrap.md` | The foundational wiki-pattern guide, placed into the wiki directory. |
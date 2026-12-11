# Agent Workflow Cheatsheet

Quick reference for running coding agents on tracked issues: one issue, one
checkout, one tmux window — a git worktree where the repo has per-checkout state
worth isolating, the branch in place where it does not. Skills live in
`extras/claude/skills/`; the shell functions in `bash/functions`.

---

## The lifecycle

Six skills, in order. Each is the source of truth for its own step.

| Skill | When | What it does | Writes code? |
|-------|------|--------------|--------------|
| `/dispatch` | Front of everything | Resolves issues, creates each branch — in a provisioned worktree and tmux window where the repo wants one — runs the read, reports briefs and questions | No |
| `/preflight` | Standing in a branch | Reads the ticket, comments, relations, and the code it names; briefs; interrogates | No |
| `/takeoff` | Questions answered | Verifies env, captures a green baseline, ticket → In Progress, builds to the plan | Yes |
| `/approach` | Work done | Splits the tree into a commit series, pushes, opens a **draft** PR | Commits |
| `/crosscheck` | PR is up | Verifies each review finding (bot or human) against the code; reports which hold up. Use `/code-review --comment` instead if the PR bots' agent spend is used up | Only if asked |
| `/land` | PR approved | Merges preserving the series, deletes branch, syncs main, closes the issue | Merges |

Two invariants worth remembering:

- **Nothing commits before `/approach`.** It reads the whole working tree and cuts
  commits by *reason*. Checkpoint commits hand it a half-built history to fight.
- **`/land` merges, never squashes**, so the series survives on `main`.

`/dispatch` runs `/preflight`'s read internally, minus its plan-mode ending — so
use `/dispatch` to start from an identifier, `/preflight` when you are already on
the branch.

---

## Worktree mode and branch mode

`/dispatch` asks the repo which one it wants:

```bash
test -x bin/worktree-setup && echo worktree || echo branch
```

That script is what assigns ports, hostname, and database, so its presence is the
repo's own statement that a parallel checkout buys something here. Without it —
this dotfiles repo, a docs repo, anything with no per-checkout state — dispatch
works in **branch mode**: `git switch -c <branch>` in place, no worktree, no
window, nothing to provision or tear down. The test is `-x` rather than `-f`
because `wta` runs the script only when it is executable, and keying on the same
bit keeps the two from ever disagreeing about which mode a repo is in. A repo that
wants isolated checkouts but has nothing to provision opts in with an executable
empty file.

Branch mode is single-issue by construction, since one checkout holds one branch.
`/dispatch` takes one identifier there, against as many as you like in worktree
mode.

**Overriding the default.** `--worktree` and `--branch` force a mode for the whole
invocation and beat the test. Position does not matter; anything that is not a flag
is an identifier.

| Invocation | Effect |
|------------|--------|
| `/dispatch DOT-30` | The repo decides |
| `/dispatch DOT-30 --worktree` | Isolated checkout even where the repo asks for none |
| `/dispatch DOT-30 --branch` | Branch in place, skipping provisioning this change does not need |
| `/dispatch DOT-30 --db clone` | Worktree gets its own copy of the dev database instead of sharing the main checkout's |

`--worktree` is the one that earns its keep. Branch mode assumes the live checkout
is free, and sometimes it is not: a long-running branch mid-test, a bisect, a
config you are actively living in and would rather not disturb. Forcing a worktree
gives a second issue somewhere to happen that cannot perturb any of it.

**In a symlinked repo, forced-worktree edits are inert — and that is the point.**
The symlinks in `$HOME` still point at the main checkout, so nothing reads the
worktree's copy: a shell rc edited there changes no new shell, a Neovim config
edited there changes no Neovim. That is exactly what makes such a change safe to
eyeball and diff before it takes effect anywhere. It reaches the live environment
when the branch merges into the checkout the symlinks point at, and not before.
Worth saying out loud every time, because the alternative is losing an hour to
"why did nothing change?"

`--branch` is the cheaper direction: skip ports, hostname, and database for a
README line or a comment fix in a repo that would otherwise provision all three.

**Choosing the database.** `--db reuse|clone` relays through to the repo's
`bin/worktree-setup`, which then makes the choice instead of prompting for it.
`reuse` is the default and nearly always right — a worktree that only reads the
dev database wants the data already in it. Use `clone` when the branch *writes*:
a destructive migration, a backfill, a seed rewrite, anything you would not want
landing in the database the main checkout points at. It applies to every issue in
the invocation and is ignored on a re-run, where the mode already in
`.envrc.worktree` wins. Branch mode has no provisioning to configure, so `--db`
there is an error rather than a no-op.

---

## Worktree commands

`taxi` and `park` are aliases for the `wta` and `wtr` shell functions (see
[`docs/airboss.md`](../airboss.md)). Use the aliases at the keyboard. Skills and
scripts call `wta`/`wtr` by name, so error messages and the rest of this doc use
those names.

| Command | Action |
|---------|--------|
| `taxi <branch>` | Create worktree, `cd` into it, rename the current window |
| `taxi -w <branch>` | Same, but give it its own tmux window running a Claude session named for the ticket, and stay put — the `/dispatch` form |
| `taxi --db clone <branch>` | Either form, but hand `bin/worktree-setup` the database mode instead of letting it prompt. `reuse` (the default) shares the main checkout's dev database; `clone` copies it, for a branch that writes |
| `taxi -h` | The flags and what they do |
| `park <branch>` | Stop overmind, run teardown, remove worktree, close its window (or its promoted session) |
| `park` (no branch) | Pick the worktree to park with fzf (terminal only; without a TTY it prints usage) |
| `park --db drop <branch>` | Same, but hand `bin/worktree-teardown` the database mode instead of letting it prompt. `keep` (what teardown does anyway with no terminal) leaves the cloned database; `drop` removes it. No effect on a reuse-mode worktree, which has no clone |
| `wtinfo` | What setup assigned here: URL, ports (with up/down), database mode — or `unprovisioned worktree` in a repo that has no `bin/worktree-setup` |
| `ovls` | Every running overmind, with its directory and whether its socket survives |
| `ovclean` | Kill orphaned overminds and stale overmind tmux servers |
| `killport <port> [sig]` | Kill whatever is listening on a TCP port |
| `promote [name]` / `peel` | Move the current window into a session of its own (named for the window), processes and all, for a Ghostty tab — `tm <name>` to attach |

Flags go **before** the branch name, in any order; both `wta` and `wtr` refuse a
trailing flag rather than silently dropping it, which is what an unnoticed `--db`
would do. The two parse alike on purpose — as do the `bin/worktree-setup` and
`bin/worktree-teardown` they forward to, which are the authority on the values
each `--db` accepts (`reuse|clone` going up, `keep|drop` coming down).

**`--db` needs a `bin/` script that takes it.** Pointed at a repo whose
`worktree-setup` or `worktree-teardown` predates the flag, the script exits on the
unknown argument — and on the teardown side that stops the removal after overmind
is already down. Leave `--db` off for those repos; without it both functions call
the scripts exactly as they always did.

Worktrees live at `<repo>.worktrees/<branch>`. Branch names follow
`KEY-short-slug` (`APP-191-track-llm-tokens`); the skills match on the key and
number only, so the slug is free-form — keep it short, since it drives hostnames
and database names downstream.

---

## The tmux window model

`wta -w` gives each worktree a detached window named for the ticket, running a
Claude session of the same name (`claude --name`), so the window, the prompt box
and the `/resume` picker all agree. Starting it here rather than leaving an empty
shell is deliberate: an empty window makes "go over there and start claude" the
expensive option and carrying on in the dispatching session the cheap one, which
is how a ticket gets implemented from the main checkout against the wrong
`.envrc`.

The point of the window is **addressability**, not tidiness:

```bash
tmux capture-pane -t "<session>:=APP-191" -p -S -50   # read an agent's state
tmux send-keys    -t "<session>:=APP-191" wtinfo Enter # nudge it
```

Qualify the target with the session (`monicur:=APP-191`) or use the window id
(`@23`). A bare `=NAME` resolves only within the *current* session, and an agent's
shell is routinely attached to a different one.

The status bar shows each Claude session's state as a glyph before its window
name: a cog while it works, an orange bell when it is blocked on you (permission
prompt, question, plan approval), a green check when its turn is over, a red
warning if the turn died, and a moon for a session nobody has prompted yet. The
`tmux-claude-state` hook sets the window option `@claude_state` on each event
and `.tmux.conf` draws it; a window with no Claude session shows no glyph. A
session shows nothing until its first hook event after the hook was installed.
`prefix w` lists every prepared runway with what is running in it.

**Do not nest tmux sessions.** Overmind already runs a private tmux server per
instance (`-L overmind-<title>-<hash>`), invisible to `tmux ls` and prone to
orphaning — that is what `ovls`/`ovclean` exist for. A third layer compounds it
and costs a prefix keystroke — and vim-tmux-navigator's `C-h/j/k/l` stop at the
outer layer, so inner panes need `C-\` plus a key. Split panes and zoom instead;
a task genuinely needing many views should get a *sibling* session, not a nested
one.

**Promoting a window to a session.** One window's worth of splits gets cramped
once a worktree needs overmind, a console and nvim side by side. Ghostty tabs are
the namespace, so the move is a sibling session in its own tab: run `promote`
from inside the ticket's window, then `tm APP-191` in a new Ghostty tab. tmux's
`move-window` carries the window across intact — the Claude session, overmind and
anything else running keep going, and the window id (`@23`) survives, so
id-based `capture-pane`/`send-keys` targets still work; name-based ones become
`APP-191:=APP-191`. A promoted window no longer shows in `prefix w`, which lists
the current session only. `wtr` closes the promoted session along with the
worktree. In a session with only that one window, `promote` renames the session
instead, since moving its last window would destroy it and detach the client.

---

## Per-worktree environment

Three env layers, last one wins:

| File | Tracked? | Holds |
|------|----------|-------|
| `.envrc` | Yes | Shared defaults |
| `.envrc.private` | No | Secrets, machine-local overrides (template: `.envrc.example`) |
| `.envrc.worktree` | No | Ports, hostname, database — written by `bin/worktree-setup` |

A repo opts into worktree mode by providing two executables, which `wta`/`wtr`
run — and whose presence is what `/dispatch` tests for:

- `bin/worktree-setup` — idempotent; assigns ports, hostname, database; writes `.envrc.worktree`
- `bin/worktree-teardown` — removes routes, disposable databases, whatever setup created

A `--worktree` dispatch of a repo with neither still gets its own checkout and
window; there is simply nothing to write into `.envrc.worktree`, which is what
`wtinfo` reports there.

**The app URL is `https://$APP_HOST`**, read from the environment. Never assume
`localhost:3000` — in a worktree that belongs to the main checkout.

### Running the app

```bash
prefix -          # stacked split (prefix | for side by side)
overmind start    # foreground, output visible
```

These splits carry `-c "#{pane_current_path}"`, so the new pane starts in the
worktree. tmux's default `"` and `%` are unbound in `.tmux.conf` — and would
have opened in the session's start directory, i.e. the main checkout.

`overmind start -D` daemonizes (`overmind echo` for logs, `overmind quit` to
stop); `overmind connect <process>` attaches to one process inside overmind's own
tmux — the case `C-\` (send-prefix) exists for. Starting the server is manual and
deliberate: most tickets never need it, and one server per prepared worktree
would burn ports, connections, and CPU on runways you never fly.

---

## Gotchas

**Shell functions reach agents through a snapshot taken at session start**
(`~/.claude/shell-snapshots/`). Editing `bash/functions` does not reach a running
session, and the failure is silent rather than a clean error. Any skill calling
`wta`/`wtr`/`wtinfo` must `source "$HOME/dotfiles/bash/functions"` first; after
changing them, start a fresh session. `make check` is what verifies a change to
them: it parses the file under both bash and zsh, then runs
`test/worktree_functions_test.sh`, which covers both argument parsers and
asserts that `--db` reaches the `bin/` scripts as two arguments rather than one.

**Skills are symlinked one directory at a time** by `bin/install-ai.sh`. A newly
created skill is invisible until linked — re-run the installer or link it by hand.

**One session per runway, enforced.** The `runway-write-guard` hook
(`extras/claude/hooks/`, wired into `settings.json` by `bin/install-ai.sh`) denies
writes and command runs against a runway (a worktree `wta` made, carrying a
callsign marker) from a session rooted anywhere else, and names the runway's
session in the denial. Plain `git worktree add` checkouts are not guarded. Reads
stay allowed, so a dispatching session can still brief from the main checkout.
Two consequences worth knowing: a write-ish command that merely *mentions* a
runway path is denied too, and if one session genuinely should own a runway,
`EnterWorktree({path: …})` moves it there properly instead of prefixing every
call with `git -C`. Its sibling, `runway-callsign`, names a hand-started session
on a runway after its callsign. Vocabulary and the marker format:
[`docs/airboss.md`](../airboss.md).

**The compose stack is a singleton run from the main checkout.** Never
`docker compose up` from a worktree; per-worktree routing happens through files
dropped into the main checkout's watched traefik directory.

**MCP servers: name is the tenant.** OAuth grants key on the server *name*, so
`linear-personal` and `linear-monicur` share a URL while holding different
workspace grants. Project scope (`.mcp.json`, committed) and user scope both
follow you into worktrees; **local scope does not** — never use it.

**Per-project disabling of user-scope MCP servers only works machine-locally**
(`~/.claude.json`, what the `/mcp` toggle writes). A committed
`.claude/settings.json` disable list is silently ignored.

---

## A full pass

```bash
# from the main checkout, inside tmux
git switch main && git pull --ff-only
docker compose up -d                  # infra singleton, if the repo has one
claude
```

```
/dispatch APP-191                     # worktree + window + brief + questions
```

Answer the questions, then in the ticket's window (`prefix w`):

```bash
claude
```

```
/takeoff                              # baseline, In Progress, build
/approach                             # commit series + draft PR
```

Mark the PR ready, then:

```
/crosscheck                           # verify the review findings
/land                                 # merge, clean up, close the issue
```

```bash
park APP-191-track-llm-tokens         # teardown when finished or abandoning
```

In branch mode there is no second window and no teardown: `/takeoff` onward run in
the session you dispatched from, and cleaning up is `git switch main` plus
`git branch -d <branch>`.

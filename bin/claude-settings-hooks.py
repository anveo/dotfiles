#!/usr/bin/env python3
"""Register this repo's Claude hooks in ~/.claude/settings.json, and remove
retired ones.

    python3 bin/claude-settings-hooks.py SETTINGS_PATH HOOKS_DIR

Run by bin/install-ai.sh. settings.json is untracked and machine-local; this
is the one place the repo writes to it. The edit is idempotent and keyed on
the command string, so a second run changes nothing and leaves the file
untouched.

Retired commands:
  - worktree-guard, the old name of runway-write-guard. Left in place it
    would point at a dangling symlink and run on every Bash and Edit call.
  - rtk's hook (`rtk hook claude`, or the `rtk-rewrite.sh` script older rtk
    versions registered). rtk was removed from these dotfiles; its hook
    silently rewrote commands, and with rtk uninstalled it fails on every call.
"""

import json
import os
import sys

settings_path, hooks_dir = sys.argv[1], sys.argv[2]
# Absolute paths, not "$HOME/...": settings.json is generated and machine-local,
# and a literal that depends on shell expansion fails silently if the runner
# does not do it.
WANTED = [
    # (event, matcher or None, hook name)
    ("PreToolUse", "Bash|Edit|Write|NotebookEdit", "runway-write-guard"),
    ("SessionStart", None, "runway-callsign"),
    # tmux-claude-state reads the event name itself, so one script serves every
    # event that changes what a session is doing. Notification is unfiltered
    # here; the script ignores the types that are not a block.
    *[(event, None, "tmux-claude-state") for event in (
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
        "PostToolUseFailure", "Notification", "Stop", "StopFailure", "SessionEnd",
    )],
]
RETIRED = [os.path.join(hooks_dir, "worktree-guard")]


def retired(command):
    # A hand-edited settings.json may hold a non-string here; leave it alone
    # rather than abort the install.
    if not isinstance(command, str):
        return False
    if command in RETIRED:
        return True
    words = [word.strip("\"'") for word in command.split()]
    if not words:
        return False
    if os.path.basename(words[0]) == "rtk":
        return True
    return any(os.path.basename(word) == "rtk-rewrite.sh" for word in words)


try:
    with open(settings_path) as handle:
        settings = json.load(handle)
except FileNotFoundError:
    settings = {}
except (json.JSONDecodeError, ValueError) as error:
    sys.exit(f"WARNING: {settings_path} is not valid JSON ({error}); "
             "leaving it alone. Register the runway hooks by hand.")

hooks = settings.setdefault("hooks", {})
changed = False

# Drop retired commands; drop an entry only when nothing else is left in it.
for event, entries in hooks.items():
    kept = []
    for entry in entries:
        inner = []
        for hook in entry.get("hooks", []):
            if retired(hook.get("command")):
                changed = True
                print(f"removed retired hook from {event}: {hook.get('command')}")
            else:
                inner.append(hook)
        if len(inner) != len(entry.get("hooks", [])):
            if not inner:
                continue
            entry["hooks"] = inner
        kept.append(entry)
    hooks[event] = kept

for event, matcher, name in WANTED:
    command = os.path.join(hooks_dir, name)
    entries = hooks.setdefault(event, [])
    if any(h.get("command") == command for e in entries for h in e.get("hooks", [])):
        print(f"{name} already registered for {event} in {settings_path}")
        continue
    entry = {"hooks": [{"type": "command", "command": command}]}
    if matcher:
        entry = {"matcher": matcher, **entry}
    entries.append(entry)
    changed = True
    print(f"registered {name} for {event} in {settings_path}")

if changed:
    tmp = settings_path + ".tmp"
    with open(tmp, "w") as handle:
        json.dump(settings, handle, indent=2)
        handle.write("\n")
    os.replace(tmp, settings_path)

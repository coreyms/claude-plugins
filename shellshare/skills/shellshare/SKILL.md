---
name: shellshare
description: >-
  Share a live, persistent terminal session between the user and Claude. Use this
  whenever the user wants Claude and a human to work in the SAME terminal, or when
  Claude needs to run an INTERACTIVE or STATEFUL program that must persist across
  steps — logging into a server over SSH, driving a REPL (python/node/psql), a
  program with a password / 2FA / sudo prompt, a menu-driven TUI, or a long-running
  process. Trigger phrases: "shared terminal", "connect Claude to a terminal",
  "SSH into my server together", "watch what you're typing", "pair on the shell",
  "run this interactively". Requires the `shellshare` CLI and tmux to be installed.
allowed-tools: Bash
---

# shellshare — driving a shared terminal

`shellshare` wraps **tmux** so a human and Claude share ONE persistent terminal
(a PTY that lives between your individual tool calls). You type into it and read
it with plain, non-interactive commands; the human attaches to the same pane and
sees everything live.

## The command

Invoke the bundled CLI as **`shellshare`** (the plugin's SessionStart hook
symlinks it onto `~/.local/bin`). If `shellshare` is not found on PATH, call the
bundled script directly at `"$CLAUDE_PLUGIN_ROOT/bin/shellshare.sh"`.

Prerequisite: **tmux must be installed** (`brew install tmux`, or
`apt-get install tmux`). If a command fails with "tmux is not installed," tell the
user to install it and stop.

## Verbs

| Command | What it does |
|---|---|
| `shellshare start [name]` | create/reuse the shared session (default name: `shared`) |
| `shellshare send [name] "<cmd>"` | type a command line + Enter into the session |
| `shellshare key [name] <key>` | send a raw key: `C-c` (Ctrl-C), `Up`, `Enter`, `Escape`, `Tab`, `q` |
| `shellshare read [name] [N]` | print the current screen; with `N`, include the last N scrollback lines |
| `shellshare attach [name]` | print the `tmux attach` command for the human to join |
| `shellshare list` | list sessions |
| `shellshare stop [name]` | kill the session |

## Core loop

1. `shellshare start` once at the beginning.
2. Tell the human how to watch: run `shellshare attach` and relay the
   `tmux attach -t <name>` line to them.
3. To do work: `shellshare send "<cmd>"`, then briefly wait, then
   `shellshare read` to see the result. Commands run in a REAL shell, so state
   (cwd, env vars, an open ssh/REPL session) persists between your calls.
4. For control keys or navigating a prompt/TUI, use `shellshare key` (e.g.
   `shellshare key C-c` to interrupt).

Reading tips: the pane is a snapshot — if output is still streaming, read again.
Use `shellshare read 200` to pull scrollback when a command produced more than one
screen.

## Interactive login / SSH pattern

```
shellshare send "ssh user@host"      # initiate the connection
shellshare read                       # observe: host-key question? password prompt?
```

- **Host-key prompt** ("Are you sure you want to continue connecting?"):
  `shellshare send "yes"` (only if the user expects/ trusts this host).
- **Password / 2FA prompt:** prefer to let the HUMAN type it in their attached
  view — ask them to enter it, then `shellshare read` to confirm you're in. Do NOT
  send passwords with `send` unless the user explicitly asks; they can leak into
  shell history and logs. Key-based auth avoids the prompt entirely.
- Once logged in, keep using `send`/`read` — the remote shell is now the session's
  foreground program.

## Safety

- Everything you `send` runs with the user's full privileges in a real shell.
  Apply the same caution as any Bash command: confirm before destructive or
  outward-facing actions, and don't run something you can't reverse without
  checking first.
- Never echo, log, or `send` secrets the user typed. When in doubt about a
  credential, hand the keyboard back to the human.
- The session is shared: coordinate turns. If the human is mid-keystroke, don't
  clobber their input — read first.

# shellshare

**A shared, persistent terminal session for you and Claude Code.**

`shellshare` wraps [tmux](https://github.com/tmux/tmux) so a human and Claude Code
can both work in the *same* terminal at the same time. Claude drives it with plain,
non-interactive commands (`send` / `read`); you attach to the same pane and watch
live — and can take over any prompt (like typing a password yourself).

Because the session is a real, persistent PTY, it unlocks the things a stateless
tool normally can't do: **SSH logins, REPLs, `sudo`/2FA prompts, TUIs, and
long-running processes** all keep running between Claude's steps.

---

## Install

**1. Install the Claude Code plugin** (this also ships the `shellshare` CLI):

```
/plugin marketplace add coreyms/shellshare      # ← change coreyms to your GitHub handle
/plugin install shellshare@shellshare
/reload-plugins
```

**2. Install tmux** (the one system dependency a plugin can't ship for you):

```bash
brew install tmux            # macOS
sudo apt-get install tmux    # Debian/Ubuntu
```

That's it. On your next Claude Code session, the plugin symlinks `shellshare` onto
`~/.local/bin` and Claude automatically knows how to use it. If `~/.local/bin`
isn't on your `PATH`, add this to your shell profile:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

> **Not using the plugin?** You can also just grab `bin/shellshare.sh`, `chmod +x`
> it, and put it on your PATH. tmux is still required.

---

## Usage

Start a session and tell Claude to use it — or just say *"let's share a terminal"*
and the skill kicks in. Manually, the verbs are:

| Command | What it does |
|---|---|
| `shellshare start [name]` | create/reuse the shared session (default: `shared`) |
| `shellshare send [name] "<cmd>"` | type a command line + Enter |
| `shellshare key [name] <key>` | send a raw key (`C-c`, `Up`, `Enter`, `Escape`, …) |
| `shellshare read [name] [N]` | print the screen (with `N`, include N scrollback lines) |
| `shellshare attach [name]` | print the `tmux attach` command to join |
| `shellshare list` | list sessions |
| `shellshare stop [name]` | kill the session |

**Join a running session yourself:**

```bash
tmux attach -t shared      # detach with: Ctrl-b then d
```

### Example: SSH into a box together

```
you>    let's ssh into my server
claude> shellshare start
        shellshare send "ssh you@your-host"
        shellshare read          # sees the password prompt
        → "Go ahead and type your password in your attached terminal."
you>    (type password live — Claude never sees it)
claude> shellshare read          # confirms you're logged in, continues
```

---

## How it works

tmux holds a long-lived PTY in the background. Claude's tools are stateless
(each call spawns a process and returns), so a bare `ssh` or REPL would lose its
state between calls. tmux decouples *session lifetime* from *call lifetime*:
Claude reaches into the same pane on every call with `send-keys` / `capture-pane`,
and you attach as a second client. One session, two participants.

---

## Security

Commands sent to the session run **as you, with your full privileges,** in a real
shell. Only share a session with an agent you trust, and prefer typing secrets
(passwords, tokens) yourself in your attached view rather than having them sent
through `send`, where they can land in shell history or logs.

---

## License

MIT — see [LICENSE](LICENSE).

#!/usr/bin/env bash
#
# shellshare — a thin wrapper over tmux that gives a human and an automated
# agent (Claude Code) a SHARED, persistent terminal session.
#
#   • The session is a long-lived PTY held by tmux. It survives between the
#     agent's individual (stateless) tool calls, so interactive programs
#     (ssh, REPLs, sudo prompts, top, ...) keep running.
#   • The agent drives it non-interactively:  `shellshare send "<cmd>"`  to type,
#     `shellshare read`  to see the current screen.
#   • You attach to the SAME pane with  `shellshare attach`  — you see everything
#     live and can type yourself. Either party can take over any prompt.
#
# SECURITY: commands sent here run as YOU, with your privileges, in a real
# shell. Only grant an agent access to a session you're comfortable sharing.
# Prefer typing secrets (passwords) yourself in your attached view rather than
# sending them through `send`, where they may land in shell history / logs.
#
# Usage:
#   shellshare start [name]      create (or reuse) a detached shared session
#   shellshare send [name] "cmd" type a command line + Enter into the session
#   shellshare key  [name] <k>   send a raw tmux key (e.g. C-c, Up, Enter, Escape)
#   shellshare read [name] [N]   print the screen (optionally last N scrollback lines)
#   shellshare attach [name]     print the command YOU run to join the session
#   shellshare list              list all shellshare/tmux sessions
#   shellshare stop [name]       kill the session
#   shellshare version           print version
#
# [name] defaults to $SS_SESSION or "shared".

set -euo pipefail

SHELLSHARE_VERSION="1.0.0"
DEFAULT_SESSION="${SS_SESSION:-shared}"

die() { echo "shellshare: $*" >&2; exit 1; }
need_tmux() { command -v tmux >/dev/null 2>&1 || die "tmux is not installed — install it (e.g. 'brew install tmux' or 'apt-get install tmux')"; }
has_session() { tmux has-session -t "$1" 2>/dev/null; }

cmd="${1:-}"; shift || true

case "$cmd" in
  start)
    need_tmux
    session="${1:-$DEFAULT_SESSION}"
    if has_session "$session"; then
      echo "session '$session' already exists — reusing it"
    else
      # Create detached with a generous default geometry so solo agent captures
      # (before any human attaches) show plenty of output. tmux will resize to
      # the smallest attached client once you join, which is fine.
      tmux new-session -d -s "$session" -x 220 -y 50
      tmux set-option -t "$session" history-limit 50000 \; \
           set-option -t "$session" mouse on >/dev/null 2>&1 || true
      echo "started shared session '$session'"
    fi
    echo "you can join it with:  tmux attach -t $session"
    ;;

  send)
    need_tmux
    session="$DEFAULT_SESSION"
    # If two+ args and the first names an existing session, treat it as [name].
    if [ "${1:-}" ] && [ "$#" -ge 2 ] && has_session "$1"; then
      session="$1"; shift
    fi
    [ "$#" -ge 1 ] || die "send needs a command string"
    has_session "$session" || die "no session '$session' — run: shellshare start"
    # `--` stops option parsing; "$*" is sent literally, then a separate Enter.
    tmux send-keys -t "$session" -- "$*"
    tmux send-keys -t "$session" Enter
    echo "[sent to $session] $*"
    ;;

  key)
    need_tmux
    session="$DEFAULT_SESSION"
    if [ "${1:-}" ] && [ "$#" -ge 2 ] && has_session "$1"; then
      session="$1"; shift
    fi
    [ "$#" -ge 1 ] || die "key needs a key name (e.g. C-c, Up, Enter)"
    has_session "$session" || die "no session '$session' — run: shellshare start"
    tmux send-keys -t "$session" "$@"
    echo "[key -> $session] $*"
    ;;

  read|capture)
    need_tmux
    session="$DEFAULT_SESSION"
    if [ "${1:-}" ] && has_session "$1"; then
      session="$1"; shift
    fi
    has_session "$session" || die "no session '$session' — run: shellshare start"
    lines="${1:-}"
    if [ -n "$lines" ]; then
      # Show the last N lines including scrollback history.
      tmux capture-pane -p -t "$session" -S "-$lines"
    else
      tmux capture-pane -p -t "$session"
    fi
    ;;

  attach)
    need_tmux
    session="${1:-$DEFAULT_SESSION}"
    has_session "$session" || die "no session '$session' — run: shellshare start"
    echo "run this in your terminal to join the shared session:"
    echo
    echo "    tmux attach -t $session"
    echo
    echo "(detach without killing it with:  Ctrl-b then d)"
    ;;

  list|ls)
    need_tmux
    tmux list-sessions 2>/dev/null || echo "(no tmux sessions running)"
    ;;

  stop|kill)
    need_tmux
    session="${1:-$DEFAULT_SESSION}"
    has_session "$session" || die "no session '$session'"
    tmux kill-session -t "$session"
    echo "killed session '$session'"
    ;;

  version|--version|-v)
    echo "shellshare $SHELLSHARE_VERSION"
    ;;

  ""|help|-h|--help)
    sed -n '2,45p' "$0" | sed 's/^# \{0,1\}//'
    ;;

  *)
    die "unknown command '$cmd' — try: shellshare help"
    ;;
esac

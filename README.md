# claude-plugins

A small Claude Code plugin marketplace. Three plugins, all built for a real
annoyance rather than a demo.

```
/plugin marketplace add coreyms/claude-plugins
```

## Plugins

### [limit-guard](limit-guard/) - don't lose the night to a usage limit

Stops a session just *before* it burns through the 5-hour usage window, sleeps
until the window resets, then **wakes the same live session** and carries on.

No wrapper process, no `--resume`, no lost context. The conversation is still
there, mid-task, when it wakes.

```
/plugin install limit-guard@toolshed
```

The guard is blind until its status line is wired up - that is the only place
Claude Code exposes the usage numbers. Run this once:

```
/limit-guard:install
```

Then **restart Claude Code**, and check it with `/limit-guard:status`. The
restart is required twice over: `statusLine` is read from `settings.json` at
startup, and a plugin's hooks are registered at session start, so one installed
mid-session has neither live yet.

See [limit-guard/README.md](limit-guard/README.md) for how it works, the
configuration keys, and the one case it deliberately cannot cover (a limit hit
mid-turn).

### [auto-speak](auto-speak/) - hear the answer instead of watching for it

Reads each response aloud through the macOS built-in `say`. Fully local: no API
key, no network call, no per-word cost.

```
/plugin install auto-speak@toolshed
```

The interesting part is what it does *not* say. It goes quiet on its own
whenever your microphone is live, so a meeting never gets narrated at. When
several sessions finish at once they queue and take turns rather than talking
over each other, announcing themselves by session name so you know which one is
reporting. `/auto-speak:stop` cuts the current sentence and clears the backlog;
`/auto-speak:mute` holds the silence until you lift it.

Voice, rate, timbre and granularity are all configurable, with `/auto-speak:setup`
to walk through them.

See [auto-speak/README.md](auto-speak/README.md).

### [shellshare](shellshare/) - one terminal, both of you in it

Gives Claude and you the same live tmux session. Claude can drive interactive
programs it otherwise cannot touch - an SSH login, a REPL, a sudo prompt, a
menu-driven TUI, something long-running - while you watch every keystroke and
can take over any prompt yourself.

```
/plugin install shellshare@toolshed
```

Requires `tmux`. The bundled skill teaches Claude the send/read/key/attach
workflow and, importantly, when to stand back: password and 2FA prompts are
yours to type, in your own attached view.

See [shellshare/README.md](shellshare/README.md).

## Layout

Each plugin is a self-contained directory with its own `plugin.json`, hooks,
commands and docs, listed in [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json).
Hook commands resolve through `${CLAUDE_PLUGIN_ROOT}`, so a plugin works the
same whether it lives here or on its own.

## License

MIT - see [LICENSE](LICENSE).

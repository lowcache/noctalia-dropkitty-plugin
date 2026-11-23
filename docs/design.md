# dropkitty v1 design (2026-10-08)

## Scope

v1 has these parts:
- a standalone helper (ported from a working niri `quake.sh`)
- a bar widget
- settings
- bar-aware sizing
- a finished-command badge
- support for niri, Hyprland and sway

Deferred to later releases:
- named profiles
- follow-focus across monitors (kitty can't move a layer-shell surface between outputs, so it would have to respawn and lose the session)
- tmux/zellij support
- a Ghostty backend (`ghostty +toggle-quick-terminal` only arrives in Ghostty 1.4.0)

## Architecture

```
compositor keybind ─► bin/dropkitty ─► kitten @ (unix socket in $XDG_RUNTIME_DIR/dropkitty)
bar widget gesture ─►       │  ▲
                           │  └─ _settings  ◄── service.luau (onConfigChanged, bar poll)
                           └─ noctalia msg plugin lowcache/dropkitty:service all <event>
kitty watcher (bin/dropkitty-watcher.py) ─► dropkitty _event … ─► (same notify path)
service.luau ─► noctalia.state["dropkitty"] ─► widget.luau
```

- **The helper handles window commands; the watcher hides on focus loss.** Keybinds never go through Noctalia's IPC, so the terminal keeps working while the shell reloads. The helper notifies the plugin in the background with a 1 s timeout and ignores failures.
- **The helper is the only writer of its files.** The service passes settings in through `_settings`, and the helper validates every value and falls back to defaults for anything invalid. A `flock` serializes keybind repeats, clicks and watcher events. The lock file descriptor is closed before kitty and `noctalia` are spawned, because otherwise they inherit it and hold the lock.
- **Visibility is tracked by the helper.** `kitten @ ls` doesn't report whether an OS window is visible, so the helper records it. The watcher's `on_focus_change` reads the live `hide_on_focus_loss` setting and hides the panel in-process when enabled. It still reports focus to the helper: gaining focus means visible, and losing focus means hidden only when the current setting is on. This setting needs no restart.
- **The badge comes from the kitty watcher, not shell snippets.** It uses `on_cmd_startstop` with `exit_status`, fed by kitty's shell integration, so there's nothing to set up. This replaced the planned bash/zsh/fish snippets.
- **Widget gestures:** left click toggles, middle click flips position, right click opens settings. Vertical scroll accumulates until `update()`, which sends one `grow` or `shrink` helper command (5 percentage points per step, capped at 90 per update). The helper adjusts runtime `pct_h` or `pct_v`, clamps to 10–100%, and selects normal size. Percentages start from `normal_height` / `normal_width`; restart or a geometry-default change re-seeds live geometry. `[widget.actions] middle = "none"` frees the middle button for the callback.
- **Bars:** kitty's quick-access panel uses `--exclusive-zone=0 --override-exclusive-zone`, so the compositor already keeps it clear of Noctalia bars (verified on niri). The helper only subtracts reserved space on the size axis. The service works that space out from `getSetting("bar")` (thickness plus edge margins), and checks every 10 s because bar edits don't trigger `onConfigChanged`.

## Verified

- Offline checks (`make check` in `nix develop`): shellcheck, luau-analyze, 14 bats tests for the helper with fake kitty/compositor/noctalia binaries, and Luau specs for the widget (15 checks) and service (22 checks).
- Live on niri with kitty 0.49.1 and Noctalia 5.1.0:
  - launch and toggle
  - stays clear of the bars' reserved space
  - watcher events: `cmd-finished` with the exit code, and `exited`
  - the service's settings sync, including bar reserves read from the real config
  - IPC dispatch to the service
- Found live: if a command finishes within about 7 s of hiding the panel, kitty delays the watcher callback until about 7 s after the hide.

## 0.2.0: notifications, `run`, gestures, live focus-loss hide (2026-11-16)

- **Command timing lives in the watcher.** kitty's `on_cmd_startstop` gives a monotonic `time` and the `cmdline` on both edges; the watcher keeps start times per window and sends `_event cmd CODE SECS CMDLINE`. The helper turns that into one whitespace-free IPC token, `code,secs,uri(cmdline)` (jq `@uri`, capped at 200 bytes). The service still accepts a bare code from an older helper.
- **The service decides whether to notify** (`notify_after`, read when the event arrives, so it is live). Non-zero exits use `notifyError`. The service also publishes `cmd` and a formatted `duration` for the widget tooltip, so the formatting has one home.
- **`run` types at a prompt instead of exec'ing the command.** A command run as the tab's program would bypass aliases and history and never report through shell integration, so it would never badge or notify. The helper opens a tab (`kitten @ launch --type=tab`, which prints the window id), polls `kitten @ ls` for `at_prompt` for up to 3 s, then sends the line with `send-text --stdin` (sent as is, not escape-parsed). A cold start reuses the first window instead of leaving an empty tab. Multi-line input is refused.
- **Launcher provider `run` (`/dk`)** only calls the helper, so a launcher-started command and a keybind-started one take the same path.

## 0.2.1: Mango and Umbriel (2026-11-23)

- Each compositor still answers one question: the focused output's logical size. Mango: `mmsg get all-monitors`, the monitor with `active` (its selected monitor, where an output-less layer surface opens). Umbriel: `umbriel outputs --json`, the output with `focused`, `logical_size`. Both report layout coordinates, so no scale or transform maths.
- Mango support started as a contribution by tjswysqh-afk (closed PR #1); its `focusing-client` then `cursorpos` lookup was replaced because it fails on an empty tag and the cursor can sit on another monitor.
- Requested in noctalia-dev/community-plugins#1501 (Umbriel). Bats only; not run live.

"""bin/dropkitty-watcher.py with Popen stubbed: what each kitty callback sends the helper."""
import importlib.util
import os
import sys
import types
import tempfile
from pathlib import Path
from unittest.mock import patch

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("watcher", os.path.join(ROOT, "bin", "dropkitty-watcher.py"))
watcher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watcher)

sent = []
watcher.subprocess.Popen = lambda argv, **_: sent.append(argv[2:])  # drop helper path and "_event"


def win(wid):
    return types.SimpleNamespace(id=wid)


def startstop(wid, start, t, cmdline="", status=0):
    watcher.on_cmd_startstop(None, win(wid), {"is_start": start, "time": t, "cmdline": cmdline, "exit_status": status})


failures = 0


def expect(label, got, want):
    global failures
    if got != want:
        failures += 1
        print(f"FAIL {label}\n  got : {got}\n  want: {want}")
    else:
        print(f"ok   {label}")


startstop(1, True, 100.0, "make -j 8")
expect("start sends nothing", sent, [])
startstop(1, False, 112.7, "make -j 8", 2)
expect("end sends code, whole seconds and command", sent.pop(), ["cmd", "2", "12", "make -j 8"])

startstop(1, True, 200.0, "sleep 30")
startstop(2, True, 205.0, "ls")
startstop(2, False, 206.0, "ls", 0)
expect("windows are timed separately", sent.pop(), ["cmd", "0", "1", "ls"])
startstop(1, False, 230.0, "sleep 30", 0)
expect("other window keeps its start", sent.pop(), ["cmd", "0", "30", "sleep 30"])

startstop(3, False, 50.0, "", 1)
expect("end without a start reports zero seconds", sent.pop(), ["cmd", "1", "0", ""])

with tempfile.TemporaryDirectory() as state_home, patch.dict(os.environ, {"XDG_STATE_HOME": state_home}):
    settings = Path(state_home) / "dropkitty" / "settings"
    settings.parent.mkdir()
    calls = []
    boss = types.SimpleNamespace(call_remote_control=lambda window, args: calls.append((window, args)))
    window = win(1)
    settings.write_text("opacity=0.9\nhide_on_focus_loss=yes\n")
    watcher.on_focus_change(boss, window, {"focused": False})
    expect("enabled focus loss hides in-process", calls, [(window, ("resize-os-window", "--action=hide"))])
    expect("focus loss still reports to helper", sent.pop(), ["focus", "0"])
    calls.clear()
    watcher.on_focus_change(boss, window, {"focused": True})
    expect("focus gain does not hide", calls, [])
    expect("focus gain still reports to helper", sent.pop(), ["focus", "1"])
    settings.write_text("hide_on_focus_loss=no\n")
    watcher.on_focus_change(boss, window, {"focused": False})
    expect("disabled focus loss does not hide", calls, [])
    expect("disabled focus loss still reports", sent.pop(), ["focus", "0"])
    settings.unlink()
    watcher.on_focus_change(boss, window, {"focused": False})
    expect("missing settings does not hide", calls, [])
    expect("missing settings still reports", sent.pop(), ["focus", "0"])
    settings.write_text("hide_on_focus_loss=yes\n")

    def raising_control(window, args):
        calls.append((window, args))
        raise RuntimeError("remote control failed")

    boss.call_remote_control = raising_control
    try:
        watcher.on_focus_change(boss, window, {"focused": False})
    except Exception as error:
        expect("remote control exception does not propagate", str(error), None)
    expect("raising remote control was attempted", calls, [(window, ("resize-os-window", "--action=hide"))])
    expect("remote control failure still reports", sent.pop(), ["focus", "0"])

sys.exit(1 if failures else 0)

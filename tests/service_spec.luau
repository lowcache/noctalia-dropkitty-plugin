-- service.luau: settings mirroring, bar reserves, IPC -> published state.
-- tests/service_fixture.luau seeds __config/__settings before the entry runs.

local function last_settings_argv()
  for i = #__runs, 1, -1 do
    if __runs[i].cmd[2] == "_settings" then return __runs[i].cmd end
  end
  return {}
end

local argv = last_settings_argv()
expect("startup syncs settings", argv[1], "/plug/bin/dropkitty")
expect("bottom bar reserved", argv_has(argv, "reserve_bottom=51"), true)
expect("side bar reserved with margins", argv_has(argv, "reserve_right=66"), true)
expect("disabled bar ignored", argv_has(argv, "reserve_top=0"), true)
expect("order array ignored", argv_has(argv, "reserve_left=0"), true)
expect("bool maps to yes/no", argv_has(argv, "hide_on_focus_loss=yes"), true)
expect("kitty_conf expanded", argv_has(argv, "kitty_conf=/home/u/qa.conf"), true)
expect("opacity formatted", argv_has(argv, "opacity=0.75"), true)
expect("bar poll armed", __interval, 10000)

-- status seeds state
local status
for _, r in ipairs(__runs) do
  if r.cmd[2] == "status" then status = r end
end
status.cb({ exitCode = 0, stdout = "alive=1 visible=1\n", stderr = "" })
expect("status alive", __state.dropkitty.alive, true)
expect("status open", __state.dropkitty.open, true)

onIpc("hidden", "")
expect("hidden", __state.dropkitty.open, false)
onIpc("cmd-finished", "3")
expect("badge set", __state.dropkitty.badge, 3)
onIpc("shown", "")
expect("show clears badge", __state.dropkitty.badge, nil)
onIpc("exited", "")
expect("exited not alive", __state.dropkitty.alive, false)
-- kitty can report the shell's `exit` command after the last window closed.
onIpc("cmd-finished", "0")
expect("no badge once exited", __state.dropkitty.badge, nil)
-- cmd-finished carries code,seconds,URI-encoded command line; long runs notify.
onIpc("shown", "")
onIpc("hidden", "")
onIpc("cmd-finished", "2,75,make%20-j%208%2C%20now")
expect("badge from csv payload", __state.dropkitty.badge, 2)
expect("command decoded", __state.dropkitty.cmd, "make -j 8, now")
expect("duration formatted", __state.dropkitty.duration, "1m 15s")
expect("failed long run notifies as error", #__errors, 1)
expect("notification names the command", has(__errors[1].body, "cmd=make -j 8, now"), true)
expect("notification carries code", has(__errors[1].body, "code=2"), true)
onIpc("cmd-finished", "0,12,ls")
expect("successful long run notifies", #__notes, 1)
expect("seconds under a minute", __state.dropkitty.duration, "12s")
onIpc("cmd-finished", "0,9,ls")
expect("short run does not notify", #__notes, 1)
onIpc("cmd-finished", "0,7322,")
expect("hours", __state.dropkitty.duration, "2h 2m")
expect("unnamed command notifies with the generic text", has(__notes[2].body, "notify.finished_unnamed"), true)
__config.notify_after = 0
onIpc("cmd-finished", "0,600,sleep%20600")
expect("notify_after 0 turns notifications off", #__notes, 2)
__config.notify_after = nil
onIpc("cmd-finished", "4")
expect("bare code from an older helper", __state.dropkitty.badge, 4)
expect("bare code has no command", __state.dropkitty.cmd, nil)
expect("bare code does not notify", #__notes + #__errors, 3)
onIpc("cmd-finished", "0,30," .. string.rep("x", 200))
expect("long command shortened", #__state.dropkitty.cmd <= 83, true)
onIpc("cmd-finished", "0,0,a%0Ab")
expect("whitespace collapsed", __state.dropkitty.cmd, "a b")
onIpc("shown", "")
expect("show clears command", __state.dropkitty.cmd, nil)
onIpc("exited", "")

onIpc("bogus", "")
expect("unknown event ignored", __state.dropkitty.alive, false)

-- helper failure surfaces as error, success clears it
local sync = __runs[1] -- the startup _settings call
sync.cb({ exitCode = 2, stdout = "", stderr = "dropkitty: unsupported compositor\n" })
expect("helper error published", __state.dropkitty.error, "dropkitty: unsupported compositor")
sync.cb({ exitCode = 0, stdout = "", stderr = "" })
expect("error cleared", __state.dropkitty.error, nil)

-- bar edits resync only when reserves change
local n = #__runs
update()
expect("unchanged reserves: no resync", #__runs, n)
__settings.bar.bottom.thickness = 60
update()
expect("changed reserves: resync", #__runs, n + 1)
expect("new reserve sent", argv_has(last_settings_argv(), "reserve_bottom=60"), true)

-- bar_aware off zeroes reserves
__config.bar_aware = false
onConfigChanged()
expect("bar_aware off", argv_has(last_settings_argv(), "reserve_bottom=0"), true)

finish()

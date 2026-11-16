-- widget.luau: state -> glyph colour/tooltip, clicks -> helper/settings.

expect("initial glyph", __glyph, "terminal-2")
expect("not running is muted", __color, "on_surface_variant")
expect("not running tooltip", __tip, "widget.stopped")

noctalia.state.set("dropkitty", { alive = true, open = true })
expect("open is primary", __color, "primary")

noctalia.state.set("dropkitty", { alive = true, open = false })
expect("hidden is default", __color, "on_surface")
expect("hidden tooltip", __tip, "widget.hidden")

noctalia.state.set("dropkitty", { alive = true, open = false, badge = 0 })
expect("success badge", __color, "tertiary")
expect("badge tooltip carries code", __tip, "widget.finished code=0")

noctalia.state.set("dropkitty", { alive = true, open = false, badge = 2 })
expect("failure badge", __color, "error")

noctalia.state.set("dropkitty", { alive = true, open = false, badge = 2, cmd = "make test", duration = "1m 15s" })
expect("named badge tooltip", has(__tip, "widget.finished_cmd"), true)
expect("tooltip names the command", has(__tip, "cmd=make test"), true)
expect("tooltip carries the duration", has(__tip, "duration=1m 15s"), true)

noctalia.state.set("dropkitty", { alive = false, error = "boom" })
expect("error wins", __color, "error")
expect("error tooltip", __tip, "widget.error message=boom")

onClick()
local run = __runs[#__runs]
expect("click runs helper argv", run.cmd[1], "/plug/bin/dropkitty")
expect("click toggles", run.cmd[2], "toggle")
expect("click outlives a cold launch", run.timeout ~= nil and run.timeout >= 10000, true)
run.cb({ exitCode = 0, stdout = "", stderr = "" })
expect("success is silent", #__errors, 0)
run.cb({ exitCode = 2, stdout = "", stderr = "dropkitty: kitten not found (install kitty >= 0.42)\n" })
expect("failure is reported", #__errors, 1)
expect("failure shows helper stderr", __errors[1].body, "dropkitty: kitten not found (install kitty >= 0.42)")
run.cb({ exitCode = -1, timedOut = true, stdout = "", stderr = "" })
expect("timeout is reported", __errors[2] and __errors[2].body, "widget.launch_failed")

onRightClick()
expect("right click opens settings", __opened_settings, true)

local count = #__runs
onScroll("vertical", -1, true)
onScroll("vertical", -2, false)
onScroll("vertical", 1, false)
expect("scroll only accumulates", #__runs, count)
update()
expect("update launches one resize", #__runs, count + 1)
local scrollRun = __runs[#__runs]
expect("scroll uses helper", scrollRun.cmd[1], "/plug/bin/dropkitty")
expect("scroll up grows", scrollRun.cmd[2], "grow")
expect("scroll sums steps", scrollRun.cmd[3], "10")
expect("scroll reuses click timeout", scrollRun.timeout, run.timeout)
update()
expect("next update has no resize", #__runs, count + 1)
onScroll("horizontal", -4, true)
update()
expect("horizontal scroll ignored", #__runs, count + 1)
onScroll("vertical", 20, true)
update()
expect("scroll down shrinks", __runs[#__runs].cmd[2], "shrink")
expect("scroll percentage capped", __runs[#__runs].cmd[3], "90")
count = #__runs
onScroll("vertical", -1, true)
onScroll("vertical", 1, false)
update()
expect("opposing steps cancel", #__runs, count)
scrollRun.cb({ exitCode = 2, stderr = "resize failed\n" })
expect("scroll failure reported", __errors[#__errors].body, "resize failed")

onMiddleClick()
local middleRun = __runs[#__runs]
expect("middle click uses helper", middleRun.cmd[1], "/plug/bin/dropkitty")
expect("middle click flips position", middleRun.cmd[2], "position")
expect("middle click reuses timeout", middleRun.timeout, run.timeout)
middleRun.cb({ exitCode = 2, stderr = "position failed\n" })
expect("middle click failure reported", __errors[#__errors].body, "position failed")

local runAsync = noctalia.runAsync
noctalia.runAsync = function() return false end
onMiddleClick()
expect("middle click spawn failure", __errors[#__errors].body, "widget.launch_failed")
onScroll("vertical", -1, true)
update()
expect("scroll spawn failure", __errors[#__errors].body, "widget.launch_failed")
noctalia.runAsync = runAsync
count = #__runs
update()
expect("failed scroll is cleared", #__runs, count)

finish()

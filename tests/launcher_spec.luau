-- launcher.luau: /dk with no text toggles, /dk <cmd> runs it through the helper.

onQuery("")
local last = __results[#__results]
expect("empty query echoed", last.query, "")
expect("empty query offers toggle", last.results[1].id, "toggle")

onQuery("  htop -d 5  ")
last = __results[#__results]
expect("query echoed verbatim", last.query, "  htop -d 5  ")
expect("command row id", last.results[1].id, "run:htop -d 5")
expect("command shown as subtitle", last.results[1].subtitle, "htop -d 5")

onActivate("run:htop -d 5")
local run = __runs[#__runs]
expect("run argv helper", run.cmd[1], "/plug/bin/dropkitty")
expect("run argv command", run.cmd[2], "run")
expect("command is one argument", run.cmd[3], "htop -d 5")
expect("run outlives a cold launch", run.timeout ~= nil and run.timeout >= 10000, true)
run.cb({ exitCode = 2, stdout = "", stderr = "dropkitty: unsupported compositor\n" })
expect("failure shows helper stderr", __errors[1] and __errors[1].body, "dropkitty: unsupported compositor")

onActivate("toggle")
expect("toggle row toggles", __runs[#__runs].cmd[2], "toggle")

local n = #__runs
onActivate("bogus")
expect("unknown id ignored", #__runs, n)

finish()

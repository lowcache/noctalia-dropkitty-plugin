#!/usr/bin/env bats
# bin/dropkitty against fake kitten/compositor/noctalia binaries; no kitty or shell needed.

setup() {
    ROOT=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run"
    mkdir -p "$XDG_RUNTIME_DIR"
    export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
    LOG="$BATS_TEST_TMPDIR/log"; export LOG
    : >"$LOG"
    FAKES="$BATS_TEST_TMPDIR/fakes"; mkdir -p "$FAKES"
    export PATH="$FAKES:$PATH"
    unset NIRI_SOCKET HYPRLAND_INSTANCE_SIGNATURE SWAYSOCK MANGO_INSTANCE_SIGNATURE UMBRIEL_SOCKET
    export NIRI_SOCKET=fake
    OUT_W=1920 OUT_H=1200; export OUT_W OUT_H

    # kitten: launch creates a live socket named after a real pid; @ calls are logged.
    # Like kitty: a still-running instance swallows a new launch, and SIGTERM exits slowly.
    cat >"$FAKES/kitten" <<'EOF'
#!/usr/bin/env bash
echo "kitten $*" >>"$LOG"
if [ "$1" = quick-access-terminal ]; then
    for a in "$@"; do case $a in kitty_override=listen_on=unix:*) base=${a#kitty_override=listen_on=unix:} ;; esac; done
    old=$(cat "$LOG.instance" 2>/dev/null) && kill -0 "$old" 2>/dev/null && exit 0
    ( trap 'sleep 0.3; kill $s; exit 0' TERM; sleep 300 & s=$!; wait ) & pid=$!
    echo "$pid" >"$LOG.instance"
    : >"$base-$pid"
fi
# Remote control: launch prints the new window id; ls reports at_prompt once $PROMPT_AFTER
# ls calls have passed; send-text logs what it would type (\r shown as ^).
if [ "$1" = @ ]; then
    case $4 in
        launch) echo 7 ;;
        ls)
            n=$(( $(cat "$LOG.ls" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$LOG.ls"
            p=false; (( n > ${PROMPT_AFTER:-0} )) && p=true
            printf '[{"id":1,"tabs":[{"id":1,"windows":[{"id":1,"at_prompt":%s}]}]}]\n' "$p" ;;
        send-text) echo "typed: $(tr '\r' '^')" >>"$LOG" ;;
    esac
fi
EOF
    cat >"$FAKES/setsid" <<'EOF'
#!/usr/bin/env bash
[ "$1" = -f ] && shift
"$@"
EOF
    cat >"$FAKES/noctalia" <<'EOF'
#!/usr/bin/env bash
echo "noctalia $*" >>"$LOG"
EOF
    cat >"$FAKES/niri" <<'EOF'
#!/usr/bin/env bash
printf '{"name":"eDP-1","logical":{"width":%s,"height":%s}}\n' "$OUT_W" "$OUT_H"
EOF
    cat >"$FAKES/hyprctl" <<'EOF'
#!/usr/bin/env bash
printf '[{"focused":false,"width":1,"height":1,"scale":1,"transform":0},{"focused":true,"width":2400,"height":3840,"scale":2,"transform":1}]\n'
EOF
    cat >"$FAKES/swaymsg" <<'EOF'
#!/usr/bin/env bash
printf '[{"focused":true,"rect":{"width":1280,"height":800}}]\n'
EOF
    cat >"$FAKES/mmsg" <<'EOF'
#!/usr/bin/env bash
[ "$*" = "get all-monitors" ] || exit 1
printf '{"monitors":[{"name":"DP-1","active":false,"width":1,"height":1},{"name":"DP-2","active":true,"width":1440,"height":900}]}\n'
EOF
    cat >"$FAKES/umbriel" <<'EOF'
#!/usr/bin/env bash
[ "$*" = "outputs --json" ] || exit 1
printf '[{"name":"DP-1","focused":false,"logical_size":{"width":1,"height":1}},{"name":"DP-2","focused":true,"logical_size":{"width":1600,"height":1000}}]\n'
EOF
    chmod +x "$FAKES"/*
    DK="$ROOT/bin/dropkitty"
}

teardown() {
    pkill -f "sleep 300" -P $$ 2>/dev/null || true
    for s in "$XDG_RUNTIME_DIR"/dropkitty/kitty-*; do [ -e "$s" ] && kill "${s##*-}" 2>/dev/null; done
    true
}

# notify() is fire-and-forget; give the background noctalia call a moment to land.
wait_log() { for _ in $(seq 1 30); do grep -q -- "$1" "$LOG" && return 0; sleep 0.05; done; echo "missing in log: $1"; cat "$LOG"; return 1; }
state() { sed -n "s/^$1=//p" "$XDG_RUNTIME_DIR/dropkitty/state"; }

@test "cold toggle launches the kitten with plugin overrides and reports shown" {
    run "$DK" toggle
    [ "$status" -eq 0 ]
    grep -q -- "--instance-group dropkitty" "$LOG"
    grep -q -- "-o focus_policy=on-demand" "$LOG"
    run grep -q -- "hide_on_focus_loss=" "$LOG"
    [ "$status" -eq 1 ]
    grep -q -- "-o kitty_override=watcher=$ROOT/bin/dropkitty-watcher.py" "$LOG"
    grep -q -- "-o edge=top -o lines=480px" "$LOG"
    [ "$(state visible)" = 1 ]
    wait_log "noctalia msg plugin lowcache/dropkitty:service all shown"
}

@test "warm toggle flips visibility through remote control" {
    "$DK" toggle
    run "$DK" toggle
    [ "$status" -eq 0 ]
    grep -q "resize-os-window --action=toggle-visibility" "$LOG"
    [ "$(state visible)" = 0 ]
    wait_log "all hidden"
}

@test "bar reserves are subtracted on the size axis only" {
    "$DK" _settings reserve_bottom=51 reserve_right=60
    "$DK" show
    grep -q -- "-o lines=459px" "$LOG"   # (1200-51)*40%
    "$DK" full
    grep -q -- "edge=top lines=1149px" "$LOG"
    "$DK" portrait
    grep -q -- "edge=right columns=1860px" "$LOG"  # full: 1920-60
    "$DK" normal
    grep -q -- "edge=right columns=930px" "$LOG"
}

@test "position flips the side for the current orientation" {
    "$DK" show
    "$DK" position
    [ "$(state pos_h)" = bottom ]
    "$DK" orientation
    "$DK" position
    [ "$(state pos_v)" = left ]
    [ "$(state pos_h)" = bottom ]
}

@test "_settings drops unknown keys and invalid values fall back to defaults" {
    "$DK" _settings orientation=sideways normal_height=500 evil=1
    ! grep -q evil "$XDG_STATE_HOME/dropkitty/settings"
    "$DK" show
    grep -q -- "-o edge=top -o lines=480px" "$LOG"
}

@test "_settings re-seeds geometry only when its defaults change" {
    "$DK" show
    "$DK" bottom
    "$DK" _settings opacity=0.5
    [ "$(state pos_h)" = bottom ]
    "$DK" _settings opacity=0.5 orientation=portrait edge_v=left
    [ "$(state orient)" = portrait ]
    [ "$(state pos_v)" = left ]
    [ "$(state pos_h)" = top ]
}

@test "settings survive a fresh runtime dir, as after a reboot" {
    "$DK" _settings normal_height=70
    rm -rf "$XDG_RUNTIME_DIR/dropkitty"
    "$DK" show
    grep -q -- "-o lines=840px" "$LOG"
}

@test "settings default to ~/.local/state without XDG_STATE_HOME" {
    unset XDG_STATE_HOME
    export HOME="$BATS_TEST_TMPDIR/home"
    "$DK" _settings normal_height=70
    grep -qx normal_height=70 "$HOME/.local/state/dropkitty/settings"
}

@test "finished command badges only while hidden" {
    "$DK" show
    "$DK" _event cmd 1
    sleep 0.3
    ! grep -q "cmd-finished" "$LOG"
    "$DK" hide
    "$DK" _event cmd 3
    wait_log "all cmd-finished 3"
}

@test "finished command carries its duration and URI-encoded command line" {
    "$DK" show
    "$DK" hide
    "$DK" _event cmd 3 42 "make -j 8, now"
    wait_log "all cmd-finished 3,42,make%20-j%208%2C%20now"
}

@test "finished command from an older watcher still reports" {
    "$DK" show
    "$DK" hide
    "$DK" _event cmd x
    wait_log "all cmd-finished 0,0,$"
}

@test "run opens a tab and types the command at its prompt" {
    "$DK" show
    run "$DK" run make test
    [ "$status" -eq 0 ]
    grep -q -- "launch --type=tab --tab-title make test" "$LOG"
    grep -q -- "send-text --match id:7 --stdin" "$LOG"
    grep -qx -- "typed: make test^" "$LOG"
}

@test "run on a stopped terminal uses its first window instead of a new tab" {
    run "$DK" run htop
    [ "$status" -eq 0 ]
    grep -q -- "quick-access-terminal" "$LOG"
    ! grep -q -- "launch --type=tab" "$LOG"
    grep -q -- "send-text --match id:1 --stdin" "$LOG"
    [ "$(state visible)" = 1 ]
}

@test "run shows a hidden terminal" {
    "$DK" show
    "$DK" hide
    "$DK" run ls
    [ "$(state visible)" = 1 ]
    grep -q -- "resize-os-window --action=show" "$LOG"
}

@test "run waits for the shell prompt before typing" {
    "$DK" show
    PROMPT_AFTER=3 "$DK" run ls
    [ "$(cat "$LOG.ls")" -ge 4 ]
    grep -qx -- "typed: ls^" "$LOG"
}

@test "run refuses an empty or multi-line command" {
    run "$DK" run
    [ "$status" -eq 2 ]
    run "$DK" run "$(printf 'ls\nrm -rf x')"
    [ "$status" -eq 2 ]
    ! grep -q "typed:" "$LOG"
}

@test "state written by 0.1.0 (no live percentages) falls back to settings" {
    "$DK" show
    sed -i '/^pct_/d' "$XDG_RUNTIME_DIR/dropkitty/state"
    run "$DK" position
    [ "$status" -eq 0 ]
    grep -q -- "edge=bottom lines=480px" "$LOG"
    "$DK" grow
    grep -q -- "edge=bottom lines=540px" "$LOG"
}

@test "focus loss uses the current setting without restarting kitty" {
    "$DK" show
    pid=$(cat "$LOG.instance")
    "$DK" _event focus 0
    [ "$(state visible)" = 1 ]
    "$DK" _settings hide_on_focus_loss=yes
    "$DK" _event focus 0
    [ "$(state visible)" = 0 ]
    "$DK" _event focus 1
    [ "$(state visible)" = 1 ]
    "$DK" _settings hide_on_focus_loss=no
    "$DK" _event focus 0
    [ "$(state visible)" = 1 ]
    [ "$(cat "$LOG.instance")" = "$pid" ]
    [ "$(grep -c 'kitten quick-access-terminal' "$LOG")" -eq 1 ]
    run grep -q -- "hide_on_focus_loss=" "$LOG"
    [ "$status" -eq 1 ]
}

@test "stale sockets are discarded" {
    mkdir -p "$XDG_RUNTIME_DIR/dropkitty"
    : >"$XDG_RUNTIME_DIR/dropkitty/kitty-999999"
    run "$DK" status
    [ "$output" = "alive=0 visible=0" ]
    [ ! -e "$XDG_RUNTIME_DIR/dropkitty/kitty-999999" ]
}

@test "exit event marks it gone" {
    "$DK" show
    "$DK" _event exit
    [ "$(state visible)" = 0 ]
    wait_log "all exited"
}

@test "restart waits for the old kitty to exit" {
    "$DK" show
    "$DK" restart
    run "$DK" status
    [ "$output" = "alive=1 visible=1" ]
}

@test "events from a replaced kitty are ignored" {
    "$DK" show
    old=$(cat "$LOG.instance")
    "$DK" restart
    DROPKITTY_PID=$old "$DK" _event exit
    [ "$(state visible)" = 1 ]
    DROPKITTY_PID=$(cat "$LOG.instance") "$DK" _event exit
    [ "$(state visible)" = 0 ]
}

@test "hyprland output size is logical and rotation-aware" {
    unset NIRI_SOCKET; export HYPRLAND_INSTANCE_SIGNATURE=x
    "$DK" show
    grep -q -- "-o lines=480px" "$LOG"  # 2400x3840 @2x rotated -> 1920x1200; 40% of 1200
}

@test "sway output size comes from the focused rect" {
    unset NIRI_SOCKET; export SWAYSOCK=x
    "$DK" show
    grep -q -- "-o lines=320px" "$LOG"
}

@test "mango output size comes from the active monitor" {
    unset NIRI_SOCKET; export MANGO_INSTANCE_SIGNATURE=x
    "$DK" show
    grep -q -- "-o lines=360px" "$LOG"
}

@test "umbriel output size comes from the focused output" {
    unset NIRI_SOCKET; export UMBRIEL_SOCKET=x
    "$DK" show
    grep -q -- "-o lines=400px" "$LOG"
}

@test "unsupported compositor fails loudly" {
    unset NIRI_SOCKET
    run "$DK" show
    [ "$status" -eq 2 ]
    [[ "$output" == *"unsupported compositor (need niri, Hyprland, sway, Mango or Umbriel)"* ]]
}

@test "hide and status are safe when nothing is running" {
    run "$DK" hide
    [ "$status" -eq 0 ]
    run "$DK" status
    [ "$output" = "alive=0 visible=0" ]
}

@test "a socket whose pid now belongs to another process is stale" {
    mkdir -p "$XDG_RUNTIME_DIR/dropkitty"
    sleep 300 & other=$!
    : >"$XDG_RUNTIME_DIR/dropkitty/kitty-$other"
    run "$DK" status
    [ "$output" = "alive=0 visible=0" ]
    run "$DK" restart
    [ "$status" -eq 0 ]
    kill -0 "$other" # restart must not kill a process that is not ours
    kill "$other"
}

@test "grow and shrink resize only the current orientation" {
    "$DK" grow
    [ "$(state pct_h)" = 45 ]
    grep -q -- "edge=top lines=540px" "$LOG"
    "$DK" shrink 10
    [ "$(state pct_h)" = 35 ]
    grep -q -- "edge=top lines=420px" "$LOG"
    "$DK" portrait
    "$DK" grow 10
    [ "$(state pct_v)" = 60 ]
    [ "$(state pct_h)" = 35 ]
    grep -q -- "edge=right columns=1152px" "$LOG"
    "$DK" shrink
    [ "$(state pct_v)" = 55 ]
    grep -q -- "edge=right columns=1056px" "$LOG"
}

@test "grow and shrink clamp percentages to 100 and 10" {
    "$DK" grow 90
    [ "$(state pct_h)" = 100 ]
    grep -q -- "edge=top lines=1200px" "$LOG"
    "$DK" shrink 90
    "$DK" shrink
    [ "$(state pct_h)" = 10 ]
    grep -q -- "edge=top lines=120px" "$LOG"
    "$DK" portrait
    "$DK" grow 90
    [ "$(state pct_v)" = 100 ]
    grep -q -- "edge=right columns=1920px" "$LOG"
    "$DK" shrink 90
    "$DK" shrink
    [ "$(state pct_v)" = 10 ]
    grep -q -- "edge=right columns=192px" "$LOG"
}

@test "grow resets full size to normal and shows a hidden terminal" {
    "$DK" full
    "$DK" hide
    "$DK" grow
    [ "$(state size)" = normal ]
    [ "$(state visible)" = 1 ]
    grep -q -- "edge=top lines=540px" "$LOG"
}

@test "grow and shrink reject invalid percentages before launching" {
    for cmd in grow shrink; do
        for pct in 0 91 -1 1.5 abc '' 999999999999999999999999; do
            run "$DK" "$cmd" "$pct"
            [ "$status" -eq 2 ]
            [[ "$output" == *"usage: dropkitty"* ]]
        done
        run "$DK" "$cmd" 5 extra
        [ "$status" -eq 2 ]
    done
    [ ! -s "$LOG" ]
}

@test "percentage settings changes re-seed live geometry" {
    "$DK" grow
    "$DK" _settings opacity=0.5
    [ "$(state pct_h)" = 45 ]
    "$DK" _settings opacity=0.5 normal_height=60
    [ "$(state pct_h)" = 60 ]
    grep -q -- "edge=top lines=720px" "$LOG"
    "$DK" portrait
    "$DK" shrink
    "$DK" _settings opacity=0.5 normal_height=60 normal_width=70
    [ "$(state pct_v)" = 70 ]
}

@test "kitty restart re-seeds live percentages" {
    "$DK" grow
    "$DK" restart
    [ "$(state pct_h)" = 40 ]
    [ "$(state pct_v)" = 50 ]
}

@test "usage lists the run and resize commands" {
    run "$DK" help
    [ "$status" -eq 2 ]
    [[ "$output" == *"run CMD..."* ]]
    [[ "$output" == *"grow [PCT] | shrink [PCT]"* ]]
}

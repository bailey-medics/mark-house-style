#!/usr/bin/env bats
# Tests for remote-desktop, the switch between Chrome Remote Desktop and RDP.
#
# systemctl, systemd-run, pkill, pgrep, runuser, id, sleep and getent are stubs on PATH that record
# each call, so nothing here touches the real services or desktops. getent
# gives the account "dev" a home in the test's own folder. pgrep finds no
# desktop and runuser reads no idle time until use_desktop sets them up.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../remote-desktop"
    STUBS="${BATS_TEST_TMPDIR}/stubs"
    export CALLS="${BATS_TEST_TMPDIR}/calls"
    export FAKE_UID=0
    export SUDO_USER=dev

    mkdir -p "$STUBS"
    : > "$CALLS"

    for tool in systemctl systemd-run pkill pgrep runuser sleep; do
        printf '#!/bin/sh\necho "%s $*" >> "$CALLS"\n' "$tool" > "${STUBS}/${tool}"
    done

    export FAKE_HOME="${BATS_TEST_TMPDIR}/home"
    mkdir -p "${FAKE_HOME}/.config/remote-desktop"
    printf '#!/bin/sh\necho "dev:x:1000:1000::${FAKE_HOME}:/bin/bash"\n' > "${STUBS}/getent"

    # id -u gives the fake uid; id <name> knows only the account "dev".
    cat > "${STUBS}/id" <<'STUB'
#!/bin/sh
if [ "$1" = "-u" ]; then echo "$FAKE_UID"; exit 0; fi
[ "$1" = "dev" ]
STUB
    chmod +x "${STUBS}"/*

    export PATH="${STUBS}:${PATH}"
}

# Fails the test if any recorded call matches. A bare `! grep` would not:
# bats only fails on a negated command when it is the test's last line.
no_call() {
    local pattern="$1"

    ! grep -qE -- "$pattern" "$CALLS"
}

# Gives the account a Chrome Remote Desktop display, last used the given
# number of milliseconds ago. Any other text stands in for a reading that
# went wrong.
use_desktop() {
    export FAKE_IDLE_MS="$1"

    cat > "${STUBS}/pgrep" <<'STUB'
#!/bin/sh
echo "pgrep $*" >> "$CALLS"
case "$*" in
    *chrome_remote_desktop*) echo "4242 /usr/lib/xorg/Xorg :20 -auth /home/dev/.Xauthority -config /tmp/chrome_remote_desktop_x/none" ;;
esac
STUB
    cat > "${STUBS}/runuser" <<'STUB'
#!/bin/sh
echo "runuser $*" >> "$CALLS"
echo "$FAKE_IDLE_MS"
STUB
}

@test "an unknown mode prints the usage and changes nothing" {
    run "$SCRIPT" linux

    [ "$status" -eq 2 ]
    [[ "$output" == *"usage: remote-desktop google|windows|off|kill|status"* ]]
    [ ! -s "$CALLS" ]
}

@test "without root it asks for sudo and changes nothing" {
    FAKE_UID=1000 run "$SCRIPT" google

    [ "$status" -eq 1 ]
    [[ "$output" == *"Run with sudo: sudo remote-desktop google"* ]]
    [ ! -s "$CALLS" ]
}

@test "run as root directly, with no calling account, it refuses" {
    SUDO_USER= run "$SCRIPT" windows

    [ "$status" -eq 1 ]
    [[ "$output" == *"from your own account"* ]]
    [ ! -s "$CALLS" ]
}

@test "a calling account name that is not a plain user name is refused" {
    SUDO_USER='dev;reboot' run "$SCRIPT" google

    [ "$status" -eq 1 ]
    no_call "systemctl enable"
}

@test "google stops the tunnel, ends the RDP desktop, then starts Chrome Remote Desktop" {
    run "$SCRIPT" google

    [ "$status" -eq 0 ]
    grep -q "^systemctl --user -M dev@ stop devtunnel-desktop.service$" "$CALLS"
    grep -q "^pkill -u dev -f ^/usr/lib/xorg/Xorg :1\[0-9\] .*xrdp/xorg" "$CALLS"
    grep -q "^systemctl start chrome-remote-desktop@dev$" "$CALLS"
    [ "$(grep -n pkill "$CALLS" | cut -d: -f1)" -lt "$(grep -n 'start chrome-remote-desktop' "$CALLS" | cut -d: -f1)" ]
}

@test "windows stops Chrome Remote Desktop and starts RDP and the tunnel host" {
    run "$SCRIPT" windows

    [ "$status" -eq 0 ]
    grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
    grep -q "^systemctl start xrdp-sesman xrdp$" "$CALLS"
    grep -q "^systemctl --user -M dev@ start devtunnel-desktop.service$" "$CALLS"
    no_call "^pkill"
}

@test "off stops the tunnel and Chrome Remote Desktop, and leaves the RDP desktop" {
    run "$SCRIPT" off

    [ "$status" -eq 0 ]
    grep -q "^systemctl --user -M dev@ stop devtunnel-desktop.service$" "$CALLS"
    grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
    no_call "^pkill"
    no_call " start "
}

@test "no mode makes anything start at boot" {
    for mode in google windows off kill status; do
        run "$SCRIPT" "$mode"
        [ "$status" -eq 0 ]
    done

    no_call "(^| )enable( |$)"
}

@test "status only reads" {
    run "$SCRIPT" status

    [ "$status" -eq 0 ]
    [[ "$output" == *"Chrome Remote Desktop :"* ]]
    [[ "$output" == *"Dev tunnel host       :"* ]]
    no_call "enable --now|disable --now| start |^pkill"
}

@test "windows prints the Mac's connect command with the tunnel's name" {
    echo "DEVTUNNEL_NAME=my-tunnel.1" > "${FAKE_HOME}/.config/remote-desktop/config"

    run "$SCRIPT" windows

    [ "$status" -eq 0 ]
    [[ "$output" == *"~/bin/devtunnel connect my-tunnel.1"* ]]
}

@test "a tunnel name that is not plain is never printed" {
    echo 'DEVTUNNEL_NAME=x; rm -rf ~' > "${FAKE_HOME}/.config/remote-desktop/config"

    run "$SCRIPT" windows

    [ "$status" -eq 0 ]
    [[ "$output" == *"~/bin/devtunnel connect <tunnel>"* ]]
    [[ "$output" != *"rm -rf"* ]]
}

@test "with no settings file the command shows a placeholder" {
    run "$SCRIPT" windows

    [ "$status" -eq 0 ]
    [[ "$output" == *"~/bin/devtunnel connect <tunnel>"* ]]
}

@test "windows sets the automatic off for 12 hours by default" {
    run "$SCRIPT" windows

    [ "$status" -eq 0 ]
    grep -q "^systemd-run --quiet --collect --unit=remote-desktop-auto-off --on-active=12h --setenv=SUDO_USER=dev --setenv=AUTO_OFF_UNIT=remote-desktop-auto-off /usr/local/sbin/remote-desktop auto-off$" "$CALLS"
    [[ "$output" == *"Automatic off: after 12 hours without use"* ]]
}

@test "google sets the automatic off too" {
    run "$SCRIPT" google

    [ "$status" -eq 0 ]
    grep -q "^systemd-run .*--on-active=12h .*/usr/local/sbin/remote-desktop auto-off$" "$CALLS"
}

@test "switching on again cancels the old automatic off before setting a new one" {
    run "$SCRIPT" windows

    [ "$(grep -n 'stop remote-desktop-auto-off.timer' "$CALLS" | head -n 1 | cut -d: -f1)" -lt "$(grep -n '^systemd-run' "$CALLS" | cut -d: -f1)" ]
}

@test "the hours come from the settings file" {
    echo "AUTO_OFF_HOURS=4" > "${FAKE_HOME}/.config/remote-desktop/config"

    run "$SCRIPT" windows

    grep -q -- "--on-active=4h " "$CALLS"
}

@test "AUTO_OFF_HOURS=0 means never, so no timer is set" {
    echo "AUTO_OFF_HOURS=0" > "${FAKE_HOME}/.config/remote-desktop/config"

    run "$SCRIPT" windows

    [ "$status" -eq 0 ]
    no_call "^systemd-run"
    [[ "$output" == *"Automatic off: never"* ]]
}

@test "hours that are not a whole number from 0 to 168 fall back to 12" {
    for bad in '200' '-1' '1.5' '12; reboot' 'twelve'; do
        : > "$CALLS"
        printf 'AUTO_OFF_HOURS=%s\n' "$bad" > "${FAKE_HOME}/.config/remote-desktop/config"

        run "$SCRIPT" windows

        [ "$status" -eq 0 ]
        grep -q -- "--on-active=12h " "$CALLS"
        no_call "reboot"
    done
}

@test "off cancels the automatic off" {
    run "$SCRIPT" off

    [ "$status" -eq 0 ]
    grep -q "^systemctl stop remote-desktop-auto-off.timer remote-desktop-auto-off-again.timer$" "$CALLS"
    no_call "^systemd-run"
}

@test "kill stops the tunnel, both desktops and the RDP server, and cancels the automatic off" {
    run "$SCRIPT" kill

    [ "$status" -eq 0 ]
    grep -q "^systemctl stop remote-desktop-auto-off.timer remote-desktop-auto-off-again.timer$" "$CALLS"
    grep -q "^systemctl --user -M dev@ stop devtunnel-desktop.service$" "$CALLS"
    grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
    grep -q "^pkill -u dev -f ^/usr/lib/xorg/Xorg :1\[0-9\] .*xrdp/xorg" "$CALLS"
    grep -q "^systemctl disable --quiet --now xrdp xrdp-sesman$" "$CALLS"
    no_call "^systemd-run"
}

@test "kill ends the RDP desktop before stopping the RDP server" {
    run "$SCRIPT" kill

    [ "$(grep -n '^pkill' "$CALLS" | cut -d: -f1)" -lt "$(grep -n 'now xrdp xrdp-sesman' "$CALLS" | cut -d: -f1)" ]
}

@test "kill leaves the VS Code tunnel, Tailscale and SSH alone" {
    run "$SCRIPT" kill

    [ "$status" -eq 0 ]
    no_call "code-tunnel|tailscale|ssh"
}

@test "off still leaves the RDP server and its desktop running" {
    run "$SCRIPT" off

    no_call "(stop|disable).*xrdp|^pkill"
}

@test "the timer's check turns off a desktop unused for the full 12 hours" {
    use_desktop "$((12 * 3600 * 1000))"

    run "$SCRIPT" auto-off

    [ "$status" -eq 0 ]
    grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
    grep -q "^systemctl --user -M dev@ stop devtunnel-desktop.service$" "$CALLS"
    no_call "^systemd-run"
    [[ "$output" == *"Off: no key press or mouse movement for 12 hours."* ]]
}

@test "the check leaves a desktop used 3 hours ago on, and waits the 9 hours left" {
    use_desktop "$((3 * 3600 * 1000))"

    AUTO_OFF_UNIT=remote-desktop-auto-off run "$SCRIPT" auto-off

    [ "$status" -eq 0 ]
    no_call "disable --quiet --now chrome-remote-desktop"
    no_call "stop devtunnel-desktop.service"
    grep -q "^systemd-run --quiet --collect --unit=remote-desktop-auto-off-again --on-active=32400s --setenv=SUDO_USER=dev --setenv=AUTO_OFF_UNIT=remote-desktop-auto-off-again /usr/local/sbin/remote-desktop auto-off$" "$CALLS"
}

@test "a second wait goes back to the first timer's name, which is free again" {
    use_desktop "1000"

    AUTO_OFF_UNIT=remote-desktop-auto-off-again run "$SCRIPT" auto-off

    [ "$status" -eq 0 ]
    grep -q "^systemd-run .*--unit=remote-desktop-auto-off --on-active=43199s " "$CALLS"
}

@test "the check reads the idle time as the account, from the desktop's own display" {
    use_desktop "1000"

    run "$SCRIPT" auto-off

    grep -q "^runuser -u dev -- env DISPLAY=:20 XAUTHORITY=/home/dev/.Xauthority xprintidle$" "$CALLS"
}

@test "the check never waits less than a minute" {
    use_desktop "$((12 * 3600 * 1000 - 5000))"

    run "$SCRIPT" auto-off

    [ "$status" -eq 0 ]
    grep -q -- "--on-active=60s " "$CALLS"
}

@test "the check uses the hours from the settings file" {
    echo "AUTO_OFF_HOURS=4" > "${FAKE_HOME}/.config/remote-desktop/config"
    use_desktop "$((5 * 3600 * 1000))"

    run "$SCRIPT" auto-off

    grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
    no_call "^systemd-run"
}

@test "with no desktop to read, the check turns off" {
    run "$SCRIPT" auto-off

    [ "$status" -eq 0 ]
    grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
    no_call "^systemd-run|^runuser"
    [[ "$output" == *"idle time could not be read"* ]]
}

@test "an idle time that is not a number turns off, and is never run" {
    for bad in '' 'couldn'"'"'t open display' '12; reboot' '-5'; do
        : > "$CALLS"
        use_desktop "$bad"

        run "$SCRIPT" auto-off

        [ "$status" -eq 0 ]
        grep -q "^systemctl disable --quiet --now chrome-remote-desktop@dev$" "$CALLS"
        no_call "^systemd-run|reboot$"
    done
}

@test "with AUTO_OFF_HOURS=0 the check changes nothing" {
    echo "AUTO_OFF_HOURS=0" > "${FAKE_HOME}/.config/remote-desktop/config"
    use_desktop "$((99 * 3600 * 1000))"

    run "$SCRIPT" auto-off

    [ "$status" -eq 0 ]
    no_call "^systemd-run|disable --quiet --now|stop devtunnel"
}

@test "the usage names the five modes a person runs, not the timer's own" {
    run "$SCRIPT" linux

    [[ "$output" == *"usage: remote-desktop google|windows|off|kill|status"* ]]
    [[ "$output" != *"auto-off"* ]]
}

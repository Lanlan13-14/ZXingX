#!/usr/bin/env bash
# Tablet regression: cross the w840dp layout boundary on the same running task.
set -euo pipefail
mode=${1:?usage: test_tablet_rotation.sh baseline|fixed}
pkg=com.lanlan13.zxingx
component="$pkg/com.king.zxing.app.MainActivity"
log=$(mktemp)
trap 'rm -f "$log"; adb shell wm fixed-to-user-rotation default >/dev/null || true; adb shell wm user-rotation free >/dev/null || true' EXIT

rotate() {
    adb shell wm user-rotation lock "$1"
    local rotation="ROTATION_$((90 * $1))"
    local state
    for _ in {1..30}; do
        state=$(adb shell dumpsys window displays)
        if grep -Eq "mRotation=($1|$rotation)([[:space:]]|$)" <<< "$state"; then
            return 0
        fi
        sleep 1
    done
    echo "Display did not reach $rotation" >&2
    return 1
}

has_view() {
    local hierarchy
    hierarchy=$(adb shell dumpsys activity top)
    grep -Eq ":id/$1([[:space:]}]|$)" <<< "$hierarchy"
}

wait_for_view() {
    for _ in {1..8}; do
        if has_view "$1"; then return 0; fi
        adb logcat -b crash -d > "$log"
        if grep -Fq "Process: $pkg," "$log"; then cat "$log" >&2; return 1; fi
        sleep 1
    done
    echo "View $1 did not appear after rotation" >&2
    adb shell dumpsys activity top >&2
    return 1
}

launch() {
    adb shell am force-stop "$pkg"
    adb shell am start -W -n "$component"
}

# A portrait width of 800dp guarantees the narrow layout; rotated width is 1280dp.
adb shell wm size 1200x1920
adb shell wm density 240
adb shell wm fixed-to-user-rotation enabled
rotate 0
adb logcat -b crash -c
launch
wait_for_view root
rotate 1

case "$mode" in
    baseline)
        for _ in {1..20}; do
            adb logcat -b crash -d > "$log"
            if grep -Fq "Process: $pkg," "$log" && grep -Fq 'Wrong state class' "$log" &&
                grep -Fq 'CoordinatorLayout$SavedState' "$log"; then
                cat "$log"
                echo 'Reproduced v1.0.20 tablet crash while restoring the old home root.'
                exit 0
            fi
            sleep 1
        done
        cat "$log" >&2
        echo 'Expected v1.0.20 home state restore crash was not reproduced.' >&2
        exit 1
        ;;
    fixed)
        wait_for_view homeWideRoot
        rotate 0
        wait_for_view root
        rotate 1
        wait_for_view homeWideRoot
        launch
        wait_for_view homeWideRoot
        rotate 0
        wait_for_view root
        adb logcat -b crash -d > "$log"
        if grep -Fq "Process: $pkg," "$log"; then cat "$log" >&2; exit 1; fi
        echo 'Tablet home survives warm rotations in both directions and a cold landscape launch.'
        ;;
    *) echo "Unexpected mode: $mode" >&2; exit 2 ;;
esac

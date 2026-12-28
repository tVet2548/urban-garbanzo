#!/usr/bin/env bash
set -euo pipefail
accel=(-enable-kvm)
memory=6144
if [[ ${1:-} == --tcg ]]; then
    accel=(-accel tcg)
    memory=4096
else
    test -c /dev/kvm
fi
socket=/dev/shm/qemu.sock
test ! -e "$socket"
monitor() {
    printf '%s\n' "$1" | socat -T 2 - "UNIX-CONNECT:$socket" > monitor.log
}
qemu-system-x86_64 "${accel[@]}" -machine q35 -smbios 'type=1,product=Bliss CI' -cpu IvyBridge -smp 4 -m "$memory" \
    -vga none -device virtio-vga -nic user,model=e1000e -display none \
    -cdrom bliss13-7010-ultimate.iso -boot d -no-reboot -serial file:serial.log -serial file:boot-state.log \
    -monitor unix:/dev/shm/qemu.sock,server,nowait &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true' EXIT
# Wait for ISOLINUX to paint the actual menu before sending keystrokes.
for ((i=0; i<300; i++)); do
    kill -0 "$pid"
    if grep -aq 'Bliss Live - CPU Graphics' serial.log 2>/dev/null; then break; fi
    sleep .1
done
grep -aq 'Bliss Live - CPU Graphics' serial.log
monitor 'sendkey ret'
start=$SECONDS
for mark in 30 60 90 120 150 180; do
    remaining=$((start + mark - SECONDS))
    if ((remaining > 0)); then sleep "$remaining"; fi
    kill -0 "$pid"
    frame=/dev/shm/boot_${mark}s
    monitor "screendump $frame.ppm"
    ffmpeg -nostdin -loglevel error -y -i "$frame.ppm" -frames:v 1 "$frame.png"
    rm "$frame.ppm"
done
grep -aq 'Live nomodeset: switching root' serial.log
if [[ $(<boot-state.log) != "BLISS_CI sys.boot_completed=1" ]]; then
    echo 'Android did not report sys.boot_completed=1 within 180 seconds; see boot-evidence.' >&2
    exit 1
fi
grep -aF "BlissGallery: indexed=$(wc -l < wallpapers.txt) timeout=2147483647" serial.log
grep -aE 'BlissMedia: PASS video=OMX\.(ffmpeg|google)\.[^ ]+ audio=OMX\.(ffmpeg|google)\.[^ ]+ gif=animated' serial.log

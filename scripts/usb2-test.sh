#!/usr/bin/env bash
set -euo pipefail

# Exercise the same read-only ISO through an emulated USB 2 controller. The
# rate is a representative slow reader, not a measurement of the user's card.
video=${1:-std}
case "$video" in
    std) video_args=(-vga std) ;;
    virtio) video_args=(-vga none -device virtio-vga) ;;
    *) echo "Unsupported video device: $video" >&2; exit 2 ;;
esac
prefix=/dev/shm/usb2-$video
socket=$prefix.sock
serial=usb2-$video-serial.log
boot_state=usb2-$video-boot-state.log
result=usb2-$video-result.txt
test -c /dev/kvm
test ! -e "$socket"
cp /usr/share/OVMF/OVMF_VARS_4M.fd "usb2-$video-vars.fd"
qemu-system-x86_64 -enable-kvm -machine q35 -cpu IvyBridge -smp 4 -m 6144 \
    -display none "${video_args[@]}" -nic user,model=e1000e -no-reboot \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
    -drive "if=pflash,format=raw,file=usb2-$video-vars.fd" \
    -device usb-ehci,id=ehci \
    -drive if=none,id=stick,format=raw,readonly=on,file=bliss13-7010-ultimate.iso,throttling.bps-read=5242880 \
    -device usb-storage,bus=ehci.0,drive=stick,bootindex=1 \
    -serial "file:$serial" -serial "file:$boot_state" \
    -monitor "unix:$socket,server,nowait" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true' EXIT
monitor() {
    printf '%s\n' "$1" | socat -T 2 - "UNIX-CONNECT:$socket" > /dev/null
}

# Recognize the actual Vimix menu before sending keys; a fixed delay can
# select the wrong entry on slow firmware. Stop before its 3-second timeout.
found=0
for ((i=0; i<240; i++)); do
    sleep .25
    kill -0 "$pid"
    [[ -S $socket ]] || continue
    monitor "screendump $prefix-menu.ppm"
    if /usr/bin/python3 - "$prefix-menu.ppm" <<'PY'
from PIL import Image, ImageChops, ImageStat
import sys
with Image.open(sys.argv[1]) as image:
    frame = image.resize((64, 48))
with Image.open('vimix/background.jpg') as image:
    ref = image.resize((64, 48))
raise SystemExit(max(ImageStat.Stat(ImageChops.difference(frame, ref)).mean) > 18)
PY
    then
        found=1
        break
    fi
done
if (( ! found )); then
    echo 'UEFI did not show the GRUB menu from the USB image' >&2
    exit 1
fi
monitor 'sendkey down'
sleep .2
monitor 'sendkey down'
sleep .2
monitor "screendump $prefix-selected.ppm"
ffmpeg -nostdin -loglevel error -y -i "$prefix-selected.ppm" "$prefix-selected.png"
monitor 'sendkey ret'
start=$SECONDS
next=60
while (( SECONDS - start < 900 )); do
    sleep 1
    kill -0 "$pid"
    elapsed=$((SECONDS - start))
    if (( elapsed >= next )); then
        monitor "screendump $prefix-${next}s.ppm"
        ffmpeg -nostdin -loglevel error -y -i "$prefix-${next}s.ppm" "$prefix-${next}s.png"
        next=$((next + 60))
    fi
    if [[ $(grep -acF 'Cmdline: /system/bin/surfaceflinger' "$serial" || true) -ge 3 ]]; then
        monitor "screendump $prefix-failure.ppm"
        ffmpeg -nostdin -loglevel error -y -i "$prefix-failure.ppm" "$prefix-failure.png"
        echo "SurfaceFlinger crashed repeatedly; inspect $serial" | tee "$result" >&2
        exit 1
    fi
    # UEFI firmware may also write to this serial port before Android init.
    if grep -aFq 'BLISS_CI sys.boot_completed=1' "$boot_state" &&
       grep -aFq "BlissGallery: indexed=$(wc -l < wallpapers.txt) timeout=2147483647" "$serial"; then
        monitor "screendump $prefix-complete.ppm"
        ffmpeg -nostdin -loglevel error -y -i "$prefix-complete.ppm" "$prefix-complete.png"
        printf 'USB 2.0 emulation: boot and gallery completed in %s seconds\n' "$elapsed" | tee "$result"
        exit 0
    fi
done
echo 'USB 2.0 emulation did not complete boot and gallery within 900 seconds' | tee "$result" >&2
exit 1

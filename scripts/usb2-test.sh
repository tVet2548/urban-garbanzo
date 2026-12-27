#!/usr/bin/env bash
set -euo pipefail

# Exercise the same read-only ISO through an emulated USB 2 controller. The
# rate is a representative slow reader, not a measurement of the user's card.
socket=/dev/shm/usb2-qemu.sock
test -c /dev/kvm
test ! -e "$socket"
cp /usr/share/OVMF/OVMF_VARS_4M.fd usb2-vars.fd
qemu-system-x86_64 -enable-kvm -machine q35 -cpu IvyBridge -smp 4 -m 6144 \
    -display none -vga std -nic user,model=e1000e -no-reboot \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
    -drive if=pflash,format=raw,file=usb2-vars.fd \
    -device usb-ehci,id=ehci \
    -drive if=none,id=stick,format=raw,readonly=on,file=bliss13-7010-ultimate.iso,throttling.bps-read=5242880 \
    -device usb-storage,bus=ehci.0,drive=stick,bootindex=1 \
    -serial file:usb2-serial.log -serial file:usb2-boot-state.log \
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
    monitor 'screendump /dev/shm/usb2-menu.ppm'
    if /usr/bin/python3 - <<'PY'
from PIL import Image, ImageChops, ImageStat
with Image.open('/dev/shm/usb2-menu.ppm') as image:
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
monitor 'screendump /dev/shm/usb2-selected.ppm'
ffmpeg -nostdin -loglevel error -y -i /dev/shm/usb2-selected.ppm /dev/shm/usb2-selected.png
monitor 'sendkey ret'
start=$SECONDS
next=60
while (( SECONDS - start < 900 )); do
    sleep 1
    kill -0 "$pid"
    elapsed=$((SECONDS - start))
    if (( elapsed >= next )); then
        monitor "screendump /dev/shm/usb2-${next}s.ppm"
        ffmpeg -nostdin -loglevel error -y -i "/dev/shm/usb2-${next}s.ppm" "/dev/shm/usb2-${next}s.png"
        next=$((next + 60))
    fi
    if [[ $(grep -acF 'Cmdline: /system/bin/surfaceflinger' usb2-serial.log || true) -ge 3 ]]; then
        monitor 'screendump /dev/shm/usb2-failure.ppm'
        ffmpeg -nostdin -loglevel error -y -i /dev/shm/usb2-failure.ppm /dev/shm/usb2-failure.png
        echo 'SurfaceFlinger crashed repeatedly; inspect usb2-serial.log' | tee usb2-result.txt >&2
        exit 1
    fi
    # UEFI firmware may also write to this serial port before Android init.
    if grep -aFq 'BLISS_CI sys.boot_completed=1' usb2-boot-state.log &&
       grep -aFq "BlissGallery: indexed=$(wc -l < wallpapers.txt) timeout=2147483647" usb2-serial.log; then
        monitor 'screendump /dev/shm/usb2-complete.ppm'
        ffmpeg -nostdin -loglevel error -y -i /dev/shm/usb2-complete.ppm /dev/shm/usb2-complete.png
        printf 'USB 2.0 emulation: boot and gallery completed in %s seconds\n' "$elapsed" | tee usb2-result.txt
        exit 0
    fi
done
echo 'USB 2.0 emulation did not complete boot and gallery within 900 seconds' | tee usb2-result.txt >&2
exit 1

#!/usr/bin/env bash
set -euo pipefail
# Legacy uses ISOLINUX. Check GRUB from the same ISO under UEFI.
cp /usr/share/OVMF/OVMF_VARS_4M.fd vars.fd
qemu-system-x86_64 -enable-kvm -machine q35 -cpu IvyBridge -m 2048 -display none -nic none \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
    -drive if=pflash,format=raw,file=vars.fd -cdrom bliss13-7010-ultimate.iso \
    -monitor unix:/dev/shm/theme.sock,server,nowait &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true' EXIT
for ((i=0; i<36; i++)); do
    sleep .4
    kill -0 "$pid"
    [[ -S /dev/shm/theme.sock ]] || continue
    echo 'screendump /dev/shm/grub.ppm' | socat - UNIX-CONNECT:/dev/shm/theme.sock >/dev/null
    if /usr/bin/python3 - <<'PY'
from PIL import Image, ImageChops, ImageStat
frame = Image.open('/dev/shm/grub.ppm')
frame.save('/dev/shm/grub.png')
ref = Image.open('vimix/background.jpg').resize((64, 48))
diff = ImageChops.difference(frame.resize(ref.size), ref)
raise SystemExit(max(ImageStat.Stat(diff).mean) > 18)
PY
    then exit 0; fi
done
echo 'Vimix background not detected' >&2
exit 1

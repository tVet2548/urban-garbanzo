#!/usr/bin/env bash
set -euo pipefail
# Keep rendering and decoding independent. Prefer Bliss's vendor FFmpeg
# OMX decoders and use their fallback output layout. The CPU profile's
# allocator has refused Codec2 YV12 graphics buffers.
common='root=/dev/ram0 SRC= DATA= CODEC2_LEVEL=0 FFMPEG_OMX_CODEC=1 OMX_NO_YUV420=1 FFMPEG_HWACCEL_DISABLE=1'
cpu="$common nomodeset androidboot.bliss_safe=1 console=ttyS0,115200 console=tty0"
intel="$common quiet VIRT_WIFI=1 GRALLOC=minigbm HWC=drm_minigbm_celadon androidboot.bliss_intel=1"
audio="$cpu AUDIO_PRIMARY=x86_celadon"
cpu_title='Bliss Live - CPU Graphics'
intel_title='Bliss Live - Intel Graphics (Trial)'
audio_title='Bliss Live - CPU + Alternate Audio'
cat > grub.cfg <<EOF
set default=0
set timeout=3
if [ -n "\$isofile" ]; then
    set src=iso-scan/filename=\$isofile
fi
if [ ! -f /kernel ]; then
    search --no-floppy --file --set=root /kernel
fi
set gfxmode=1024x768,auto
set vimix=(\$root)/boot/grub/vimix
if loadfont \$vimix/dejavu_sans_16.pf2; then
    loadfont \$vimix/terminus-14.pf2
    insmod all_video
    insmod gfxterm
    insmod gfxmenu
    insmod png
    insmod jpeg
    terminal_output gfxterm
    set theme=\$vimix/theme.txt
    export theme
fi
menuentry '$cpu_title' --class android {
    linux /kernel $cpu \$src
    initrd /initrd.img
}
menuentry '$intel_title' --class android {
    linux /kernel $intel \$src
    initrd /initrd.img
}
menuentry '$audio_title' --class android {
    linux /kernel $audio \$src
    initrd /initrd.img
}
EOF
grub-script-check grub.cfg

cat > isolinux.cfg <<EOF
serial 0 115200
default menu.c32
timeout 30
menu title Bliss OS 16 Live
label cpu
    menu label $cpu_title
    menu default
    kernel /kernel
    append initrd=/initrd.img $cpu
label intel
    menu label $intel_title
    kernel /kernel
    append initrd=/initrd.img $intel
label audio
    menu label $audio_title
    kernel /kernel
    append initrd=/initrd.img $audio
EOF

# Keep original initramfs metadata; replace just init with a final newc entry.
gzip -dc iso/initrd.img > archive
cpio -i --to-stdout init < archive > original
mv original init
grep -q 'system.sfs' init
grep -qx mount_data init
# Match literal guest shell variables, not build host values.
# shellcheck disable=SC2016
grep -Fq 'check_root $device && break 2' init
# shellcheck disable=SC2016
sed -i '
/check_root \$device && break 2/i\
        # Only look for the Live system on optical or USB media.\
        case "$(readlink -f /sys/class/block/${device##*/})" in\
            */usb*/*|*/block/sr*) ;;\
            *) continue ;;\
        esac
/echo 0 0 0 0 > \/proc\/sys\/kernel\/printk/s/^/grep -qE "androidboot.bliss_(ci|safe)=1" \/proc\/cmdline || /
/^export ANDROID_ROOT=/i\
        if grep -q nomodeset /proc/cmdline; then echo "Live nomodeset: switching root" > /dev/ttyS0; fi
s/^mount_data$/mount -t tmpfs -o mode=0771 tmpfs data || exit 1/
s/^mount_sdcard$/# Live: no persistent sdcard/
s/^mount_grub$/# Live: do not mount installed GRUB/
' init
bash -n init
chmod 755 init
printf 'init\n' | cpio -o -H newc -A -F archive --owner=0:0
gzip -9nc archive > initrd.img

#!/usr/bin/env bash
set -euo pipefail
common='root=/dev/ram0 quiet SRC= DATA='
dell="$common VIRT_WIFI=1 GRALLOC=gbm HWC=drm FORCE_GLES=3.0"
vm="root=/dev/ram0 SRC= DATA= nomodeset androidboot.bliss_ci=1 console=ttyS0,115200 console=tty0"
safe="$common VIRT_WIFI=1 nomodeset androidboot.bliss_safe=1 console=ttyS0,115200 console=tty0"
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
menuentry 'Dell 7010 SFF Live' --class android {
    linux /kernel $dell \$src
    initrd /initrd.img
}
menuentry 'QEMU Sandbox Test' --class linux {
    linux /kernel $vm \$src
    initrd /initrd.img
}
menuentry 'Dell 7010 Live - safe graphics' --class android {
    set gfxpayload=keep
    linux /kernel $safe \$src
    initrd /initrd.img
}
EOF
grub-script-check grub.cfg

cat > isolinux.cfg <<EOF
serial 0 115200
default menu.c32
timeout 30
menu title Bliss OS 16 Live
label dell
    menu label Dell 7010 SFF Live
    menu default
    kernel /kernel
    append initrd=/initrd.img $dell
label sandbox
    menu label QEMU Sandbox Test
    kernel /kernel
    append initrd=/initrd.img $vm
label safe
    menu label Dell 7010 Live - safe graphics
    kernel /kernel
    append initrd=/initrd.img $safe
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

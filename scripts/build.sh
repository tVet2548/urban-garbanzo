#!/usr/bin/env bash
set -euo pipefail
scripts=$(realpath "$(dirname "$0")")
bash "$scripts/fetch.sh"
7z x -oiso base.iso kernel initrd.img system.efs system.sfs ramdisk.img
file iso/kernel | tee -a source.txt
if [[ -f iso/system.efs ]]; then
    container=system.efs
    fsck.erofs --extract=image iso/system.efs
else
    container=system.sfs
    unsquashfs -d image iso/system.sfs
fi
test -s image/system.img
rm "iso/$container"
if [[ -f iso/ramdisk.img ]]; then
    mkdir ramdisk
    (cd ramdisk && gzip -dc ../iso/ramdisk.img | cpio --no-absolute-filenames -id)
fi
/usr/bin/python3 "$scripts/assets.py" > wallpapers.txt
# Leave room for the gallery and for inode-preserving property edits.
truncate -s +512M image/system.img
e2fsck -pf image/system.img || [[ $? == 1 ]]
resize2fs image/system.img
bash "$scripts/media-fixtures.sh"
bash "$scripts/boot.sh"
sudo bash "$scripts/system.sh"
mksquashfs image system.sfs -noappend -comp zstd -Xcompression-level 6 -processors 2 -no-progress
unsquashfs -cat system.sfs system.img | cmp image/system.img -
rm image/system.img

output=bliss13-7010-ultimate.iso
remove=()
if [[ $container == system.efs ]]; then
    remove=(-rm /system.efs --)
fi
xorriso -indev base.iso -outdev "$output" "${remove[@]}" \
    -map system.sfs /system.sfs -map initrd.img /initrd.img \
    -map vimix /boot/grub/vimix -map grub.cfg /boot/grub/grub.cfg -map grub.cfg /efi/boot/android.cfg \
    -map isolinux.cfg /isolinux/isolinux.cfg -boot_image any replay
xorriso -indev "$output" -report_el_torito plain > catalog.txt
grep -E 'boot img .* BIOS +y' catalog.txt
grep -E 'boot img .* UEFI +y' catalog.txt
sha256sum "$output" > "$output.sha256"

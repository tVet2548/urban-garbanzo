#!/usr/bin/env bash
set -euo pipefail
# Only mount the checksum-verified image in a disposable runner.
scripts=$(realpath "$(dirname "$0")")
mkdir root
mount -o loop,rw,nodev,nosuid,noexec image/system.img root
work=$PWD
trap 'cd "$work" && umount root' EXIT
cd root
install -d -m 0755 system/media/wallpapers/pixel
install -o 0 -g 0 -m 0644 ../pixel/*.jpg system/media/wallpapers/pixel/
install -o 0 -g 0 -m 0644 "$scripts/gallery.sh" system/etc/bliss-gallery.sh
install -d -m 0755 system/etc/bliss-media-check
install -m 0644 ../media-check/{check.jar,sample.mp4,sample.gif} system/etc/bliss-media-check/
find system -iname '*Phonesky*.apk' -o -iname '*vending*.apk' | grep .
for lib in lib lib64; do
    test -s "system/$lib/libndk_translation.so"
    test -e "system/vendor/$lib/dri/crocus_dri.so" || test -L "system/vendor/$lib/dri/crocus_dri.so"
    test -s "system/vendor/$lib/hw/gralloc.minigbm.so"
done
# Do not advertise Vulkan features to PackageManager. Leave the VM's
# software HAL available for the stock nomodeset path.
for feature in system/vendor/etc/permissions/android.*.vulkan.*.xml; do
    mv "$feature" "$feature.disabled"
done

# Android init skips ABI list derivation if the combined key is preset.
# Supply both per-bitness lists alongside it so both Zygotes can start.
# Update existing inodes to retain permissions and SELinux labels.
for prop in system/build.prop system/vendor/build.prop; do
    test -s "$prop"
    awk '!/^(ro\.dalvik\.vm\.native\.bridge|ro\.enable\.native\.bridge\.exec|ro\.product\.cpu\.abilist(32|64)?)=/' "$prop" > ../props
    cat >> ../props <<'EOF'
ro.dalvik.vm.native.bridge=libndk_translation.so
ro.enable.native.bridge.exec=1
ro.product.cpu.abilist=x86_64,x86,arm64-v8a,armeabi-v7a,armeabi
ro.product.cpu.abilist32=x86,armeabi-v7a,armeabi
ro.product.cpu.abilist64=x86_64,arm64-v8a
EOF
    if [[ $prop == system/build.prop ]]; then
        sed -i '/^ro\.adb\.secure=/d' ../props
        echo 'ro.adb.secure=1' >> ../props
    fi
    cat ../props > "$prop"
    cmp ../props "$prop"
done

# Android init exports the override before zygote. Keep the VM on the stock
# nomodeset software EGL path; avoid selecting hasvk on Ivy Bridge.
rc=init.bliss_x86_64.rc
hal=system/etc/init.sh
grep -q '^on early-init$' "$rc"
# shellcheck disable=SC2016 # Match the literal stock Android shell expression.
grep -Fq 'set_property debug.stagefright.ccodec $CODEC2_LEVEL' "$hal"
grep -Fq 'set_property media.sf.omx-plugin libffmpeg_omx.so' "$hal"
grep -Fq 'set_property ro.yuv420.disable true' "$hal"
test -s system/vendor/lib64/libffmpeg_omx.so
grep -Fq 'set_property media.sf.hwaccel 0' "$hal"
# shellcheck disable=SC2016 # Match the literal stock Android shell expression.
grep -Fq 'set_property ro.hardware.audio.primary ${AUDIO_PRIMARY:-x86}' "$hal"
test -s system/vendor/lib64/hw/hwcomposer.drm_minigbm_celadon.so
test -s system/vendor/lib64/hw/audio.primary.x86_celadon.so
grep -q 'set_property ro.hardware.vulkan intel_hasvk' "$hal"
cp "$rc" ../patched
# Register these triggers before Bliss's synchronous init.sh bootcomplete
# action, which can occupy init for over 90 seconds on a fresh GApps boot.
# Android init writes the real completion state to the VM serial port.
# Diagnostics are enabled for the CPU graphics entries.
cat > "$rc" <<'EOF'

on early-init && property:ro.boot.bliss_intel=1
    export MESA_LOADER_DRIVER_OVERRIDE crocus

on property:sys.boot_completed=1
    exec_background u:r:init:s0 media_rw media_rw -- /system/bin/sh /system/etc/bliss-gallery.sh copy
    exec_background u:r:shell:s0 shell shell -- /system/bin/sh /system/etc/bliss-gallery.sh

on property:sys.boot_completed=1 && property:ro.adb.secure=1
    setprop service.adb.tcp.port 5555
    restart adbd

on property:ro.boot.bliss_safe=1 && property:init.svc.logd=running
    start bliss-ci-logcat

service bliss-ci-logcat /system/bin/logcat -b all -v threadtime -f /dev/ttyS0 BlissGallery:I BlissMedia:I ActivityTaskManager:I AndroidRuntime:E *:W
    class late_start
    disabled
    oneshot
    seclabel u:r:init:s0

on property:ro.boot.bliss_safe=1 && property:sys.boot_completed=1
    write /dev/ttyS1 "BLISS_CI sys.boot_completed=1"
EOF
cat ../patched >> "$rc"
sed -E '/^function init_egl\(\)/, /^}/ { /^\{/a\
    ANGLE=0
}
s/set_property ro.hardware.vulkan (intel_hasvk|intel)$/set_property ro.hardware.vulkan none/' "$hal" > ../patched
cat ../patched > "$hal"
bash -n "$hal"
cd ..

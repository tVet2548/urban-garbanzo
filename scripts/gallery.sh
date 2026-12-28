#!/system/bin/sh
# Copy as media_rw on the Live tmpfs; use shell for Android framework calls.
set -e
trap 'log -t BlissGallery "exit=$?"' EXIT
if [ "$1" = copy ]; then
    for _ in $(seq 1 30); do
        [ -d /data/media/0 ] && break
        sleep 1
    done
    test -d /data/media/0
    dir=/data/media/0/Pictures/Pixel_Wallpapers
    umask 007
    mkdir -p "$dir"
    rm -f "$dir/.bliss-copy-complete"
    cp /system/media/wallpapers/pixel/*.jpg "$dir/"
    touch "$dir/.bliss-copy-complete"
    log -t BlissGallery copied
    exit 0
fi
log -t BlissGallery "starting secure_adb=$(getprop ro.adb.secure)"
dir=/storage/emulated/0/Pictures/Pixel_Wallpapers
settings put system screen_off_timeout 2147483647
settings put global stay_on_while_plugged_in 7
set -- /system/media/wallpapers/pixel/*.jpg
expected=$#
for _ in $(seq 1 900); do
    # A file can appear in FUSE before its contents have finished copying.
    [ -f "$dir/.bliss-copy-complete" ] || { sleep 1; continue; }
    set -- "$dir"/*.jpg
    [ "$#" -eq "$expected" ] && break
    sleep 1
done
test "$#" -eq "$expected"
log -t BlissGallery "visible=$expected"
content call --uri content://media --method scan_volume --arg external_primary
if [ "$(cat /sys/class/dmi/id/product_name)" = "Bliss CI" ]; then
    am start --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME \
        -n com.android.launcher3/.uioverrides.QuickstepLauncher
fi
for _ in $(seq 1 30); do
    count=$(content query --uri content://media/external_primary/images/media \
        --projection _display_name --where "relative_path='Pictures/Pixel_Wallpapers/'" |
        grep -c '_display_name=Pixel_' || true)
    if [ "$count" -eq "$expected" ]; then
        log -t BlissGallery "adb=$(getprop init.svc.adbd) port=$(getprop service.adb.tcp.port) secure=$(getprop ro.adb.secure)"
        log -t BlissGallery "indexed=$count timeout=$(settings get system screen_off_timeout)"
        if [ "$(cat /sys/class/dmi/id/product_name)" = "Bliss CI" ]; then
            CLASSPATH=/system/etc/bliss-media-check/check.jar app_process /system/bin BlissMediaCheck
        fi
        exit 0
    fi
    sleep 2
done
log -t BlissGallery "incomplete: $count/$expected"
exit 1

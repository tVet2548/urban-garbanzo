#!/system/bin/sh
# Runs as Android shell after boot_completed, when MediaProvider is available.
set -e
trap 'log -t BlissGallery "exit=$?"' EXIT
log -t BlissGallery "starting secure_adb=$(getprop ro.adb.secure)"
dir=/storage/emulated/0/Pictures/Pixel_Wallpapers
settings put system screen_off_timeout 2147483647
settings put global stay_on_while_plugged_in 7
for _ in $(seq 1 30); do
    # FUSE may allow mkdir before MediaProvider attaches external_primary.
    if mkdir -p "$dir" && cp /system/media/wallpapers/pixel/Pixel_05_01.jpg "$dir/"; then
        break
    fi
    sleep 1
done
test -s "$dir/Pixel_05_01.jpg"
cp /system/media/wallpapers/pixel/*.jpg "$dir/"
if [ "$(getprop ro.boot.bliss_ci)" = 1 ]; then
    am start --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME \
        -n com.android.launcher3/.uioverrides.QuickstepLauncher
fi
set -- "$dir"/*.jpg
expected=$#
content call --uri content://media --method scan_volume --arg external_primary
for _ in $(seq 1 30); do
    count=$(content query --uri content://media/external_primary/images/media \
        --projection _display_name --where "relative_path='Pictures/Pixel_Wallpapers/'" |
        grep -c '_display_name=Pixel_' || true)
    if [ "$count" -eq "$expected" ]; then
        log -t BlissGallery "adb=$(getprop init.svc.adbd) port=$(getprop service.adb.tcp.port) secure=$(getprop ro.adb.secure)"
        log -t BlissGallery "indexed=$count timeout=$(settings get system screen_off_timeout)"
        exit 0
    fi
    sleep 2
done
log -t BlissGallery "incomplete: $count/$expected"
exit 1

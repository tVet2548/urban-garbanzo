#!/usr/bin/env bash
set -euo pipefail
# Run in an empty working directory. Never trust a "latest" redirect across majors.
path=blissos-x86/Official/BlissOS16
get() {
    curl --proto '=https' -fsSL --retry 4 --retry-all-errors --connect-timeout 30 --speed-limit 1024 --speed-time 60 "$@"
}
flavor=Gapps
name=Bliss-v16.9.7-x86_64-OFFICIAL-gapps-20241011.iso
url="https://downloads.sourceforge.net/project/$path/$flavor/Generic/$name"
echo "$url"
get "$url.sha256" -o checksum
read -r hash _ < checksum
[[ $hash == 17137711fb42236640ac6fe4421fcb3bd15710065fcf75c20807c018f42e3751 ]]
if [[ ! -f base.iso ]]; then
    get "$url" -o base.part
    mv base.part base.iso
fi
printf '%s  base.iso\n' "$hash" | sha256sum -c -
printf '%s  %s\n' "$hash" "$url" > source.txt

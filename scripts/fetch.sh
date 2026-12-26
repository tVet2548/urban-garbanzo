#!/usr/bin/env bash
set -euo pipefail
# Run in an empty working directory. Never trust a "latest" redirect across majors.
path=blissos-x86/Official/BlissOS16
get() {
    curl --proto '=https' -fsSL --retry 4 --connect-timeout 30 "$@"
}
: > releases
for flavor in FOSS Gapps; do
    get "https://sourceforge.net/projects/blissos-x86/files/Official/BlissOS16/$flavor/Generic/" -o "$flavor.html"
    grep -Eo 'Bliss-v16(\.[0-9]+)+-x86_64-OFFICIAL-(foss|gapps)-[0-9]{8}\.iso' "$flavor.html" |
        sort -u | awk -F- -v f="$flavor" 'tolower(f)==$5 {print $6,$2,f,$0}' >> releases
done
# Latest build date, then version, then FOSS on ties.
read -r _ _ flavor name < <(sort -k1,1r -k2,2Vr -k3,3 releases | head -1)
url="https://downloads.sourceforge.net/project/$path/$flavor/Generic/$name"
echo "$url"
get "$url.sha256" -o checksum
read -r hash _ < checksum
[[ $hash =~ ^[[:xdigit:]]{64}$ ]]
if [[ ! -f base.iso ]]; then
    get "$url" -o base.part
    mv base.part base.iso
fi
printf '%s  base.iso\n' "$hash" | sha256sum -c -
printf '%s  %s\n' "$hash" "$url" > source.txt

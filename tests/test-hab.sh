#!/bin/bash
# SPDX-License-Identifier: MIT
# Exercise binary layout and failure handling without real signing keys.
set -euo pipefail
root=$(cd "$(dirname "$0")/.."; pwd)
helper="$root/recipes-hab/compulab-hab-artifacts/files/compulab-hab"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/identity/crts" "$work/bin"
for name in table csf img; do printf 'fixture\n' > "$work/$name"; done
export SRK_TABLE="$work/table" CSF_KEY="$work/csf" IMG_KEY="$work/img"
export CST="$work/bin/cst"
cat > "$CST" <<'MOCK'
#!/bin/bash
set -eu
[[ $1 == -i && $3 == -o ]]
case ${HAB_TEST_MODE:-success} in
    fail) exit 1 ;;
    oversize) head -c 9000 /dev/zero > "$4" ;;
    empty) : > "$4" ;;
    *) printf 'signature' > "$4" ;;
esac
MOCK
chmod +x "$CST"
head -c 5001 /dev/zero > "$work/Image"
"$helper" kernel "$work/Image" "$work/Image.signed" 0x40400000
[[ $(stat -c %s "$work/Image.signed") == 16384 ]]
[[ $(stat -c %s "$work/Image.signed.data") == 8224 ]]
[[ $(od --endian=little -An -tx4 -j8192 -N4 "$work/Image.signed" | tr -d ' ') == 412000d1 ]]
[[ $(od --endian=little -An -tx4 -j8212 -N4 "$work/Image.signed" | tr -d ' ') == 40402000 ]]
grep -qx 'hab_auth_img 0x40400000 0x4000 0x2000' "$work/hab_auth_img.cmd"
for mode in fail oversize empty; do
    if HAB_TEST_MODE=$mode "$helper" kernel "$work/Image" "$work/$mode.signed" 0x40400000 2>/dev/null; then
        echo "Failed to reject CST result: $mode" >&2; exit 1
    fi
    [[ ! -e $work/$mode.signed ]]
done
if "$helper" kernel "$work/Image" "$work/Image" 0x40400000 2>/dev/null; then exit 1; fi
if "$helper" kernel "$work/Image" "$work/overflow" 0xfffff000 2>/dev/null; then exit 1; fi
if CSF_KEY="$work/missing" "$helper" kernel "$work/Image" "$work/missing.signed" 0x40400000 2>/dev/null; then exit 1; fi
# Verify fuse export rejects an SRK identity inconsistent with the signed table.
for index in 1 2 3 4; do
    printf 'certificate\n' > "$work/identity/crts/SRK${index}_sha256_2048_65537_v3_ca_crt.pem"
done
export SRKTOOL="$work/bin/srktool"
cat > "$SRKTOOL" <<'MOCK'
#!/bin/bash
set -eu
while [[ $# -gt 0 ]]; do
    case $1 in
        -t) table=$2; shift 2 ;;
        -e) fuse=$2; shift 2 ;;
        *) shift ;;
    esac
done
if [[ ${HAB_TEST_MODE:-success} == mismatch ]]; then
    printf 'different table' > "$table"
else
    cp "$SRK_TABLE" "$table"
fi
printf '\001\002\003\004' > "$fuse"
head -c 28 /dev/zero >> "$fuse"
MOCK
chmod +x "$SRKTOOL"
"$helper" fuses "$work/identity" "$work/fuses"
grep -qx 'fuse prog 6 0 0x04030201' "$work/fuses/fuse.out"
[[ $(grep -c '^fuse prog 6 ' "$work/fuses/fuse.out") == 8 ]]
if HAB_TEST_MODE=mismatch "$helper" fuses "$work/identity" "$work/bad-fuses" 2>/dev/null; then exit 1; fi
[[ ! -e $work/bad-fuses/fuse.out ]]
printf 'HAB shell tests passed\n'

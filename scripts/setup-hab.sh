#!/bin/bash
# SPDX-License-Identifier: MIT
# Install NXP CST and configure a noninteractive HABv4 signing build.
set -euo pipefail
# Do not expose generated passphrases when invoked with bash -x.
set +x
readonly BEGIN_MARKER='# BEGIN compulab-hab setup'
readonly END_MARKER='# END compulab-hab setup'
fail() { printf 'setup-hab: %s\n' "$*" >&2; exit 1; }
usage() {
    echo 'Usage: setup-hab.sh [--build-dir DIR] [--tools CST_TOOLS_DIR] [--identity DIR] [--key-bits 2048|4096]'
    echo 'Prepare an identity with the standalone Bash tools, then configure Yocto HAB signing.'
}
supported_path() {
    case "$1" in
        *[[:space:]]*|*\"*|*\'*|*\\*|*\$*|*\`*)
            fail "Signing paths cannot contain whitespace, quotes, backslashes, dollars or backticks: $1" ;;
    esac
}
update_config() {
    local path=$1 body=$2 migrate_hab=${3:-0} result="$work/config.new"
    awk -v first="$BEGIN_MARKER" -v last="$END_MARKER" -v body="$body" -v migrate_hab="$migrate_hab" '
        function insert( line) {
            print first
            while ((getline line < body) > 0) print line
            close(body)
            print last
        }
        $0 == first {
            if (inside || replaced) { bad = 1; exit 2 }
            insert(); inside = 1; replaced = 1; next
        }
        $0 == last {
            if (!inside) { bad = 1; exit 2 }
            inside = 0; next
        }
        !inside {
            # The managed HAB include also enables the BSP FIT producer.
            # Remove equivalent standalone includes to avoid duplicate parsing.
            if (migrate_hab && $0 ~ /^[[:space:]]*(include|require)[[:space:]]+conf\/distro\/include\/compulab-(hab(-fitimage)?|fitimage)\.inc([[:space:]]*(#.*)?)?$/) {
                if (index($0, "#")) print substr($0, index($0, "#"))
                next
            }
            print
        }
        END {
            if (bad || inside) exit 2
            if (!replaced) { print ""; insert() }
        }
    ' "$path" > "$result" || fail "Incomplete or duplicate HAB setup block in $path"
    if cmp -s "$path" "$result"; then return; fi
    if [[ ! -e $path.before-hab && ! -L $path.before-hab ]]; then
        cp -p -- "$path" "$path.before-hab"
    fi
    chmod --reference="$path" "$result"
    mv -f -- "$result" "$path"
}
build=${BUILDDIR:-.}
identity_option=''
requested_bits=''
tools=${CST_TOOLS_SOURCE:-${COMPULAB_HAB_TOOL:-}}
while [[ $# -gt 0 ]]; do
    case "$1" in
        --build-dir|--identity|--key-bits|--tools)
            [[ $# -ge 2 && -n $2 ]] || fail "Missing argument for $1"
            case "$1" in
                --build-dir) build=$2 ;;
                --identity) identity_option=$2 ;;
                --key-bits) requested_bits=$2 ;;
                --tools) tools=$2 ;;
            esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) fail "Unknown argument: $1" ;;
    esac
done
build=$(realpath -e -- "$build")
layer=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
supported_path "$build"
supported_path "$layer"
for config in local.conf bblayers.conf; do
    [[ -f $build/conf/$config ]] || fail "Expected an initialized build directory: missing conf/$config"
done
if [[ -z $tools ]]; then
    if [[ -f $build/workspace/sources/cst-tools/compulab-hab ]]; then
        tools="$build/workspace/sources/cst-tools/compulab-hab"
    else
        tools=$(command -v compulab-hab || true)
    fi
fi
[[ ! -d $tools ]] || tools="$tools/compulab-hab"
[[ -f $tools ]] || fail 'Standalone tools are missing; use --tools /path/to/cst-tools'
umask 077
exec {lock_fd}>>"$build/.hab-setup.lock"
flock -n "$lock_fd" || fail 'Another HAB setup process is running for this build directory'
work=$(mktemp -d "$build/.hab-setup-XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
args=(setup --directory "$build" --result "$work/identity.env")
[[ -z $identity_option ]] || args+=(--identity "$identity_option")
[[ -z $requested_bits ]] || args+=(--key-bits "$requested_bits")
bash "$tools" "${args[@]}"
source "$work/identity.env"
identity=$HAB_SETUP_IDENTITY
bits=$HAB_SETUP_BITS
layers="$build/conf/bblayers.conf"
awk '!/^[[:space:]]*#/' "$layers" > "$work/active-layers"
if grep -Fqx "$BEGIN_MARKER" "$layers" ||
    { ! grep -Fq "$layer" "$work/active-layers" &&
      ! grep -Fq 'sources/meta-compulab-hab' "$work/active-layers"; }; then
    printf 'BBLAYERS += "%s"\n' "$layer" > "$work/layers.body"
    update_config "$layers" "$work/layers.body"
fi
{
    printf 'require conf/distro/include/compulab-hab.inc\n'
    if [[ $identity != "$build/hab-identity" ]]; then
        printf 'COMPULAB_HAB_KEY_DIR = "%s"\n' "$identity"
    fi
    if [[ $bits != 2048 ]]; then
        printf 'COMPULAB_HAB_KEY_BITS = "%s"\n' "$bits"
    fi
} > "$work/local.body"
update_config "$build/conf/local.conf" "$work/local.body" 1
printf 'Configured noninteractive HABv4 signing in %s\n' "$build"
printf 'Build signed bootloader, kernel, FIT and public fuse values with: bitbake compulab-hab-artifacts\n'

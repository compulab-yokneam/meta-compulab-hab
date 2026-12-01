#!/bin/bash
# SPDX-License-Identifier: MIT
# Install NXP CST and configure a noninteractive HABv4 signing build.
set -euo pipefail
# Do not expose generated passphrases when invoked with bash -x.
set +x

readonly CST_URL='https://github.com/compulab-yokneam/cst-tools/raw/refs/heads/cst-4.0.1-devel/nxp/cst-4.0.1.tgz'
readonly CST_SHA256='7878bf7d2470eeae4f979d8f4ea2b2c73166d20f4e6fb3a4280d0bc194f7a85f'
readonly BEGIN_MARKER='# BEGIN compulab-hab setup'
readonly END_MARKER='# END compulab-hab setup'

fail() { printf 'setup-hab: %s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'EOF'
Usage: setup-hab.sh [--build-dir DIR] [--identity DIR] [--key-bits 2048|4096]

Install NXP CST 4.0.1 and enable HABv4 signing without input prompts.
The build directory defaults to $BUILDDIR, or the current directory.
Without --identity, generate hab-identity if absent, otherwise reuse it.
--identity reuses an existing identity without modifying its contents.
The RSA size is detected for existing identities; new identities default to 2048.
EOF
}

supported_path() {
    case "$1" in
        *[[:space:]]*|*\"*|*\'*|*\\*|*\$*|*\`*)
            fail "Signing paths cannot contain whitespace, quotes, backslashes, dollars or backticks: $1" ;;
    esac
}

# Commands consuming private keys always get a closed input stream. Diagnostic
# output stays in the private temporary directory and is removed on exit.
quiet() {
    "$@" </dev/null >"$work/command.log" 2>&1 || fail "$(basename "$1") failed"
}

install_cst() {
    local archive="$build/cst-4.0.1.tgz" member relative actual
    cst="$build/cst-4.0.1"
    if [[ ! -e $archive ]]; then
        command -v curl >/dev/null || fail 'Install curl to download CST'
        printf 'Downloading NXP CST 4.0.1\n'
        curl --fail --location --retry 2 --connect-timeout 20 --max-time 300 \
            --output "$work/cst-4.0.1.tgz" "$CST_URL"
        actual=$(sha256sum "$work/cst-4.0.1.tgz")
        [[ ${actual%% *} == "$CST_SHA256" ]] || fail 'Downloaded CST archive checksum mismatch'
        mv -- "$work/cst-4.0.1.tgz" "$archive"
    fi
    actual=$(sha256sum "$archive")
    [[ ${actual%% *} == "$CST_SHA256" ]] || fail "CST archive checksum mismatch: $archive"
    tar -tzf "$archive" > "$work/archive.list"
    while IFS= read -r member; do
        case "$member" in
            cst-4.0.1|cst-4.0.1/*) ;;
            *) fail 'Unexpected path in CST archive' ;;
        esac
        case "/$member/" in */../*) fail 'Unsafe path in CST archive' ;; esac
    done < "$work/archive.list"
    if [[ ! -e $cst && ! -L $cst ]]; then
        # Extract only the checksum-pinned package into a private staging area.
        tar --no-same-owner -xzf "$archive" -C "$work"
        mv -T -- "$work/cst-4.0.1" "$cst"
    fi
    for relative in linux64/bin/cst linux64/bin/srktool keys/hab4_pki_tree.sh; do
        tar -xOf "$archive" "cst-4.0.1/$relative" > "$work/bundled-file"
        cmp -s "$work/bundled-file" "$cst/$relative" || \
            fail "Installed CST file differs from the requested archive: $cst/$relative"
    done
    [[ -x $cst/linux64/bin/cst && -x $cst/linux64/bin/srktool ]] || \
        fail 'CST executables are missing or not executable'
}

cert_path() {
    local key_dir=$1 role=$2 key_size=$3 type=usr
    [[ $role != SRK* ]] || type=ca
    printf '%s/crts/%s_sha256_%s_65537_v3_%s_crt.pem\n' "$key_dir" "$role" "$key_size" "$type"
}

detect_bits() {
    local key_size
    local -a choices=()
    if [[ -n $requested_bits ]]; then
        printf '%s\n' "$requested_bits"
        return
    fi
    for key_size in 2048 4096; do
        [[ ! -f $(cert_path "$identity" CSF1_1 "$key_size") ]] || choices+=("$key_size")
    done
    [[ ${#choices[@]} == 1 ]] || fail 'Cannot determine identity key size; specify --key-bits 2048 or 4096'
    printf '%s\n' "${choices[0]}"
}

make_srk() {
    local key_dir=$1 key_size=$2 index certs=''
    for index in 1 2 3 4; do
        certs+="${certs:+,}$(cert_path "$key_dir" "SRK$index" "$key_size")"
    done
    quiet "$cst/linux64/bin/srktool" -h 4 -d sha256 -c "$certs" \
        -t "$work/table.bin" -e "$work/fuse.bin"
    [[ $(stat -c %s "$work/fuse.bin") == 32 ]] || fail 'Expected a 32-byte HABv4 SRK hash'
}

validate_identity() {
    local key_dir=$1 key_size=$2 role cert key password="$1/keys/key_pass.txt"
    [[ -s $password ]] || fail "Missing signing password file: $password"
    for role in SRK1 SRK2 SRK3 SRK4 CSF1_1 IMG1_1; do
        cert=$(cert_path "$key_dir" "$role" "$key_size")
        [[ -s $cert ]] || fail "Missing identity certificate: $cert"
        quiet openssl x509 -in "$cert" -checkend 0 -noout
        [[ $role != SRK* ]] || continue
        key="$key_dir/keys/$(basename "${cert%_crt.pem}")_key.pem"
        [[ -s $key ]] || fail "Missing signing key: $key"
        if ! openssl x509 -in "$cert" -pubkey -noout </dev/null 2>"$work/openssl.log" |
            openssl pkey -pubin -outform DER >"$work/cert-public.der" 2>>"$work/openssl.log"; then
            fail "Cannot read signing certificate public key: $role"
        fi
        openssl pkey -in "$key" -passin "file:$password" -pubout -outform DER \
            </dev/null >"$work/key-public.der" 2>"$work/openssl.log" || \
            fail "Cannot decrypt signing key: $role"
        cmp -s "$work/cert-public.der" "$work/key-public.der" || \
            fail "Certificate and private key do not match: $role"
        quiet openssl verify -partial_chain -CAfile "$(cert_path "$key_dir" SRK1 "$key_size")" "$cert"
    done
    make_srk "$key_dir" "$key_size"
    cmp -s "$key_dir/crts/SRK_1_2_3_4_table.bin" "$work/table.bin" || \
        fail "SRK certificates do not match the identity's signing table"
}

generate_identity() {
    local staging="$work/identity" secret
    [[ ! -e $identity && ! -L $identity ]] || fail "Refusing to overwrite identity: $identity"
    mkdir -m 0700 -p "$staging/keys" "$staging/crts"
    cp -a -- "$cst/ca" "$staging/ca"
    cp -- "$cst/keys/hab4_pki_tree.sh" "$staging/keys/"
    secret=$(openssl rand -hex 32)
    printf '%s\n%s\n' "$secret" "$secret" > "$staging/keys/key_pass.txt"
    unset secret
    openssl rand -hex 4 > "$staging/keys/serial"
    printf 'Generating a new %s-bit HABv4 identity\n' "$bits"
    quiet sh "$staging/keys/hab4_pki_tree.sh" -existing-ca n -kt rsa \
        -kl "$bits" -duration 10 -num-srk 4 -srk-ca y
    make_srk "$staging" "$bits"
    cp -- "$work/table.bin" "$staging/crts/SRK_1_2_3_4_table.bin"
    cp -- "$work/fuse.bin" "$staging/crts/SRK_1_2_3_4_fuse.bin"
    validate_identity "$staging" "$bits"
    find "$staging" -type f -exec chmod 0600 {} +
    mv -T -- "$staging" "$identity"
}

update_config() {
    local path=$1 body=$2 result="$work/config.new"
    awk -v first="$BEGIN_MARKER" -v last="$END_MARKER" -v body="$body" '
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
        !inside { print }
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
while [[ $# -gt 0 ]]; do
    case "$1" in
        --build-dir|--identity|--key-bits)
            [[ $# -ge 2 && -n $2 ]] || fail "Missing argument for $1"
            case "$1" in
                --build-dir) build=$2 ;;
                --identity) identity_option=$2 ;;
                --key-bits) requested_bits=$2 ;;
            esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) fail "Unknown argument: $1" ;;
    esac
done
case "$requested_bits" in ''|2048|4096) ;; *) fail '--key-bits must be 2048 or 4096' ;; esac
for tool in openssl flock realpath sha256sum tar awk grep cmp cp chmod find mktemp mv stat; do
    command -v "$tool" >/dev/null || fail "Required host command is missing: $tool"
done
build=$(realpath -e -- "$build")
layer=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
supported_path "$build"
supported_path "$layer"
for config in local.conf bblayers.conf; do
    [[ -f $build/conf/$config ]] || fail "Expected an initialized build directory: missing conf/$config"
done
if [[ -n $identity_option ]]; then
    [[ -d $identity_option ]] || fail "Existing identity directory is missing: $identity_option"
    identity=$(realpath -e -- "$identity_option")
else
    identity="$build/hab-identity"
fi
supported_path "$identity"
umask 077
exec {lock_fd}>>"$build/.hab-setup.lock"
flock -n "$lock_fd" || fail 'Another HAB setup process is running for this build directory'
work=$(mktemp -d "$build/.hab-setup-XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
install_cst
if [[ -e $identity || -L $identity ]]; then
    bits=$(detect_bits)
    validate_identity "$identity" "$bits"
    printf 'Reusing existing identity: %s\n' "$identity"
else
    bits=${requested_bits:-2048}
    generate_identity
fi
layers="$build/conf/bblayers.conf"
awk '!/^[[:space:]]*#/' "$layers" > "$work/active-layers"
if grep -Fqx "$BEGIN_MARKER" "$layers" ||
    { ! grep -Fq "$layer" "$work/active-layers" &&
      ! grep -Fq 'sources/meta-compulab-hab' "$work/active-layers"; }; then
    printf 'BBLAYERS += "%s"\n' "$layer" > "$work/layers.body"
    update_config "$layers" "$work/layers.body"
fi
key_dir=$identity
[[ $identity != "$build/hab-identity" ]] || key_dir='${TOPDIR}/hab-identity'
{
    printf 'COMPULAB_HAB_ENABLE = "1"\n'
    printf 'COMPULAB_HAB_KEY_DIR = "%s"\n' "$key_dir"
    printf 'COMPULAB_HAB_KEY_BITS = "%s"\n' "$bits"
    cat <<'EOF'
COMPULAB_HAB_CST = "${TOPDIR}/cst-4.0.1/linux64/bin/cst"
COMPULAB_HAB_SRKTOOL = "${TOPDIR}/cst-4.0.1/linux64/bin/srktool"
PREFERRED_VERSION_u-boot-compulab = "2026.04"
EOF
} > "$work/local.body"
update_config "$build/conf/local.conf" "$work/local.body"
printf 'Configured noninteractive HABv4 signing in %s\n' "$build"
printf 'Build signed bootloader, kernel and public fuse values with: bitbake compulab-hab-artifacts\n'

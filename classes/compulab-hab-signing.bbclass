# SPDX-License-Identifier: MIT
# Signing material is supplied by the build administrator, outside WORKDIR.
COMPULAB_HAB_ENABLE ?= "0"
COMPULAB_HAB_KEY_DIR ?= ""
COMPULAB_HAB_KEY_BITS ?= "2048"
COMPULAB_HAB_SRK_TABLE ?= "${COMPULAB_HAB_KEY_DIR}/crts/SRK_1_2_3_4_table.bin"
COMPULAB_HAB_CSF_CERT ?= "${COMPULAB_HAB_KEY_DIR}/crts/CSF1_1_sha256_${COMPULAB_HAB_KEY_BITS}_65537_v3_usr_crt.pem"
COMPULAB_HAB_IMG_CERT ?= "${COMPULAB_HAB_KEY_DIR}/crts/IMG1_1_sha256_${COMPULAB_HAB_KEY_BITS}_65537_v3_usr_crt.pem"
COMPULAB_HAB_CSF_PRIVATE_KEY ?= "${COMPULAB_HAB_KEY_DIR}/keys/CSF1_1_sha256_${COMPULAB_HAB_KEY_BITS}_65537_v3_usr_key.pem"
COMPULAB_HAB_IMG_PRIVATE_KEY ?= "${COMPULAB_HAB_KEY_DIR}/keys/IMG1_1_sha256_${COMPULAB_HAB_KEY_BITS}_65537_v3_usr_key.pem"
COMPULAB_HAB_PASSWORD_FILE ?= "${COMPULAB_HAB_KEY_DIR}/keys/key_pass.txt"
COMPULAB_HAB_CST ?= "${STAGING_BINDIR_NATIVE}/cst"
COMPULAB_HAB_SRKTOOL ?= "${STAGING_BINDIR_NATIVE}/srktool"

DEPENDS += "${@'imx-cst-native openssl-native' if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"
# Include external signing inputs in task signatures without fetching/copying keys.
COMPULAB_HAB_KEY_CHECKSUMS = "${@' '.join(d.getVar(v) + ':True' for v in ('COMPULAB_HAB_SRK_TABLE', 'COMPULAB_HAB_CSF_CERT', 'COMPULAB_HAB_IMG_CERT', 'COMPULAB_HAB_CSF_PRIVATE_KEY', 'COMPULAB_HAB_IMG_PRIVATE_KEY', 'COMPULAB_HAB_PASSWORD_FILE')) if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"
do_compile[file-checksums] += "${COMPULAB_HAB_KEY_CHECKSUMS}"

compulab_hab_setup() {
    [ "${COMPULAB_HAB_ENABLE}" = "1" ] || return 0
    [ -n "${COMPULAB_HAB_KEY_DIR}" ] || bbfatal "Set COMPULAB_HAB_KEY_DIR to your CST signing identity"
    case "${COMPULAB_HAB_KEY_DIR}${COMPULAB_HAB_CST}${COMPULAB_HAB_SRKTOOL}" in
        *[[:space:]]*|*\"*|*\'*) bbfatal "HAB identity and tool paths must not contain whitespace or quotes" ;;
    esac
    case "${COMPULAB_HAB_KEY_BITS}" in
        2048|4096) ;;
        *) bbfatal "COMPULAB_HAB_KEY_BITS must be 2048 or 4096" ;;
    esac
    for hab_input in \
        "${COMPULAB_HAB_SRK_TABLE}" "${COMPULAB_HAB_CSF_CERT}" \
        "${COMPULAB_HAB_IMG_CERT}" "${COMPULAB_HAB_CSF_PRIVATE_KEY}" \
        "${COMPULAB_HAB_IMG_PRIVATE_KEY}" "${COMPULAB_HAB_PASSWORD_FILE}"; do
        [ -s "$hab_input" ] || bbfatal "Missing HAB signing input: $hab_input"
    done
    [ -x "${COMPULAB_HAB_CST}" ] || bbfatal "Missing CST executable: ${COMPULAB_HAB_CST}"
    openssl x509 -in "${COMPULAB_HAB_CSF_CERT}" -noout >/dev/null || bbfatal "Invalid HAB CSF certificate"
    openssl x509 -in "${COMPULAB_HAB_IMG_CERT}" -noout >/dev/null || bbfatal "Invalid HAB image certificate"
    export SRK_TABLE="${COMPULAB_HAB_SRK_TABLE}"
    export CSF_KEY="${COMPULAB_HAB_CSF_CERT}"
    export IMG_KEY="${COMPULAB_HAB_IMG_CERT}"
    export CST="${COMPULAB_HAB_CST}"
    # Binman locates cst by name. Keep this wrapper free of key material.
    install -d "${B}/hab-tools"
    printf '#!/bin/sh\nexec "%s" "$@"\n' "${COMPULAB_HAB_CST}" > "${B}/hab-tools/cst"
    chmod 0755 "${B}/hab-tools/cst"
    export PATH="${B}/hab-tools:$PATH"
}

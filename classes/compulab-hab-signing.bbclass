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
COMPULAB_HAB_TOOL ?= "${STAGING_BINDIR_NATIVE}/compulab-hab"

DEPENDS += "${@'cst-tools-native' if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"
# Include external signing inputs in task signatures without fetching/copying keys.
COMPULAB_HAB_KEY_CHECKSUMS = "${@' '.join(d.getVar(v) + ':True' for v in ('COMPULAB_HAB_SRK_TABLE', 'COMPULAB_HAB_CSF_CERT', 'COMPULAB_HAB_IMG_CERT', 'COMPULAB_HAB_CSF_PRIVATE_KEY', 'COMPULAB_HAB_IMG_PRIVATE_KEY', 'COMPULAB_HAB_PASSWORD_FILE')) if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"
do_compile[file-checksums] += "${COMPULAB_HAB_KEY_CHECKSUMS}"

compulab_hab_check_uboot() {
    [ "${COMPULAB_HAB_ENABLE}" = "1" ] || return 0
    # Current U-Boot carries the former layer patch (324bb27b701c).
    # Reject older sources rather than silently building without that hook.
    grep -Fq 'spl: ERROR: binman FIT authentication failed' "${S}/arch/arm/mach-imx/spl.c" || \
        bbfatal "HAB requires U-Boot commit 324bb27b701c (binman embedded FIT authentication); update the U-Boot source branch"
    grep -Fq 'genimg_get_kernel_addr(argc ? argv[0] : NULL)' "${S}/cmd/bootm.c" || \
        bbfatal "HAB requires the U-Boot bootm selected-image authentication fix; update u-boot-compulab_v2026.04-imx8mp"
}

compulab_hab_setup() {
    [ "${COMPULAB_HAB_ENABLE}" = "1" ] || return 0
    export SRK_TABLE="${COMPULAB_HAB_SRK_TABLE}"
    export CSF_KEY="${COMPULAB_HAB_CSF_CERT}"
    export IMG_KEY="${COMPULAB_HAB_IMG_CERT}"
    export CST="${COMPULAB_HAB_CST}"
    export SRKTOOL="${COMPULAB_HAB_SRKTOOL}"
    export HAB_KEY_BITS="${COMPULAB_HAB_KEY_BITS}"
    export HAB_CSF_PRIVATE_KEY="${COMPULAB_HAB_CSF_PRIVATE_KEY}"
    export HAB_IMG_PRIVATE_KEY="${COMPULAB_HAB_IMG_PRIVATE_KEY}"
    export HAB_PASSWORD_FILE="${COMPULAB_HAB_PASSWORD_FILE}"
    bash "${COMPULAB_HAB_TOOL}" --identity "${COMPULAB_HAB_KEY_DIR}" prepare \
        "${B}/hab.env" "${B}/hab-tools"
    . "${B}/hab.env"
}

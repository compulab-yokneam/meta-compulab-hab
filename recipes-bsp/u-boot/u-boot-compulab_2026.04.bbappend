FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
inherit compulab-hab-signing

SRC_URI:append = "${@' file://compulab-hab.cfg file://0001-imx-compulab-authenticate-binman-embedded-FIT.patch' if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"

do_compile:prepend () {
    compulab_hab_setup
}

do_compile:append () {
    if [ "${COMPULAB_HAB_ENABLE}" = "1" ]; then
        for hab_config in ${UBOOT_MACHINE}; do
            for hab_type in ${UBOOT_CONFIG}; do
                hab_build="${B}/$hab_config-$hab_type"
                [ -d "$hab_build" ] || continue
                compulab_hab_check_binman "$hab_build"
            done
        done
    fi
}

compulab_hab_check_binman() {
    hab_build="$1"
    grep -qx 'CONFIG_IMX_HAB=y' "$hab_build/.config" || bbfatal "HAB is disabled in $hab_build"
    for hab_stage in 0 1; do
        [ -s "$hab_build/nxp.csf-output-blob.section.nxp-imx8mcst@$hab_stage" ] || \
            bbfatal "Binman did not produce the stage $hab_stage CST signature in $hab_build"
    done
}

do_deploy:append () {
    if [ "${COMPULAB_HAB_ENABLE}" = "1" ]; then
        install -m 0644 "${KCONFIG_CONFIG_ROOTDIR}/flash.bin" "${DEPLOYDIR}/flash.bin.signed"
        install -d "${DEPLOYDIR}/hab/binman"
        for hab_file in "${KCONFIG_CONFIG_ROOTDIR}"/nxp.csf-* "${KCONFIG_CONFIG_ROOTDIR}"/nxp.cst-input-data.*; do
            [ -f "$hab_file" ] && install -m 0644 "$hab_file" "${DEPLOYDIR}/hab/binman/"
        done
        install -m 0644 "${KCONFIG_CONFIG_ROOTDIR}/u-boot-spl-mkimage.signed.bin" "${DEPLOYDIR}/hab/binman/"
        install -m 0644 "${KCONFIG_CONFIG_ROOTDIR}/u-boot-fit.signed.bin" "${DEPLOYDIR}/hab/binman/"
    fi
}

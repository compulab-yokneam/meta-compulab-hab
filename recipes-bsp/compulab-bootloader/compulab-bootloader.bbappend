FILESEXTRAPATHS:prepend := "${THISDIR}/../u-boot/files:"
inherit compulab-hab-signing
SRC_URI:append = "${@' file://compulab-hab.cfg file://0001-imx-compulab-authenticate-binman-embedded-FIT.patch' if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"

# This recipe configures its family matrix inside do_compile, so apply the
# security fragment after each target rather than using UBOOT_CONFIG_FRAGMENTS.
compulab_compile_machine() {
    machine="$1"
    build_dir="${B}/${machine}"

    oe_runmake -C "${S}" O="${build_dir}" \
        compulab-imx8mp_defconfig "${machine}.config"
    if [ "${COMPULAB_HAB_ENABLE}" = "1" ]; then
        (cd "${build_dir}"; ${S}/scripts/kconfig/merge_config.sh -m .config "${UNPACKDIR}/compulab-hab.cfg")
    fi
    sed -i '/^CONFIG_LOCALVERSION=/d' "${build_dir}/.config"
    printf '%s\n' "CONFIG_LOCALVERSION=\"-${CL_RELEASE}\"" >> "${build_dir}/.config"
    oe_runmake -C "${S}" O="${build_dir}" olddefconfig
    oe_runmake -C "${S}" O="${build_dir}" flash.bin-with-env

    for output in flash.bin flash.bin-with-env u-boot-initial-env; do
        [ -s "${build_dir}/$output" ] || bbfatal "Missing $machine output: $output"
    done
    if [ "${COMPULAB_HAB_ENABLE}" = "1" ]; then
        bash "${COMPULAB_HAB_TOOL}" check-bootloader "$build_dir"
    fi
}

do_compile:prepend () {
    compulab_hab_setup
}

do_deploy:append () {
    if [ "${COMPULAB_HAB_ENABLE}" = "1" ]; then
        for machine in ${COMPULAB_BOOTLOADER_MACHINES}; do
            install -m 0644 "${B}/$machine/flash.bin" \
                "${DEPLOYDIR}/${PN}/mfg/$machine/flash.bin.signed"
            install -d "${DEPLOYDIR}/${PN}/mfg/$machine/hab"
            for hab_file in "${B}/$machine"/nxp.csf-* "${B}/$machine"/nxp.cst-input-data.*; do
                [ -f "$hab_file" ] && install -m 0644 "$hab_file" "${DEPLOYDIR}/${PN}/mfg/$machine/hab/"
            done
            bash "${COMPULAB_HAB_TOOL}" export-layout "${B}/$machine" \
                "${DEPLOYDIR}/${PN}/mfg/$machine/hab/layout"
        done
    fi
}

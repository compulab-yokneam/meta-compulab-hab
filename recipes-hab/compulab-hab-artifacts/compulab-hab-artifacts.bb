SUMMARY = "CompuLab i.MX8MP HABv4 signed bootloader, kernel and FIT artifacts"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = ""
S = "${UNPACKDIR}"
B = "${WORKDIR}/build"
inherit deploy compulab-hab-signing

DEPENDS += "bash-native coreutils-native"
PACKAGE_ARCH = "${MACHINE_ARCH}"
COMPATIBLE_MACHINE = "(compulab-mx8mp)"
COMPULAB_HAB_KERNEL_ADDRESS ?= "0x40400000"
COMPULAB_HAB_KERNEL_IMAGE ?= "${DEPLOY_DIR_IMAGE}/Image"
COMPULAB_HAB_FIT_IMAGE ?= "${@os.path.join(d.getVar('DEPLOY_DIR_IMAGE'), d.getVar('KERNEL_DEPLOYSUBDIR') or '', 'fitImage') if d.getVar('COMPULAB_FITIMAGE') == '1' else ''}"
COMPULAB_HAB_FIT_ADDRESS ?= "0x48000000"
COMPULAB_HAB_FIT_DEPENDS ?= "${@'linux-yocto-fitimage:do_deploy' if d.getVar('COMPULAB_FITIMAGE') == '1' else ''}"
do_compile[depends] += "u-boot-compulab:do_deploy virtual/kernel:do_deploy"
do_compile[depends] += "${COMPULAB_HAB_FIT_DEPENDS}"
# Generated FITs are tracked through their producer task. Existing external
# inputs need a content checksum so replacing the file triggers re-signing.
do_compile[file-checksums] += "${@d.getVar('COMPULAB_HAB_FIT_IMAGE') + ':True' if d.getVar('COMPULAB_HAB_FIT_IMAGE') and not d.getVar('COMPULAB_HAB_FIT_DEPENDS') else ''}"
do_compile[cleandirs] = "${B}"
COMPULAB_HAB_SRK_CERT_CHECKSUMS = "${@' '.join('%s/crts/SRK%d_sha256_%s_65537_v3_ca_crt.pem:True' % (d.getVar('COMPULAB_HAB_KEY_DIR'), n, d.getVar('COMPULAB_HAB_KEY_BITS')) for n in range(1, 5)) if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"
do_compile[file-checksums] += "${COMPULAB_HAB_SRK_CERT_CHECKSUMS}"

do_compile() {
    [ "${COMPULAB_HAB_ENABLE}" = "1" ] || bbfatal "Set COMPULAB_HAB_ENABLE = 1 to build signed artifacts"
    compulab_hab_setup
    install -m 0644 "${DEPLOY_DIR_IMAGE}/flash.bin.signed" "${B}/flash.bin.signed"
    bash "${COMPULAB_HAB_TOOL}" kernel "${COMPULAB_HAB_KERNEL_IMAGE}" "${B}/Image.signed" "${COMPULAB_HAB_KERNEL_ADDRESS}"
    if [ -n "${COMPULAB_HAB_FIT_IMAGE}" ]; then
        bash "${COMPULAB_HAB_TOOL}" fit "${COMPULAB_HAB_FIT_IMAGE}" "${B}/fitImage.signed" "${COMPULAB_HAB_FIT_ADDRESS}"
    fi
    bash "${COMPULAB_HAB_TOOL}" fuses "${COMPULAB_HAB_KEY_DIR}" "${B}/fuses"
}

do_deploy() {
    for hab_file in Image.signed Image.signed.data Image.signed.csf.txt Image.signed.csf.bin hab_auth_img.cmd; do
        install -m 0644 "${B}/$hab_file" "${DEPLOYDIR}/$hab_file"
    done
    if [ -n "${COMPULAB_HAB_FIT_IMAGE}" ]; then
        for hab_file in fitImage.signed fitImage.signed.data fitImage.signed.csf.txt fitImage.signed.csf.bin hab_auth_fit.cmd; do
            install -m 0644 "${B}/$hab_file" "${DEPLOYDIR}/$hab_file"
        done
    fi
    for hab_file in SRK_1_2_3_4_table.bin SRK_1_2_3_4_fuse.bin fuse.out; do
        install -m 0644 "${B}/fuses/$hab_file" "${DEPLOYDIR}/$hab_file"
    done
}
addtask deploy after do_compile before do_build

do_install() {
    install -d "${D}/boot"
    install -m 0644 "${B}/Image.signed" "${D}/boot/Image.signed"
    install -m 0644 "${B}/hab_auth_img.cmd" "${D}/boot/hab_auth_img.cmd"
    install -m 0644 "${B}/flash.bin.signed" "${D}/boot/flash.bin.signed"
    install -m 0644 "${B}/fuses/fuse.out" "${D}/boot/fuse.out"
    if [ -n "${COMPULAB_HAB_FIT_IMAGE}" ]; then
        install -m 0644 "${B}/fitImage.signed" "${D}/boot/fitImage.signed"
        install -m 0644 "${B}/hab_auth_fit.cmd" "${D}/boot/hab_auth_fit.cmd"
    fi
}
FILES:${PN} += "/boot/Image.signed /boot/hab_auth_img.cmd /boot/flash.bin.signed /boot/fuse.out /boot/fitImage.signed /boot/hab_auth_fit.cmd"
RDEPENDS:${PN} += "cst-tools"

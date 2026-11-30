SUMMARY = "CompuLab i.MX8MP HABv4 signed artifacts and shell helpers"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://compulab-hab"
S = "${UNPACKDIR}"
B = "${WORKDIR}/build"
inherit deploy compulab-hab-signing

DEPENDS += "bash-native coreutils-native"
PACKAGE_ARCH = "${MACHINE_ARCH}"
COMPATIBLE_MACHINE = "(compulab-mx8mp)"
COMPULAB_HAB_KERNEL_ADDRESS ?= "0x40400000"
COMPULAB_HAB_KERNEL_IMAGE ?= "${DEPLOY_DIR_IMAGE}/Image"
do_compile[depends] += "u-boot-compulab:do_deploy virtual/kernel:do_deploy"
COMPULAB_HAB_SRK_CERT_CHECKSUMS = "${@' '.join('%s/crts/SRK%d_sha256_%s_65537_v3_ca_crt.pem:True' % (d.getVar('COMPULAB_HAB_KEY_DIR'), n, d.getVar('COMPULAB_HAB_KEY_BITS')) for n in range(1, 5)) if d.getVar('COMPULAB_HAB_ENABLE') == '1' else ''}"
do_compile[file-checksums] += "${COMPULAB_HAB_SRK_CERT_CHECKSUMS}"

do_compile() {
    [ "${COMPULAB_HAB_ENABLE}" = "1" ] || bbfatal "Set COMPULAB_HAB_ENABLE = 1 to build signed artifacts"
    compulab_hab_setup
    install -m 0644 "${DEPLOY_DIR_IMAGE}/flash.bin.signed" "${B}/flash.bin.signed"
    export SRKTOOL="${COMPULAB_HAB_SRKTOOL}"
    export HAB_KEY_BITS="${COMPULAB_HAB_KEY_BITS}"
    bash "${S}/compulab-hab" kernel "${COMPULAB_HAB_KERNEL_IMAGE}" "${B}/Image.signed" "${COMPULAB_HAB_KERNEL_ADDRESS}"
    bash "${S}/compulab-hab" fuses "${COMPULAB_HAB_KEY_DIR}" "${B}/fuses"
}

do_deploy() {
    for hab_file in Image.signed Image.signed.data Image.signed.csf.txt Image.signed.csf.bin hab_auth_img.cmd; do
        install -m 0644 "${B}/$hab_file" "${DEPLOYDIR}/$hab_file"
    done
    for hab_file in SRK_1_2_3_4_table.bin SRK_1_2_3_4_fuse.bin fuse.out; do
        install -m 0644 "${B}/fuses/$hab_file" "${DEPLOYDIR}/$hab_file"
    done
}
addtask deploy after do_compile before do_build

do_install() {
    install -d "${D}${bindir}" "${D}/boot"
    install -m 0755 "${S}/compulab-hab" "${D}${bindir}/compulab-hab"
    install -m 0644 "${B}/Image.signed" "${D}/boot/Image.signed"
    install -m 0644 "${B}/hab_auth_img.cmd" "${D}/boot/hab_auth_img.cmd"
    install -m 0644 "${B}/flash.bin.signed" "${D}/boot/flash.bin.signed"
    install -m 0644 "${B}/fuses/fuse.out" "${D}/boot/fuse.out"
}
FILES:${PN} += "/boot/Image.signed /boot/hab_auth_img.cmd /boot/flash.bin.signed /boot/fuse.out"
RDEPENDS:${PN} += "bash coreutils imx-cst"

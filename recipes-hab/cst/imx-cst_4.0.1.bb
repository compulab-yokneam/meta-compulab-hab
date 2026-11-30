SUMMARY = "i.MX code signing tool"
DESCRIPTION = "Code signing support that integrates the HABv4 and AHAB library for i.MX processors"
LICENSE = "BSD-3-Clause & Apache-2.0"
LIC_FILES_CHKSUM = " \
    file://COPYING;md5=dc56c17219895403ffc9aea66e228c8c \
    file://licenses/LICENSE.openssl;md5=3441526b1df5cc01d812c7dfc218cea6 \
"

SRC_URI = "https://github.com/compulab-yokneam/cst-tools/raw/refs/heads/cst-${PV}-devel/nxp/cst-${PV}.tgz"
SRC_URI[sha256sum] = "7878bf7d2470eeae4f979d8f4ea2b2c73166d20f4e6fb3a4280d0bc194f7a85f"

S = "${UNPACKDIR}/cst-${PV}"
OECMAKE_SOURCEPATH = "${S}/src"

DEPENDS = "bison-native flex-native openssl"

inherit cmake

# Build the same tools as imx-cst, without the additional CST 4.x tools or
# their optional dependencies. Use Yocto's shared OpenSSL rather than the
# vendor build system's preferred static libraries.
# Retain Yocto's warning policy instead of promoting every vendor warning
# (including fortified-libc unused-result diagnostics) to an error.
EXTRA_OECMAKE = " \
    --compile-no-warning-as-error \
    -DCST_WITH_OPENSSL=ON \
    -DCST_WITH_PKCS11=OFF \
    -DCST_WITH_PQC=OFF \
    -DOPENSSL_CRYPTO_LIBRARY=${STAGING_LIBDIR}/libcrypto.so \
    -DOPENSSL_SSL_LIBRARY=${STAGING_LIBDIR}/libssl.so \
    -DBUILD_CST=ON \
    -DBUILD_SRKTOOL=ON \
    -DBUILD_HAB_CSF_PARSER=ON \
    -DBUILD_XHAB_PKI_TREE=OFF \
    -DBUILD_CONVLB=OFF \
    -DBUILD_MAC_DUMP=OFF \
    -DBUILD_AHAB_SIGNED_MESSAGE=OFF \
    -DBUILD_AHAB_SPLIT_CONTAINER=OFF \
    -DBUILD_IMAGE_VERIFIER=OFF \
    -DBUILD_HAB_LOG_PARSER=OFF \
    -DBUILD_AHAB_SIGBLK_PARSER=OFF \
    -DBUILD_HAB_SRKTOOL_SCRIPTS=OFF \
"

# Bison and Flex embed absolute paths in generated #line directives. Compiler
# prefix maps fix DWARF paths, but not the source copied into the debug package.
do_compile:append() {
    for generated in cst_parser.c cst_parser.h cst_lexer.c; do
        sed -i -e '/^#line /s|${B}/||g' -e '/^#line /s|${S}/||g' \
            ${B}/lib/front_end/$generated
    done
}

# Install only the three executables provided by imx-cst_3.4.1.bb. The parser
# was renamed upstream in CST 4.x; keep its existing packaged command name.
do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${B}/bin/cst ${D}${bindir}/cst
    install -m 0755 ${B}/bin/srktool ${D}${bindir}/srktool
    install -m 0755 ${B}/bin/hab_csf_parser ${D}${bindir}/csf_parser
}

BBCLASSEXTEND = "native nativesdk"

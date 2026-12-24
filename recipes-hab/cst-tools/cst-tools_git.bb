SUMMARY = "CompuLab standalone Bash HABv4 signing tools"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://imx8/tools/LICENSE;md5=31564656c53e1c1aaee2e2cf848c1bfc"

CST_TOOLS_BRANCH ?= "cst-4.0.1-2026.04"
SRC_URI = "git://github.com/compulab-yokneam/cst-tools;protocol=https;branch=${CST_TOOLS_BRANCH}"
SRCREV = "${AUTOREV}"
PV = "1.0+git"
S = "${UNPACKDIR}/git"

DEPENDS = "bash coreutils openssl dtc imx-cst"
RDEPENDS:${PN} = "bash coreutils openssl-bin dtc imx-cst util-linux-flock tar gawk grep diffutils findutils curl"
RDEPENDS:${PN}:class-native = ""

do_configure[noexec] = "1"
do_compile[noexec] = "1"
do_install() {
    install -d "${D}${bindir}" "${D}${libexecdir}/cst-tools"
    install -m 0755 "${S}/imx8/tools/compulab-hab" "${D}${libexecdir}/cst-tools/"
    install -m 0755 "${S}/imx8/tools/compulab-hab-setup" "${D}${libexecdir}/cst-tools/"
    cat > "${D}${bindir}/compulab-hab" <<'EOF'
#!/bin/bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/../libexec/cst-tools" && pwd -P)
exec bash "$root/compulab-hab" "$@"
EOF
    chmod 0755 "${D}${bindir}/compulab-hab"
}
FILES:${PN} += "${libexecdir}/cst-tools"
BBCLASSEXTEND = "native nativesdk"

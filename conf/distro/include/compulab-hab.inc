# CompuLab HABv4 signing and deployment, including the Linux FIT image.
# scripts/setup-hab.sh prepares the identity and adds this include to local.conf.
require conf/distro/include/compulab-fitimage.inc

COMPULAB_HAB_ENABLE = "1"
PREFERRED_VERSION_u-boot-compulab = "2026.04"

# Build-relative defaults; external identities and tool paths may override them.
COMPULAB_HAB_KEY_DIR ?= "${TOPDIR}/hab-identity"
COMPULAB_HAB_KEY_BITS ?= "2048"
COMPULAB_HAB_CST ?= "${TOPDIR}/cst-4.0.1/linux64/bin/cst"
COMPULAB_HAB_SRKTOOL ?= "${TOPDIR}/cst-4.0.1/linux64/bin/srktool"

# FAT expands the Image/kernel and flash.bin symlink aliases into copies.
# Allow space for those copies alongside the raw and signed Image/FIT files.
WKS_BOOT_SIZE = "256M"

# Include signed artifacts in the root filesystem and the Wic boot partition.
CORE_IMAGE_EXTRA_INSTALL:append:compulab-mx8mp = " compulab-hab-artifacts"
IMAGE_BOOT_FILES:append:compulab-mx8mp = " fitImage.signed hab_auth_fit.cmd"
WKS_FILE_DEPENDS:append:compulab-mx8mp = " compulab-hab-artifacts"

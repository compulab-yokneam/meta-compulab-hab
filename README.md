# meta-compulab-hab

HABv4 signing for CompuLab i.MX8MP boards using Wrynose and
`u-boot-compulab` 2026.04. SPL and the embedded FIT are signed by U-Boot's
binman implementation. Shell tasks provide the Yocto integration, kernel
signing and SRK fuse-value export.

## Enable Wrynose signing

From an initialized build environment, run:

```sh
bash ../sources/meta-compulab-hab/scripts/setup-hab.sh --build-dir "$BUILDDIR"
```

The setup command runs without terminal input. It:

- Downloads the specified NXP CST 4.0.1 archive from the CompuLab
  `cst-tools` repository, checks its pinned SHA-256, and installs it at
  `${BUILDDIR}/cst-4.0.1`.
- Creates `${BUILDDIR}/hab-identity` when it does not already exist, using
  NXP's HABv4 PKI generator in command-line mode. The default is four RSA
  2048-bit SRK CA certificates, their CSF/image signing certificates, and a
  ten-year certificate lifetime. `--key-bits 4096` selects RSA 4096 instead.
- Generates a random private-key passphrase and stores it in
  `hab-identity/keys/key_pass.txt` with owner-only access. No password entry
  is needed during generation or signing.
- Generates the public SRK table and 32-byte fuse hash, and validates the
  certificates, signing keys, and table before changing build configuration.
- Adds this layer to `conf/bblayers.conf` and configures HAB signing,
  external NXP CST/srktool paths, and U-Boot 2026.04 in `conf/local.conf`.
  Original configuration files are backed up with a `.before-hab` suffix.

Repeated runs reuse the existing default identity and update the same marked
configuration blocks. An incomplete or inconsistent identity causes an error;
it is never silently replaced. Keys remain separate from the CST installation
and recipe work/deploy directories. Preserve the identity directory, including
its passphrase file, for subsequent builds with the same signing identity.

To use an existing identity instead of generating keys, supply its directory:

```sh
bash ../sources/meta-compulab-hab/scripts/setup-hab.sh \
    --build-dir "$BUILDDIR" --identity /absolute/path/to/cst-identity
```

This detects RSA 2048/4096 from the signing certificate filenames, validates
the identity, and configures it without modifying its keys or passphrase.
No input prompts are used in either mode. The setup command uses Bash,
OpenSSL, curl, GNU tar/coreutils, awk, grep, and `flock`, plus the libraries
required by the supplied Linux x86-64 CST binaries.
It does not require Python; the optional integration tests use Python 3.
The layer depends on `meta-oe` and `meta-bsp-imx8mp`.

The generated configuration uses these settings (tool paths are shown below):

```bitbake
COMPULAB_HAB_ENABLE = "1"
COMPULAB_HAB_KEY_DIR = "${TOPDIR}/hab-identity"
COMPULAB_HAB_KEY_BITS = "2048"
PREFERRED_VERSION_u-boot-compulab = "2026.04"
```

Use an existing HABv4 identity, with matching files arranged as follows:

```text
cst-identity/
  crts/
    SRK_1_2_3_4_table.bin
    SRK1_sha256_2048_65537_v3_ca_crt.pem
    SRK2_sha256_2048_65537_v3_ca_crt.pem
    SRK3_sha256_2048_65537_v3_ca_crt.pem
    SRK4_sha256_2048_65537_v3_ca_crt.pem
    CSF1_1_sha256_2048_65537_v3_usr_crt.pem
    IMG1_1_sha256_2048_65537_v3_usr_crt.pem
  keys/
    CSF1_1_sha256_2048_65537_v3_usr_key.pem
    IMG1_1_sha256_2048_65537_v3_usr_key.pem
    key_pass.txt
```

For a 4096-bit identity, set `COMPULAB_HAB_KEY_BITS = "4096"` and use the
corresponding filenames. Preserve CST's `crts/` and `keys/` layout so CST can
locate the private keys associated with the certificates. The current
binman template selects the first SRK (source index 0).

The setup command selects the downloaded NXP CST package explicitly:

```bitbake
COMPULAB_HAB_CST = "${TOPDIR}/cst-4.0.1/linux64/bin/cst"
COMPULAB_HAB_SRKTOOL = "${TOPDIR}/cst-4.0.1/linux64/bin/srktool"
```

Without these overrides, the signing class uses `imx-cst-native`. This layer
provides a CST 4.0.1 recipe for that signer, with target, native, and SDK
variants. It installs `cst`, `srktool`, and `csf_parser`, matching the existing
meta-oe package command names.

The key directory and CST executable paths must not contain spaces, quotes
or newlines. Signing keys stay on the build host; they are not fetched into
recipe sources, copied into deploy artifacts, or installed in target packages.
The external signing inputs contribute to task checksums. When replacing an
externally installed CST executable, force a rebuild of the signing recipes.

## Build the signed bootloader

```sh
bitbake u-boot-compulab
```

The selected machine's standard `/boot/flash.bin`, deployed `flash.bin`,
`imx-boot` alias and UUU-tagged boot container now contain the signed SPL
and signed FIT. `flash.bin.signed` is also deployed as an explicit signing
artifact. The initial environment remains generated and packaged by the
standard U-Boot recipe.

Under `tmp/deploy/images/${MACHINE}/`:

| Output | Contents |
|---|---|
| `flash.bin.signed` | Complete signed boot container |
| `hab/binman/u-boot-spl-mkimage.signed.bin` | Signed SPL and DDR firmware |
| `hab/binman/u-boot-fit.signed.bin` | Signed FIT containing U-Boot, DTB, ATF and included TEE |
| `hab/binman/nxp.csf-config-txt.*` | Generated CST configurations |
| `hab/binman/nxp.cst-input-data.*` | Exact data supplied to CST |
| `hab/binman/nxp.csf-output-blob.*` | Generated CSF signatures |

Binman signs the FIT metadata and embedded payloads together. There is no
separate `csf_fit_fdt.txt`, no external FIT offset adjustment and no manual
signature insertion into `flash.bin`. Both CST outputs are checked after
compilation so a missing signer cannot silently produce an unsigned image.

The layer also supplies a CompuLab-specific SPL patch. It loads the embedded
FIT at `CONFIG_SPL_LOAD_FIT_ADDRESS`, validates its IVT pointers and calls HAB
before extracting any payload. This replaces the older external-FIT header
hash/signature expectation for CompuLab i.MX8MP targets only. Invalid IVT pointers are rejected before loading payloads. Authentication
failure is fatal on closed devices. NXP's HAB API preserves its normal
permissive behavior on open devices, so inspect `hab_status` when testing
on an open device. Other targets retain their existing authentication path.

For the optional family firmware bundle:

```sh
bitbake compulab-bootloader
```

All selected `COMPULAB_BOOTLOADER_MACHINES` are signed, including each
`flash.bin-with-env` container. Existing compressed and manufacturing output
names are retained. Each machine also gets `flash.bin.signed` and CST input
files under `compulab-bootloader/mfg/<machine>/`.

## Kernel signing and SRK fuse values

```sh
bitbake compulab-hab-artifacts
```

This builds the signed bootloader and kernel dependencies, signs the raw
ARM64 kernel Image and exports the matching SRK hash. It does not regenerate
keys. The generated SRK table is checked against the configured signing table
before fuse values are exported.

Additional deployment outputs:

| Output | Contents |
|---|---|
| `Image.signed` | Padded kernel, IVT and CSF |
| `Image.signed.data` | Kernel signing input, including IVT |
| `Image.signed.csf.txt` | Kernel CST configuration |
| `Image.signed.csf.bin` | Kernel CSF signature |
| `hab_auth_img.cmd` | Authentication command with address, size and IVT offset |
| `SRK_1_2_3_4_table.bin` | Checked public SRK table |
| `SRK_1_2_3_4_fuse.bin` | 32-byte SRK table hash |
| `fuse.out` | Text showing i.MX8MP SRK_HASH fuse-programming commands |

No fuse commands are executed by the layer or helper. `fuse.out` describes
SRK_HASH only; it does not close the device.

The kernel load address defaults to `0x40400000`, matching the common
CompuLab defconfig. Override it before signing if your boot flow loads the
kernel elsewhere:

```bitbake
COMPULAB_HAB_KERNEL_ADDRESS = "0x40400000"
```

The helper accepts an uncompressed ARM64 `Image` and places the IVT at the
4 KiB aligned `image_size` from its header, matching U-Boot's `booti`
authentication path. This runtime size can exceed the file length because
it includes BSS. The gap is zero padded before signing; the Image header
is preserved. Old Images with a zero size use `booti`'s 16 MiB fallback.
Regenerate older `Image.signed` files made using only the file length as
the IVT offset before using automatic authentication in `booti`.

Load `Image.signed` at that address, run the command shown in
`hab_auth_img.cmd`, and boot only if authentication succeeds. For example,
with the DTB already loaded at `${fdt_addr_r}`:

```text
if load mmc ${mmcdev}:${mmcpart} 0x40400000 Image.signed; then
    if hab_auth_img 0x40400000 ${filesize} <IVT-offset-from-hab_auth_img.cmd>; then
        booti 0x40400000 - ${fdt_addr_r}
    fi
fi
```

The existing BSP boot command is not replaced automatically. The raw-kernel
signature covers the kernel, not a separately loaded Linux DTB, overlays or
initramfs. UEFI/GRUB signing is outside the scope of this integration.

Optionally install the shell helper and signed kernel into an image:

```bitbake
IMAGE_INSTALL:append = " compulab-hab-artifacts"
```

The package installs `/usr/bin/compulab-hab`, `/boot/Image.signed`,
`/boot/hab_auth_img.cmd`, `/boot/flash.bin.signed`, and `/boot/fuse.out`;
it contains no signing keys. `fuse.out` is installed as a text file and is
not executed.

## Standalone shell helper

The helper is at
`recipes-hab/compulab-hab-artifacts/files/compulab-hab`. It uses Bash, coreutils, CST
and srktool. To use the same signing identity outside BitBake:

```sh
export CST_DIR=/absolute/path/to/cst-identity
export SRK_TABLE="$CST_DIR/crts/SRK_1_2_3_4_table.bin"
export CSF_KEY="$CST_DIR/crts/CSF1_1_sha256_2048_65537_v3_usr_crt.pem"
export IMG_KEY="$CST_DIR/crts/IMG1_1_sha256_2048_65537_v3_usr_crt.pem"
export PATH="/absolute/path/to/cst/linux64/bin:$PATH"

./recipes-hab/compulab-hab-artifacts/files/compulab-hab kernel Image Image.signed 0x40400000
./recipes-hab/compulab-hab-artifacts/files/compulab-hab fuses "$CST_DIR" ./fuses
```

Set `HAB_KEY_BITS=4096` when exporting fuse values for a 4096-bit identity.
CST configuration paths refer to the signing inputs at build time; keep
`Image.signed.data` and update the configuration's path if re-signing it
from another directory.

## Host checks

From this layer's directory:

```sh
./tests/test-hab.sh
./tests/test-layer-config.py
./tests/test-setup-hab.py "$BUILDDIR/cst-4.0.1"
./tests/test-spl-hab.py /path/to/unpatched/u-boot-compulab-2026.04
```

The setup integration test uses the deployed NXP CST archive and tools to
check unattended key generation, identity reuse, configuration idempotence,
invalid-identity rejection and real signing with encrypted keys. Its temporary
identity is removed after testing.

The shell tests check signed-image layout and reject missing signing inputs,
failed/empty/oversized CST results and mismatched SRK tables. The SPL test
compiles the patched production pre-load hook with a mocked HAB ROM API to
check staging, size limits, IVT validation and reported authentication failure.
The layer-configuration test uses a sibling `bitbake` checkout.

Builds and host checks do not replace authentication and boot validation on
the target board.

#!/usr/bin/env bash
# Build OrangeFox R12 for Xiaomi Blossom with the Nadeko NoKSU kernel.
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: ./build-orangefox.sh [--upload]

Sync OrangeFox 12.1 and build recovery for Blossom. The workspace defaults to
../orangefox-r12-nadeko, next to the Nadeko checkout. Requires repo, git,
OrangeFox's Android build host dependencies, unzip, and the Nadeko build
dependencies. The first run downloads the sources and Neutron Clang.

ORANGEFOX_DIR       Recovery workspace (reused across runs).
KERNEL_OUT_DIR      Nadeko output directory (default: workspace/kernel-out).
KERNEL_BOOT_DIR     Reuse Image.gz and dts/mediatek/mt6765.dtb from an
                    existing Nadeko build instead of building the kernel.
JOBS                Build parallelism (default: 12).
RBE_ENV_FILE        Optional trusted Bash file with RBE server settings.
RBE_DIR             RBE client directory with bootstrap, reproxy and rewrapper.
USE_CCACHE=0        Disable ccache. Enabled by default when installed.
RELEASE_REPO        Repository for --upload (default: xc112lg/Nadeko-kernel).
RELEASE_TAG         Tag for --upload (default: includes recovery ZIP checksum).
HELP
}

upload=false
case ${1:-} in
    --upload) upload=true; shift ;;
    -h|--help) usage; exit 0 ;;
esac
if (( $# )); then
    usage >&2
    exit 2
fi
if "$upload"; then
    gh auth status --hostname github.com
fi

kernel_source=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
workspace=$(realpath -m -- "${ORANGEFOX_DIR:-$kernel_source/../orangefox-r12-nadeko}")
case "$workspace/" in
    "$kernel_source/"*) printf 'Choose a workspace outside the Nadeko checkout.\n' >&2; exit 1 ;;
esac
mkdir -p -- "$workspace"
exec 9>"$workspace/.orangefox-build.lock"
flock 9

sync_tools="$workspace/.orangefox-sync"
device="$workspace/device/xiaomi/blossom"
clone_at() {
    local url=$1 revision=$2 path=$3
    if [[ ! -d "$path/.git" ]]; then
        git init -q "$path"
    fi
    if ! git -C "$path" rev-parse --verify HEAD >/dev/null 2>&1; then
        git -C "$path" fetch --depth=1 "$url" "$revision"
        git -C "$path" checkout --detach FETCH_HEAD
    fi
}

if [[ ! -f "$workspace/.nadeko-orangefox-sync-complete" ]]; then
    if [[ -f "$workspace/build/envsetup.sh" &&
          -f "$workspace/bootable/recovery/orangefox.mk" &&
          -f "$workspace/vendor/recovery/OrangeFox_A12.sh" ]]; then
        printf 'Reusing existing OrangeFox sources in %s\n' "$workspace"
    else
        clone_at https://gitlab.com/OrangeFox/sync.git e0b39d2545b4a46b283d5662103881cdcdf44096 "$sync_tools"
        (cd -- "$sync_tools"; bash ./orangefox_sync.sh --branch 12.1 --path "$workspace") 2>&1 |
            tee "$workspace/sync.log"
        test -f "$workspace/bootable/recovery/orangefox.mk"
        test -f "$workspace/vendor/recovery/OrangeFox_A12.sh"
    fi
    touch "$workspace/.nadeko-orangefox-sync-complete"
fi

mkdir -p -- "$(dirname -- "$device")"
clone_at https://github.com/Jayedkhan800/recovery_device_xiaomi_blossom.git \
    5bf8d57b528876e7c43e9977e857241fe3cb8916 "$device"
sed -i 's/export FOX_VERSION="R12\.1_7"/export FOX_MAINTAINER_PATCH_VERSION=7/' "$device/vendorsetup.sh"
grep -qF 'export FOX_MAINTAINER_PATCH_VERSION=7' "$device/vendorsetup.sh"

jobs=${JOBS:-12}
kernel_out=$(realpath -m -- "${KERNEL_OUT_DIR:-$workspace/kernel-out}")
if [[ -n ${KERNEL_BOOT_DIR:-} ]]; then
    kernel_boot=$(realpath -- "$KERNEL_BOOT_DIR")
else
    OUT_DIR="$kernel_out" JOBS="$jobs" bash "$kernel_source/build.sh"
    kernel_boot="$kernel_out/arch/arm64/boot"
fi
install -m 644 "$kernel_boot/Image.gz" "$device/prebuilt/Image.gz"
install -m 644 "$kernel_boot/dts/mediatek/mt6765.dtb" "$device/prebuilt/dtb/mt6765.dtb"

if [[ -n ${RBE_ENV_FILE:-} ]]; then
    rbe_env=$(realpath -- "$RBE_ENV_FILE")
    requested_rbe_dir=${RBE_DIR:-}
    # Existing RBE environment files may refer to unset optional variables.
    set +u
    source "$rbe_env"
    set -u
    RBE_DIR=${requested_rbe_dir:-${RBE_DIR:-}}
    export USE_RBE=true
fi
if [[ ${USE_RBE:-false} != false ]]; then
    RBE_DIR=$(realpath -- "${RBE_DIR:?Set RBE_DIR to your remote execution client directory}")
    for client in bootstrap reproxy rewrapper; do
        test -x "$RBE_DIR/$client"
    done
    export RBE_DIR RBE_WRAPPER="$RBE_DIR/rewrapper" RBE_exec_root="$workspace"
fi

log=$(mktemp "$workspace/build.XXXXXX.log")
printf 'Recovery build log: %s\n' "$log"
(
    cd -- "$workspace"
    export OUT_DIR="$workspace/out" OUT="$workspace/out"
    export FOX_BUILD_DEVICE=blossom ALLOW_MISSING_DEPENDENCIES=true LC_ALL=C
    if [[ ${USE_CCACHE:-1} != 0 ]] && command -v ccache >/dev/null; then
        export USE_CCACHE=1 CCACHE_EXEC
        CCACHE_EXEC=$(command -v ccache)
        export CCACHE_DIR="${CCACHE_DIR:-$workspace/.ccache}"
    fi
    # Android 12.1 envsetup can return 1 after successfully defining lunch.
    set +eu
    source build/envsetup.sh
    lunch twrp_blossom-eng && mka "-j$jobs" adbd recoveryimage
) >"$log" 2>&1 || { tail -40 "$log" >&2; exit 1; }

grep -q 'build completed successfully' "$log"
zip=$(sed -n 's/^Recovery zip: //p' "$log" | tail -1)
image=$(sed -n 's/^Recovery image: //p' "$log" | tail -1)
test -s "$image"
unzip -tq "$zip"
sha256sum -- "$image" "$zip"

if "$upload"; then
    checksum=$(sha256sum -- "$zip")
    tag=${RELEASE_TAG:-orangefox-blossom-${checksum:0:12}}
    target=$(git -C "$kernel_source" rev-parse HEAD)
    gh release create "$tag" "$zip" "$image" \
        --repo "${RELEASE_REPO:-xc112lg/Nadeko-kernel}" --target "$target" \
        --title "OrangeFox R12 for Blossom with Nadeko" --prerelease --latest=false \
        --notes "Recovery boot and PenguinOS data decryption require hardware testing."
fi

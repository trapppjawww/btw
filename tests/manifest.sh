#!/usr/bin/env bash
# Unit checks for the hardware-aware package resolver.

set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() {
    if ! eval "$1"; then
        printf 'FAIL: %s\n' "$2" >&2
        fail=1
    fi
}

intel="$(BTW_FEATURES='cpu-intel,gpu-intel' "$REPO/scripts/manifest.sh" packages)"
amd_nvidia="$(BTW_FEATURES='cpu-amd,gpu-amd,gpu-nvidia' "$REPO/scripts/manifest.sh" packages)"
hybrid="$(BTW_FEATURES='cpu-intel,gpu-intel,gpu-nvidia' "$REPO/scripts/manifest.sh" packages)"

has() { grep -qx "$2" <<< "$1"; }
lacks() { ! grep -qx "$2" <<< "$1"; }

check 'has "$intel" intel-ucode && lacks "$intel" amd-ucode' 'Intel CPU selects only Intel microcode'
check 'has "$intel" intel-media-driver && lacks "$intel" nvidia-open' 'Intel GPU selects Intel userspace only'
check 'has "$amd_nvidia" amd-ucode && has "$amd_nvidia" nvidia-open' 'AMD CPU + NVIDIA GPU selects both fragments'
check 'has "$amd_nvidia" vulkan-radeon && lacks "$amd_nvidia" intel-media-driver' 'AMD GPU selects AMD userspace only'
check 'has "$hybrid" intel-media-driver && has "$hybrid" nvidia-open' 'Hybrid graphics selects both GPU fragments'

aur="$("$REPO/scripts/manifest.sh" aur)"
argagg_line="$(grep -nx 'argagg' <<< "$aur" | cut -d: -f1)"
appimage_line="$(grep -nx 'appimagelauncher' <<< "$aur" | cut -d: -f1)"
check '[ "$argagg_line" -lt "$appimage_line" ]' 'AUR order keeps argagg before appimagelauncher'
check '! grep -qx appimagelauncher-debug <<< "$aur"' 'split debug package is not built separately'
check 'grep -qx appimagelauncher-debug <<< "$("$REPO/scripts/manifest.sh" known)"' 'split debug package is recognised as AUR-owned'

if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo 'manifest tests: ok'

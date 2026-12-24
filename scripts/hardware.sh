#!/usr/bin/env bash
# Print the hardware feature names for this machine, one per line.
#
# Feature names map to packages/features/<name>.txt; machine:<slug> maps to
# packages/machines/<slug>.txt. Set BTW_FEATURES to a comma/space-separated list
# to override detection (used by tests and for unsupported driver variants).

set -uo pipefail

btw_slug() {
    printf '%s' "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

btw_detect_features() {
    local features=()
    local item

    if [ "${BTW_FEATURES+x}" = x ]; then
        while IFS= read -r item; do
            [ -n "$item" ] && features+=("$item")
        done < <(printf '%s' "$BTW_FEATURES" | tr ', ' '\n\n' | awk 'NF')
        printf '%s\n' "${features[@]}"
        return 0
    fi

    local cpu_vendor
    cpu_vendor="$(awk -F': ' '/^vendor_id/{print $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
    case "$cpu_vendor" in
        GenuineIntel) features+=(cpu-intel) ;;
        AuthenticAMD) features+=(cpu-amd) ;;
        *)
            printf 'hardware: unsupported or unknown CPU vendor "%s"; set BTW_FEATURES to override\n' \
                "${cpu_vendor:-unknown}" >&2
            return 1
            ;;
    esac

    # Inspect every display controller, not just the first, so hybrid GPUs get
    # both the integrated and discrete fragments.
    local -A gpu_seen=()
    local dev class vendor
    for dev in /sys/bus/pci/devices/*; do
        [ -r "$dev/class" ] && [ -r "$dev/vendor" ] || continue
        class="$(tr -d '\n' < "$dev/class")"
        case "$class" in
            0x03*) ;;
            *) continue ;;
        esac
        vendor="$(tr -d '\n' < "$dev/vendor")"
        case "$vendor" in
            0x8086) gpu_seen[gpu-intel]=1 ;;
            0x1002) gpu_seen[gpu-amd]=1 ;;
            0x10de) gpu_seen[gpu-nvidia]=1 ;;
            # Virtual display adapters (QEMU, virtio, VMware, VirtualBox, Hyper-V).
            0x1af4|0x1234|0x15ad|0x80ee|0x1b36|0x1414) ;;
            0x1a03) ;; # ASPEED BMC display; no desktop driver packages
            *)
                printf 'hardware: unsupported display vendor %s at %s; add a feature fragment or set BTW_FEATURES\n' \
                    "$vendor" "${dev##*/}" >&2
                return 1
                ;;
        esac
    done

    local gpu
    for gpu in gpu-intel gpu-amd gpu-nvidia; do
        if [ -n "${gpu_seen[$gpu]:-}" ]; then
            features+=("$gpu")
        fi
    done

    local product slug
    product="$(tr -d '\n' < /sys/class/dmi/id/product_name 2>/dev/null || true)"
    slug="$(btw_slug "$product")"
    if [ -n "$slug" ]; then
        features+=("machine:$slug")
    fi

    printf '%s\n' "${features[@]}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    btw_detect_features
fi

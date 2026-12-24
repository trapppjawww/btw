#!/usr/bin/env bash
# Resolve this machine's package manifest from common + hardware + machine files.
#
#   scripts/manifest.sh features   # selected feature names
#   scripts/manifest.sh packages   # resolved official repo packages
#   scripts/manifest.sh aur        # AUR package names (manual builds)
#   scripts/manifest.sh known      # official + AUR names
#   scripts/manifest.sh explain    # selected features and fragments

set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cmd="${1:-packages}"
[ "$cmd" = "--explain" ] && cmd="explain"

list() { awk '!/^[[:space:]]*(#|$)/' "$1"; }

features_output="$("$REPO/scripts/hardware.sh")" || exit 1
features=()
while IFS= read -r line; do
    [ -n "$line" ] && features+=("$line")
done < <(printf '%s\n' "$features_output")

fragments=("$REPO/packages/common.txt")
missing_machine=""
for feature in "${features[@]}"; do
    case "$feature" in
        machine:*)
            slug="${feature#machine:}"
            file="$REPO/packages/machines/$slug.txt"
            if [ -f "$file" ]; then
                fragments+=("$file")
            else
                missing_machine="$slug"
            fi
            ;;
        *)
            file="$REPO/packages/features/$feature.txt"
            if [ ! -f "$file" ]; then
                printf 'manifest: no fragment for detected feature "%s" (%s)\n' \
                    "$feature" "$file" >&2
                exit 1
            fi
            fragments+=("$file")
            ;;
    esac
done

packages() {
    local file
    for file in "${fragments[@]}"; do
        list "$file"
    done | LC_ALL=C sort -u
}

aur_packages() {
    # Preserve file order: argagg must be built before appimagelauncher.
    list "$REPO/packages/aur.txt" | awk '{print $1}'
}

aur_provided_packages() {
    local file="$REPO/packages/aur-provided.txt"
    if [ -f "$file" ]; then
        list "$file" | awk '{print $1}'
    fi
}

case "$cmd" in
    features)
        printf '%s\n' "${features[@]}"
        ;;
    packages)
        packages
        ;;
    aur)
        aur_packages
        ;;
    known)
        { packages; aur_packages; aur_provided_packages; } | LC_ALL=C sort -u
        ;;
    explain)
        printf 'features: %s\n' "${features[*]:-none}"
        printf 'fragments:\n'
        for file in "${fragments[@]}"; do
            printf '  %s\n' "${file#"$REPO"/}"
        done
        if [ -n "$missing_machine" ]; then
            printf '  (no machine profile packages/machines/%s.txt; using common + features only)\n' \
                "$missing_machine"
        fi
        printf 'official packages: %s\n' "$(packages | wc -l)"
        printf 'aur packages: %s\n' "$(aur_packages | wc -l)"
        ;;
    *)
        printf 'usage: %s {features|packages|aur|known|explain}\n' "$0" >&2
        exit 2
        ;;
esac

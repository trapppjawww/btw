#!/usr/bin/env bash
# Symlink everything under home/ into $HOME.
#
# Idempotent: re-running only fixes what is wrong. Anything it replaces is
# copied to ~/.dotfiles-backup-<date>/ first. Symlinks that this script created
# for files later removed from the repo are pruned; untracked files (for
# example ~/.config/bash/functions.d) are never touched.
#
#   ./scripts/link.sh
#   DOTFILES_BACKUP=/somewhere ./scripts/link.sh

set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO/home"
BACKUP="${DOTFILES_BACKUP:-$HOME/.dotfiles-backup-$(date +%F-%H%M%S)}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/btw/linked-files"

mkdir -p -- "$(dirname -- "$STATE")"
TMP_STATE="$(mktemp)"
trap 'rm -f -- "$TMP_STATE"' EXIT

linked=0
already=0
backed_up=0
pruned=0
declare -A wanted=()

while IFS= read -r -d '' file; do
    rel="${file#"$SRC"/}"
    dest="$HOME/$rel"
    mkdir -p -- "$(dirname -- "$dest")"
    wanted["$dest"]=1

    if [ -L "$dest" ] && [ "$(readlink -- "$dest")" = "$file" ]; then
        already=$((already + 1))
        printf '%s\0' "$dest" >> "$TMP_STATE"
        continue
    fi

    if [ -e "$dest" ] || [ -L "$dest" ]; then
        mkdir -p -- "$(dirname -- "$BACKUP/$rel")"
        if [ -L "$dest" ]; then
            # keep the content the old link pointed at, not the link itself
            cp -a -- "$(readlink -f -- "$dest")" "$BACKUP/$rel" 2>/dev/null || true
        else
            cp -a -- "$dest" "$BACKUP/$rel"
        fi
        rm -f -- "$dest"
        backed_up=$((backed_up + 1))
    fi

    ln -s -- "$file" "$dest"
    linked=$((linked + 1))
    printf '%s\0' "$dest" >> "$TMP_STATE"
    printf '   linked %s\n' "$rel"
done < <(find "$SRC" -type f -print0 | sort -z)

if [ -f "$STATE" ]; then
    while IFS= read -r -d '' old; do
        [ -n "$old" ] || continue
        [ -z "${wanted[$old]+x}" ] || continue
        [ -L "$old" ] || continue

        target="$(readlink -- "$old")"
        case "$target" in
            "$SRC"/*)
                rm -f -- "$old"
                pruned=$((pruned + 1))
                printf '   pruned %s\n' "${old#"$HOME"/}"
                parent="$(dirname -- "$old")"
                while [ "$parent" != "$HOME" ] && rmdir -- "$parent" 2>/dev/null; do
                    parent="$(dirname -- "$parent")"
                done
                ;;
            *)
                printf '   skip %s - symlink no longer points into the repo\n' \
                    "${old#"$HOME"/}"
                ;;
        esac
    done < "$STATE"
fi

mv -f -- "$TMP_STATE" "$STATE"

printf '\nlinked: %s   already correct: %s   backed up: %s   pruned: %s\n' \
    "$linked" "$already" "$backed_up" "$pruned"
if [ "$backed_up" -gt 0 ]; then
    printf 'backups in %s\n' "$BACKUP"
fi

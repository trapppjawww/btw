#!/usr/bin/env bash
# Symlink everything under home/ into $HOME.
#
# Idempotent: re-running only fixes what is wrong. Anything it replaces is
# copied to ~/.dotfiles-backup-<date>/ first.
#
#   ./scripts/link.sh
#   DOTFILES_BACKUP=/somewhere ./scripts/link.sh

set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO/home"
BACKUP="${DOTFILES_BACKUP:-$HOME/.dotfiles-backup-$(date +%F-%H%M%S)}"

linked=0
already=0
backed_up=0

while IFS= read -r -d '' file; do
    rel="${file#"$SRC"/}"
    dest="$HOME/$rel"
    mkdir -p -- "$(dirname -- "$dest")"

    if [ -L "$dest" ] && [ "$(readlink -- "$dest")" = "$file" ]; then
        already=$((already + 1))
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
    printf '   linked %s\n' "$rel"
done < <(find "$SRC" -type f -print0 | sort -z)

printf '\nlinked: %s   already correct: %s   backed up: %s\n' "$linked" "$already" "$backed_up"
if [ "$backed_up" -gt 0 ]; then
    printf 'backups in %s\n' "$BACKUP"
fi

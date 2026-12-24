#!/usr/bin/env bash
# Checks link.sh backups, pruning and preservation of untracked files.

set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/btw-link-test.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP"
export XDG_STATE_HOME="$TMP/.local/state"

mkdir -p "$HOME/.config/bash/functions.d"
printf 'keep me\n' > "$HOME/.config/bash/functions.d/local.bash"
printf 'old bashrc\n' > "$HOME/.bashrc"

"$REPO/scripts/link.sh" >/dev/null

[ -L "$HOME/.bashrc" ]
[ -f "$HOME/.config/bash/functions.d/local.bash" ]
compgen -G "$HOME/.dotfiles-backup-*/.bashrc" >/dev/null

# Simulate a file removed from the repo: a stale symlink recorded in state.
ln -s "$REPO/home/.config/removed.conf" "$HOME/.config/removed.conf"
printf '%s\0' "$HOME/.config/removed.conf" >> "$XDG_STATE_HOME/btw/linked-files"
# An untracked symlink pointing outside the repo must survive.
ln -s /tmp/btw-untracked-target "$HOME/.config/untracked.conf"

"$REPO/scripts/link.sh" >/dev/null

[ ! -L "$HOME/.config/removed.conf" ]
[ -L "$HOME/.config/untracked.conf" ]
[ -f "$HOME/.config/bash/functions.d/local.bash" ]

echo 'link tests: ok'

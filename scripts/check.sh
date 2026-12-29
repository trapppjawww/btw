#!/usr/bin/env bash
# Report drift between this machine and the repo. Changes nothing.
#
# Exit status 0 = clean, 1 = drift found.

set -uo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
issues=0

list() { grep -vE '^[[:space:]]*(#|$)' "$1"; }
bad()  { printf '   FAIL %s\n' "$*"; issues=$((issues + 1)); }
note() { printf '   note %s\n' "$*"; }
good() { printf '   ok   %s\n' "$*"; }

# --- hardware ---------------------------------------------------------------
echo "== hardware"
if ! features="$("$REPO/scripts/manifest.sh" features 2>&1)"; then
    printf '   FAIL %s\n' "$features"
    exit 2
fi
note "features: $(printf '%s' "$features" | tr '\n' ' ')"

# --- packages ---------------------------------------------------------------
echo "== packages"
if ! manifest_raw="$("$REPO/scripts/manifest.sh" packages)"; then
    exit 2
fi
if ! known_raw="$("$REPO/scripts/manifest.sh" known)"; then
    exit 2
fi
installed="$(pacman -Qq | sort)"   # everything present, dependencies included
explicit="$(pacman -Qqe | sort)"  # only what was installed on purpose
manifest="$(printf '%s\n' "$manifest_raw" | sort)"
known="$(printf '%s\n' "$known_raw" | sort -u)"

missing="$(comm -23 <(printf '%s\n' "$manifest") <(printf '%s\n' "$installed"))"
extra="$(comm -13 <(printf '%s\n' "$known") <(printf '%s\n' "$explicit"))"

if [ -n "$missing" ]; then
    bad "in manifest, not installed: $(printf '%s' "$missing" | tr '\n' ' ')"
fi
if [ -n "$extra" ]; then
    bad "installed, not in manifest: $(printf '%s' "$extra" | tr '\n' ' ')"
fi
if [ -z "$missing" ] && [ -z "$extra" ]; then
    good "$(printf '%s\n' "$manifest" | wc -l) packages match"
fi

# --- system services --------------------------------------------------------
echo "== system services"
while read -r unit; do
    case "$unit" in
        snapper-*)
            # bootstrap.sh skips these when snapper was never configured, so
            # reporting them as drift here would be a false alarm.
            if [ -z "$(ls -A /etc/snapper/configs 2>/dev/null)" ]; then
                note "$unit skipped - no /etc/snapper/configs"
                continue
            fi
            ;;
    esac
    if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
        good "$unit"
    else
        bad "$unit is not enabled"
    fi
done < <(list "$REPO/services/system.txt")

echo "== display manager"
if [ -e /etc/systemd/system/display-manager.service ]; then
    dm="$(readlink -f -- /etc/systemd/system/display-manager.service 2>/dev/null || true)"
    case "$dm" in
        *"/greetd.service") good "display-manager points to greetd.service" ;;
        *)
            bad "competing display-manager alias points to ${dm##*/} (greetd owns tty1)"
            ;;
    esac
else
    good "no competing display-manager alias"
fi

echo "== user services"
if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    while read -r unit; do
        if systemctl --user is-enabled --quiet "$unit" 2>/dev/null; then
            good "$unit"
        else
            bad "$unit is not enabled"
        fi
    done < <(list "$REPO/services/user.txt")
else
    note "no user session - skipped"
fi

# --- groups -----------------------------------------------------------------
echo "== groups"
me="$(id -un)"
while read -r group; do
    if ! getent group "$group" >/dev/null; then
        note "$group does not exist on this system"
    elif id -nG "$me" | tr ' ' '\n' | grep -qx "$group"; then
        good "$group"
    else
        bad "$me is not in group $group"
    fi
done < <(list "$REPO/groups.txt")

if id -u greeter >/dev/null 2>&1 && getent group video >/dev/null 2>&1; then
    if id -nG greeter | tr ' ' '\n' | grep -qx video; then
        good "greeter is in group video"
    else
        bad "greeter is not in group video"
    fi
else
    note "greeter/video not present - skipped"
fi

# --- dotfiles ---------------------------------------------------------------
echo "== dotfiles"
while IFS= read -r -d '' file; do
    rel="${file#"$REPO/home"/}"
    dest="$HOME/$rel"
    if [ -L "$dest" ] && [ "$(readlink -- "$dest")" = "$file" ]; then
        good "$rel"
    elif [ -e "$dest" ]; then
        if cmp -s "$file" "$dest"; then
            note "$rel matches but is not a symlink - run scripts/link.sh"
        else
            bad "$rel differs from the repo"
        fi
    else
        bad "$rel is missing"
    fi
done < <(find "$REPO/home" -type f -print0 | sort -z)

# --- /etc -------------------------------------------------------------------
echo "== /etc"
while IFS= read -r -d '' file; do
    rel="${file#"$REPO/etc"/}"
    dest="/etc/$rel"
    if [ ! -e "$dest" ]; then
        bad "/etc/$rel is missing"
    elif cmp -s "$file" "$dest"; then
        good "/etc/$rel"
    else
        bad "/etc/$rel differs from the repo"
    fi
done < <(find "$REPO/etc" -type f -print0 | sort -z)

if [ -f "$REPO/home/.config/quickshell/Theme.qml" ] && [ -f "$REPO/etc/greetd/quickshell/Theme.qml" ]; then
    if cmp -s "$REPO/home/.config/quickshell/Theme.qml" "$REPO/etc/greetd/quickshell/Theme.qml"; then
        good "greeter Theme.qml matches the user shell"
    else
        bad "etc/greetd/quickshell/Theme.qml differs from home/.config/quickshell/Theme.qml"
    fi
fi

# --- dconf ------------------------------------------------------------------
echo "== dconf"
if command -v dconf >/dev/null; then
    norm_dconf() {
        awk '
            /^\[/ {
                sec = $0
                sub(/^\[/, "", sec)
                sub(/\]$/, "", sec)
                next
            }
            /^[[:space:]]*$/ { next }
            { print sec "|" $0 }
        '
    }
    live_norm="$(dconf dump / 2>/dev/null | norm_dconf)"
    drift=0
    section=""
    while IFS= read -r line; do
        case "$line" in
            ''|'#'*) continue ;;
            '['*']')
                section="${line#[}"
                section="${section%]}"
                continue
                ;;
        esac
        key="$section|$line"
        if ! grep -qxF -- "$key" <<< "$live_norm"; then
            bad "not set: [$section] $line"
            drift=1
        fi
    done < "$REPO/settings/dconf.ini"
    if [ "$drift" -eq 0 ]; then
        good "keys present"
    fi
else
    note "dconf not installed - skipped"
fi

# --- ly ---------------------------------------------------------------------
echo "== ly"
if [ -f /etc/ly/config.ini ]; then
    if grep -qx 'allow_empty_password = false' /etc/ly/config.ini; then
        good "empty password login disabled"
    else
        bad "allow_empty_password is not false"
    fi
else
    note "/etc/ly/config.ini missing - skipped"
fi

# --- summary ----------------------------------------------------------------
echo
if [ "$issues" -eq 0 ]; then
    echo "clean"
    exit 0
fi
echo "$issues issue(s)"
exit 1

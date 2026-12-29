#!/usr/bin/env bash
# Restore this setup on a fresh Arch install.
#
#   ./scripts/bootstrap.sh          # prompts before overwriting /etc files
#   ./scripts/bootstrap.sh --yes    # no prompts
#
# Run as your normal user; it calls sudo where it needs root. Safe to re-run:
# packages use --needed, service enables and group adds are idempotent, and
# link.sh only fixes what is wrong.
#
# It assumes you already have sudo, and it does not add you to the sudo group.

set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ASSUME_YES=0
[ "${1:-}" = "--yes" ] && ASSUME_YES=1

step() { printf '\n== %s\n' "$*"; }
note() { printf '   %s\n' "$*"; }
list() { grep -vE '^[[:space:]]*(#|$)' "$1"; }
confirm() {
    [ "$ASSUME_YES" -eq 1 ] && return 0
    local reply
    read -r -p "   $1 [y/N] " reply
    [[ "$reply" == [yY] ]]
}

# --- 1/7 pacman.conf --------------------------------------------------------
# First, because multilib has to be on before steam can be installed.
step "1/7 pacman.conf"
if [ -f /etc/pacman.conf ] && ! cmp -s "$REPO/etc/pacman.conf" /etc/pacman.conf; then
    note "diff (/etc/pacman.conf -> repo):"
    diff -u /etc/pacman.conf "$REPO/etc/pacman.conf" | sed 's/^/   /' || true
    if confirm "overwrite /etc/pacman.conf?"; then
        sudo cp -a /etc/pacman.conf "/etc/pacman.conf.bak.$(date +%F-%H%M%S)"
        sudo install -m 644 "$REPO/etc/pacman.conf" /etc/pacman.conf
        note "installed, backup kept"
    else
        note "skipped - without multilib, steam will not install"
    fi
else
    note "already matches"
fi

# --- 2/7 packages -----------------------------------------------------------
step "2/7 packages"
if ! pkgs_raw="$("$REPO/scripts/manifest.sh" packages)"; then
    note "could not resolve the package manifest"
    exit 1
fi
mapfile -t pkgs <<< "$pkgs_raw"
note "hardware: $("$REPO/scripts/manifest.sh" features | tr '\n' ' ')"
note "${#pkgs[@]} packages from the resolved manifest"
pacman_flags=(--needed)
if [ "$ASSUME_YES" -eq 1 ]; then
    # Unattended: answer every prompt, including "which provider?". The
    # manifest pins the providers that have more than one, so nothing is
    # chosen behind your back.
    pacman_flags+=(--noconfirm)
fi
sudo pacman -Syu "${pacman_flags[@]}" "${pkgs[@]}"

# plocate ships PRUNE_BIND_MOUNTS=yes, which skips the @home subvolume
# because it is another mount of the same btrfs device.
if [ -f /etc/updatedb.conf ] && ! cmp -s "$REPO/etc/updatedb.conf" /etc/updatedb.conf; then
    note "diff (/etc/updatedb.conf -> repo):"
    diff -u /etc/updatedb.conf "$REPO/etc/updatedb.conf" | sed 's/^/   /' || true
    if confirm "overwrite /etc/updatedb.conf?"; then
        sudo cp -a /etc/updatedb.conf "/etc/updatedb.conf.bak.$(date +%F-%H%M%S)"
        sudo install -m 644 "$REPO/etc/updatedb.conf" /etc/updatedb.conf
        note "installed, backup kept"
    else
        note "skipped - locate will miss /home until this is applied"
    fi
elif [ -f /etc/updatedb.conf ]; then
    note "updatedb.conf already matches"
fi

# Remaining etc/ files (greetd config, greeter QML, etc.) are copied verbatim.
while IFS= read -r -d '' file; do
    rel="${file#"$REPO/etc/"}"
    case "$rel" in
        pacman.conf|updatedb.conf) continue ;;
    esac
    dest="/etc/$rel"
    if [ -e "$dest" ] && cmp -s "$file" "$dest"; then
        note "ok   /etc/$rel"
        continue
    fi
    if [ -e "$dest" ]; then
        diff -u "$dest" "$file" | sed 's/^/   /' || true
        if ! confirm "overwrite /etc/$rel?"; then
            note "skipped /etc/$rel"
            continue
        fi
        sudo cp -a "$dest" "$dest.bak.$(date +%F-%H%M%S)"
    fi
    sudo install -Dm 644 "$file" "$dest"
    note "installed /etc/$rel"
done < <(find "$REPO/etc" -type f -print0 | sort -z)

# --- 3/7 services -----------------------------------------------------------
step "3/7 services"
while read -r unit; do
    case "$unit" in
        snapper-*)
            if [ -z "$(ls -A /etc/snapper/configs 2>/dev/null)" ]; then
                note "skip $unit - no /etc/snapper/configs, set snapper up first"
                continue
            fi
            ;;
    esac
    if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
        note "ok   $unit"
    elif [ "$unit" = "greetd.service" ] || [ "$unit" = "ly@tty1.service" ]; then
        # Avoid taking tty1 away from an existing session; start on next boot.
        if [ "$unit" = "greetd.service" ] && systemctl is-enabled --quiet ly@tty1.service 2>/dev/null; then
            sudo systemctl disable ly@tty1.service
            note "off  ly@tty1.service (superseded by greetd)"
        fi
        sudo systemctl enable "$unit"
        note "on   $unit (starts on next boot)"
    else
        sudo systemctl enable --now "$unit"
        note "on   $unit"
    fi
done < <(list "$REPO/services/system.txt")

if [ -e /etc/systemd/system/display-manager.service ]; then
    note "WARNING: another display manager is enabled - disable it, or greetd loses"
fi

printf '\n   -- user services --\n'
if [ -n "${XDG_RUNTIME_DIR:-}" ] && systemctl --user status >/dev/null 2>&1; then
    while read -r unit; do
        if systemctl --user is-enabled --quiet "$unit" 2>/dev/null; then
            note "ok   $unit"
        else
            systemctl --user enable --now "$unit"
            note "on   $unit"
        fi
    done < <(list "$REPO/services/user.txt")
else
    note "no systemd user session - enable these after logging in:"
    list "$REPO/services/user.txt" | sed 's/^/   /'
fi

# --- 4/7 groups -------------------------------------------------------------
step "4/7 groups"
me="$(id -un)"
while read -r group; do
    if ! getent group "$group" >/dev/null; then
        note "skip $group - no such group on this system"
        continue
    fi
    if id -nG "$me" | tr ' ' '\n' | grep -qx "$group"; then
        note "ok   $group"
    else
        sudo usermod -aG "$group" "$me"
        note "on   $group - log out and back in for it to take effect"
    fi
done < <(list "$REPO/groups.txt")

# The greeter compositor needs DRM access through the greeter account.
if id -u greeter >/dev/null 2>&1 && getent group video >/dev/null 2>&1; then
    if id -nG greeter | tr ' ' '\n' | grep -qx video; then
        note "ok   greeter in video"
    else
        sudo usermod -aG video greeter
        note "on   greeter in video"
    fi
fi

# --- 5/7 ly -----------------------------------------------------------------
# ly ships allow_empty_password = true, which lets an empty password log in.
step "5/7 ly"
if grep -qx 'allow_empty_password = false' /etc/ly/config.ini; then
    note "already set"
else
    sudo sed -i 's/^allow_empty_password = true$/allow_empty_password = false/' /etc/ly/config.ini
    if grep -qx 'allow_empty_password = false' /etc/ly/config.ini; then
        note "allow_empty_password = false"
    else
        note "FAILED - check /etc/ly/config.ini by hand"
        exit 1
    fi
fi

# --- 6/7 dconf --------------------------------------------------------------
step "6/7 dconf settings"
if command -v dconf >/dev/null; then
    dconf load / < "$REPO/settings/dconf.ini"
    note "loaded settings/dconf.ini"
else
    note "dconf not installed - skipped"
fi

# --- 7/7 dotfiles -----------------------------------------------------------
step "7/7 dotfiles"
"$REPO/scripts/link.sh"

# --- manual -----------------------------------------------------------------
step "left to do by hand"
printf '   AUR packages from packages/aur.txt (dependency order):\n'
while read -r pkg; do
    [ -n "$pkg" ] || continue
    if ! pacman -Q "$pkg" >/dev/null 2>&1; then
        printf '     git clone https://aur.archlinux.org/%s.git\n' "$pkg"
        printf '     (cd %s && makepkg -fcsi)\n' "$pkg"
    fi
done < <(list "$REPO/packages/aur.txt" | awk '{print $1}')
cat <<'EOF'

   Then log out and back in. gnome-keyring is unlocked by PAM at login,
   gcr-ssh-agent loads your SSH keys from it, and any group added above
   takes effect. Check with:
     ssh-add -l
EOF

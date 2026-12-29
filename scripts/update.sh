#!/usr/bin/env bash
# Converge this machine to a commit of the btw repo.
#
#   ./scripts/update.sh --to origin/main --dry-run
#   ./scripts/update.sh --to origin/main
#   ./scripts/update.sh --to origin/main --prune --yes
#
# The target commit is extracted to a temporary directory, so the live
# symlinked dotfiles do not change until packages and /etc files are staged.
# The live checkout is fast-forwarded only after the convergence steps.
#
# Package removals happen only with --prune or after an explicit interactive
# confirmation. They are never implied by --yes alone.

set -euo pipefail
export LC_ALL=C

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="origin/main"
DRY_RUN=0
PRUNE=0
ASSUME_YES=0

usage() {
    cat <<'EOF'
usage: update.sh [--to <ref>] [--dry-run] [--prune] [--yes]

  --to <ref>   commit-ish to converge to (default: origin/main)
  --dry-run    show what would change; change nothing
  --prune      remove explicit packages that are not in the resolved manifest
  --yes        do not prompt before applying (does not imply --prune)
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --to)
            [ "$#" -ge 2 ] || { usage >&2; exit 2; }
            TARGET="$2"
            shift 2
            ;;
        --to=*)
            TARGET="${1#--to=}"
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --prune)
            PRUNE=1
            shift
            ;;
        --yes|-y)
            ASSUME_YES=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            printf 'update: unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

step() { printf '\n== %s\n' "$*"; }
note() { printf '   %s\n' "$*"; }
die()  { printf 'update: %s\n' "$*" >&2; exit 1; }
list() { awk '!/^[[:space:]]*(#|$)/' "$1"; }

[ -d "$REPO/.git" ] || die "$REPO is not a git checkout"
[ -z "$(git -C "$REPO" status --porcelain)" ] || die "working tree is dirty; commit or stash changes first"

git -C "$REPO" fetch origin || die "git fetch origin failed"
target_commit="$(git -C "$REPO" rev-parse --verify "$TARGET^{commit}" 2>/dev/null)" \
    || die "cannot resolve target ref: $TARGET"
head_commit="$(git -C "$REPO" rev-parse HEAD)"
git -C "$REPO" merge-base --is-ancestor "$head_commit" "$target_commit" \
    || die "current HEAD is not an ancestor of $target_commit; cannot fast-forward"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/btw-update.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT
mkdir -p "$TMP/repo"
git -C "$REPO" archive "$target_commit" | tar -x -C "$TMP/repo"
NEXT="$TMP/repo"

step "target"
note "commit: $(git -C "$REPO" rev-parse --short "$target_commit") ($TARGET)"
if [ "$head_commit" = "$target_commit" ]; then
    note "checkout is already at the target commit; converging drift only"
fi

step "resolved hardware and manifest"
"$NEXT/scripts/manifest.sh" explain | sed 's/^/   /'

if ! desired_raw="$("$NEXT/scripts/manifest.sh" packages)"; then
    die "could not resolve the package manifest"
fi
if ! known_raw="$("$NEXT/scripts/manifest.sh" known)"; then
    die "could not resolve the known package list"
fi
if ! aur_raw="$("$NEXT/scripts/manifest.sh" aur)"; then
    die "could not read the AUR list"
fi
mapfile -t desired < <(printf '%s\n' "$desired_raw" | LC_ALL=C sort -u)
mapfile -t known < <(printf '%s\n' "$known_raw" | LC_ALL=C sort -u)
mapfile -t aur < <(printf '%s\n' "$aur_raw")
mapfile -t installed < <(pacman -Qq | LC_ALL=C sort)
mapfile -t explicit < <(pacman -Qqe | LC_ALL=C sort)

mapfile -t missing < <(comm -23 <(printf '%s\n' "${desired[@]}") <(printf '%s\n' "${installed[@]}"))
mapfile -t extra < <(comm -13 <(printf '%s\n' "${known[@]}") <(printf '%s\n' "${explicit[@]}"))

missing_aur=()
for pkg in "${aur[@]}"; do
    if ! pacman -Q "$pkg" >/dev/null 2>&1; then
        missing_aur+=("$pkg")
    fi
done

mapfile -d '' etc_files < <(find "$NEXT/etc" -type f -print0 | LC_ALL=C sort -z)
etc_changed=()
for file in "${etc_files[@]}"; do
    rel="${file#"$NEXT/etc/"}"
    if [ ! -e "/etc/$rel" ] || ! cmp -s "$file" "/etc/$rel"; then
        etc_changed+=("$rel")
    fi
done

missing_system_units=()
while read -r unit; do
    [ -n "$unit" ] || continue
    case "$unit" in
        snapper-*)
            if [ -z "$(ls -A /etc/snapper/configs 2>/dev/null)" ]; then
                continue
            fi
            ;;
    esac
    systemctl is-enabled --quiet "$unit" 2>/dev/null || missing_system_units+=("$unit")
done < <(list "$NEXT/services/system.txt")

missing_user_units=()
if [ -n "${XDG_RUNTIME_DIR:-}" ] && systemctl --user status >/dev/null 2>&1; then
    while read -r unit; do
        [ -n "$unit" ] || continue
        systemctl --user is-enabled --quiet "$unit" 2>/dev/null || missing_user_units+=("$unit")
    done < <(list "$NEXT/services/user.txt")
fi

missing_groups=()
me="$(id -un)"
while read -r group; do
    [ -n "$group" ] || continue
    getent group "$group" >/dev/null || continue
    if ! id -nG "$me" | tr ' ' '\n' | grep -qx "$group"; then
        missing_groups+=("$group")
    fi
done < <(list "$NEXT/groups.txt")

step "plan"
if [ "${#missing[@]}" -gt 0 ]; then
    note "install official packages: ${missing[*]}"
else
    note "official packages: none missing"
fi
if [ "${#missing_aur[@]}" -gt 0 ]; then
    note "build AUR packages (in listed order): ${missing_aur[*]}"
else
    note "AUR packages: none missing"
fi
if [ "${#extra[@]}" -gt 0 ]; then
    if [ "$PRUNE" -eq 1 ]; then
        note "remove extra packages (--prune): ${extra[*]}"
    else
        note "extra packages (remove only with --prune or confirmation): ${extra[*]}"
    fi
else
    note "extra packages: none"
fi
if [ "${#etc_changed[@]}" -gt 0 ]; then
    note "/etc files to update: ${etc_changed[*]}"
else
    note "/etc files: already match"
fi
if [ "${#missing_system_units[@]}" -gt 0 ]; then
    note "system units to enable: ${missing_system_units[*]}"
else
    note "system units: already enabled"
fi
if [ -n "${XDG_RUNTIME_DIR:-}" ] && systemctl --user status >/dev/null 2>&1; then
    if [ "${#missing_user_units[@]}" -gt 0 ]; then
        note "user units to enable: ${missing_user_units[*]}"
    else
        note "user units: already enabled"
    fi
else
    note "no user systemd session; user units will need enabling after login"
fi
if [ "${#missing_groups[@]}" -gt 0 ]; then
    note "groups to add $me to: ${missing_groups[*]}"
else
    note "groups: already a member"
fi
if [ -f /etc/ly/config.ini ] && ! grep -qx 'allow_empty_password = false' /etc/ly/config.ini; then
    note "set allow_empty_password = false in /etc/ly/config.ini"
fi
if [ -e /etc/systemd/system/display-manager.service ]; then
    dm="$(readlink -f -- /etc/systemd/system/display-manager.service 2>/dev/null || true)"
    case "$dm" in
        *"/greetd.service"|*"/ly@tty1.service") ;;
        *)
            if [ "$PRUNE" -eq 1 ] && [ "${#extra[@]}" -gt 0 ]; then
                note "display-manager: ${dm##*/} will be disabled when pruning"
            else
                note "WARNING display-manager currently points to ${dm##*/}; disable it before enabling greetd"
            fi
            ;;
    esac
fi
note "dconf: load settings/dconf.ini"
if [ "$head_commit" != "$target_commit" ]; then
    note "dotfiles: fast-forward $head_commit -> $target_commit, then run link.sh"
    git -C "$REPO" diff --stat "$head_commit" "$target_commit" -- home etc scripts \
        | sed 's/^/     /' || true
else
    note "dotfiles: run link.sh (and prune removed symlinks)"
fi

if [ "$DRY_RUN" -eq 1 ]; then
    printf '\ndry run: no changes made\n'
    exit 0
fi

step "confirmation"
if [ "$ASSUME_YES" -eq 0 ]; then
    read -r -p "   Apply this update? [y/N] " reply
    [[ "$reply" == [yY] ]] || { note "aborted"; exit 0; }
fi
if ! sudo -v; then
    die "sudo authentication is required"
fi

timestamp="$(date +%F-%H%M%S)"
short="$(git -C "$REPO" rev-parse --short "$target_commit")"

step "snapshots"
if command -v snapper >/dev/null 2>&1; then
    for cfg in root home; do
        if [ -f "/etc/snapper/configs/$cfg" ]; then
            if sudo snapper -c "$cfg" create -d "btw update $short" >/dev/null 2>&1; then
                note "snapper $cfg snapshot created"
            else
                note "WARNING could not create snapper $cfg snapshot"
            fi
        fi
    done
else
    note "snapper not installed - no snapshot"
fi

apply_etc() {
    local rel="$1"
    local src="$NEXT/etc/$rel"
    local dest="/etc/$rel"
    if [ -e "$dest" ] && cmp -s "$src" "$dest"; then
        return 0
    fi
    if [ -e "$dest" ]; then
        diff -u "$dest" "$src" | sed 's/^/     /' || true
        sudo cp -a -- "$dest" "$dest.bak.$timestamp"
        note "backed up $dest -> $dest.bak.$timestamp"
    fi
    sudo install -Dm 644 -- "$src" "$dest"
    note "installed /etc/$rel"
}

step "pacman.conf"
if [ -f "$NEXT/etc/pacman.conf" ]; then
    apply_etc pacman.conf
else
    note "no pacman.conf in target"
fi

step "packages"
if [ "${#missing[@]}" -gt 0 ]; then
    pacman_flags=(--needed)
    [ "$ASSUME_YES" -eq 1 ] && pacman_flags+=(--noconfirm)
    sudo pacman -Syu "${pacman_flags[@]}" "${missing[@]}"
else
    note "no official packages to install"
fi

if [ "${#missing_aur[@]}" -gt 0 ]; then
    step "AUR packages"
    for pkg in "${missing_aur[@]}"; do
        aur_tmp="$(mktemp -d "$TMP/aur.XXXXXX")"
        note "building $pkg"
        git clone "https://aur.archlinux.org/$pkg.git" "$aur_tmp/$pkg"
        makepkg_flags=(-fcsi)
        [ "$ASSUME_YES" -eq 1 ] && makepkg_flags+=(--noconfirm)
        (cd "$aur_tmp/$pkg" && makepkg "${makepkg_flags[@]}")
        pacman -Q "$pkg" >/dev/null 2>&1 || die "AUR package $pkg was not installed"
    done
fi

step "/etc files"
for rel in "${etc_changed[@]}"; do
    [ "$rel" = "pacman.conf" ] && continue
    apply_etc "$rel"
done
if [ "${#etc_changed[@]}" -eq 0 ]; then
    note "no /etc changes"
fi

step "services"
while read -r unit; do
    [ -n "$unit" ] || continue
    case "$unit" in
        snapper-*)
            if [ -z "$(ls -A /etc/snapper/configs 2>/dev/null)" ]; then
                note "skip $unit - no /etc/snapper/configs"
                continue
            fi
            ;;
    esac
    if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
        note "ok   $unit"
    elif [ "$unit" = "greetd.service" ] || [ "$unit" = "ly@tty1.service" ]; then
        # Do not start a second login manager on tty1 while the current
        # session is still active; it takes over on the next boot.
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
done < <(list "$NEXT/services/system.txt")

if [ -e /etc/systemd/system/display-manager.service ]; then
    dm="$(readlink -f -- /etc/systemd/system/display-manager.service 2>/dev/null || true)"
    case "$dm" in
        *"/greetd.service"|*"/ly@tty1.service") ;;
        *) note "WARNING another display manager is active: ${dm##*/}" ;;
    esac
fi

if [ -n "${XDG_RUNTIME_DIR:-}" ] && systemctl --user status >/dev/null 2>&1; then
    while read -r unit; do
        [ -n "$unit" ] || continue
        if systemctl --user is-enabled --quiet "$unit" 2>/dev/null; then
            note "ok   $unit"
        else
            systemctl --user enable --now "$unit"
            note "on   $unit"
        fi
    done < <(list "$NEXT/services/user.txt")
else
    note "no user systemd session - enable user units after login"
fi

step "groups"
for group in "${missing_groups[@]}"; do
    sudo usermod -aG "$group" "$me"
    note "added $me to $group - log out and back in"
done
if [ "${#missing_groups[@]}" -eq 0 ]; then
    note "already in all declared groups"
fi

step "greeter group"
if id -u greeter >/dev/null 2>&1 && getent group video >/dev/null 2>&1; then
    if id -nG greeter | tr ' ' '\n' | grep -qx video; then
        note "greeter is already in video"
    else
        sudo usermod -aG video greeter
        note "added greeter to video"
    fi
else
    note "greeter/video not present - skipped"
fi

step "ly"
if [ -f /etc/ly/config.ini ]; then
    if grep -qx 'allow_empty_password = false' /etc/ly/config.ini; then
        note "already set"
    else
        sudo sed -i 's/^allow_empty_password = true$/allow_empty_password = false/' /etc/ly/config.ini
        grep -qx 'allow_empty_password = false' /etc/ly/config.ini \
            || die "could not set allow_empty_password = false in /etc/ly/config.ini"
        note "allow_empty_password = false"
    fi
else
    note "/etc/ly/config.ini missing - ly not installed?"
fi

step "dconf"
if command -v dconf >/dev/null 2>&1; then
    dconf load / < "$NEXT/settings/dconf.ini"
    note "loaded settings/dconf.ini"
else
    note "dconf not installed - skipped"
fi

step "package pruning"
do_prune=0
if [ "${#extra[@]}" -gt 0 ]; then
    if [ "$PRUNE" -eq 1 ]; then
        do_prune=1
    elif [ "$ASSUME_YES" -eq 0 ]; then
        read -r -p "   Remove extra explicit packages? [y/N] " reply
        [[ "$reply" == [yY] ]] && do_prune=1
    else
        note "--yes without --prune: not removing extra packages"
    fi
    if [ "$do_prune" -eq 1 ]; then
        if [ -e /etc/systemd/system/display-manager.service ]; then
            dm="$(readlink -f -- /etc/systemd/system/display-manager.service 2>/dev/null || true)"
            case "$dm" in
                *"/greetd.service"|*"/ly@tty1.service") ;;
                *)
                    old_dm="${dm##*/}"
                    if sudo systemctl disable "$old_dm" 2>/dev/null; then
                        note "disabled competing display manager $old_dm"
                    elif sudo rm -f -- /etc/systemd/system/display-manager.service; then
                        note "removed stale display-manager alias for $old_dm"
                    else
                        note "WARNING could not disable $old_dm; remove display-manager.service before reboot"
                    fi
                    ;;
            esac
        fi
        sudo pacman -Rns --noconfirm "${extra[@]}"
        note "removed extra packages"
    else
        note "left extra packages installed"
    fi
else
    note "none"
fi

step "dotfiles"
if [ "$(git -C "$REPO" rev-parse HEAD)" != "$target_commit" ]; then
    git -C "$REPO" merge --ff-only "$target_commit"
    note "fast-forwarded checkout to $short"
fi
"$REPO/scripts/link.sh"

step "done"
cat <<'EOF'
   Open a new shell for bash changes. Log out and back in for group,
   keyring/agent, niri and Quickshell changes. Reboot if the kernel, drivers,
   display manager or other session-level packages changed. Then run:
     ./scripts/check.sh
EOF

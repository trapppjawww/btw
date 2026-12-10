#!/usr/bin/env bash
# Throwaway-VM harness for testing scripts/bootstrap.sh on a clean Arch install.
#
# Nothing here touches the host's dotfiles. The disk, ISO and firmware vars
# live in $VM_DIR (default ~/vm), outside the repo. See vm/README.md.

set -euo pipefail

VM_DIR="${VM_DIR:-$HOME/vm}"
VM_NAME="${VM_NAME:-arch-test}"
VM_DISK="$VM_DIR/$VM_NAME.qcow2"
VM_VARS="$VM_DIR/OVMF_VARS.fd"
VM_PID="$VM_DIR/$VM_NAME.pid"
VM_KNOWN="$VM_DIR/known_hosts"
VM_ISO="${VM_ISO:-$VM_DIR/archlinux-x86_64.iso}"
VM_SUMS="${VM_SUMS:-$VM_DIR/sha256sums.txt}"
VM_PORT="${VM_PORT:-2222}"
VM_USER="${VM_USER:-trapppjawww}"
VM_MEM="${VM_MEM:-6G}"
VM_CPUS="${VM_CPUS:-4}"
VM_DISK_SIZE="${VM_DISK_SIZE:-40G}"
REPO_URL="${REPO_URL:-https://github.com/trapppjawww/btw.git}"
ISO_BASE="${ISO_BASE:-https://geo.mirror.pkgbuild.com/iso/latest}"
DRY="${VM_DRY_RUN:-0}"

# Display backend for the interactive steps. Empty means pick the first one
# this QEMU actually has: qemu-base ships no display backends at all, so gtk
# comes from the separate qemu-ui-gtk package.
VM_DISPLAY="${VM_DISPLAY:-}"

# UEFI firmware, resolved by need_firmware(). Arch's edk2-ovmf ships 4MB images
# with a .4m.fd suffix and no plain .fd alias, so guessing a single path is not
# safe. Override with OVMF_CODE / OVMF_VARS_SRC if yours lives elsewhere.
OVMF_CODE="${OVMF_CODE:-}"
OVMF_VARS_SRC="${OVMF_VARS_SRC:-}"

FW_CODE=(
    /usr/share/edk2/x64/OVMF_CODE.4m.fd
    /usr/share/edk2/x64/OVMF_CODE.fd
    /usr/share/OVMF/x64/OVMF_CODE.fd
    /usr/share/ovmf/x64/OVMF_CODE.fd
)

FW_VARS=(
    /usr/share/edk2/x64/OVMF_VARS.4m.fd
    /usr/share/edk2/x64/OVMF_VARS.fd
    /usr/share/OVMF/x64/OVMF_VARS.fd
    /usr/share/ovmf/x64/OVMF_VARS.fd
)

say()  { printf '\n== %s\n' "$*"; }
info() { printf '   %s\n' "$*"; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
usage: vm.sh <command>

  create              download and verify the ISO, create the disk
  install             boot the ISO in a window, run archinstall by hand
  snapshot create     snapshot the installed system (VM must be off)
  snapshot revert     roll back to a snapshot (VM must be off)
  snapshot list       list snapshots
  boot [--display]    boot the installed system, headless by default
  stop                power the VM off cleanly and wait for QEMU to exit
  test                run bootstrap.sh and check.sh in the VM, twice
  ssh                 shell into the VM
  destroy             delete the disk and firmware vars

environment:
  VM_DIR VM_NAME VM_ISO VM_SUMS VM_PORT VM_USER VM_MEM VM_CPUS VM_DISK_SIZE
  VM_DISPLAY OVMF_CODE OVMF_VARS_SRC REPO_URL ISO_BASE
  VM_DRY_RUN=1        print what would run instead of running it
EOF
}

run() {
    if [ "$DRY" = 1 ]; then
        printf '   would run: %s\n' "$*"
    else
        "$@"
    fi
}

# Prerequisites. Tolerant of a dry run, so the plan can be inspected on a host
# that has none of the tooling yet.
require() {
    if command -v "$1" >/dev/null 2>&1; then
        return 0
    fi
    if [ "$DRY" = 1 ]; then
        printf '   note: %s is not installed - see packages/pacman.txt\n' "$1"
        return 0
    fi
    die "$1 not found - it should be in packages/pacman.txt"
}

need_file() {
    if [ -f "$1" ]; then
        return 0
    fi
    if [ "$DRY" = 1 ]; then
        printf '   note: %s does not exist yet\n' "$1"
        return 0
    fi
    die "missing $1 - $2"
}

resolve_firmware() {
    local candidate
    if [ -z "$OVMF_CODE" ]; then
        for candidate in "${FW_CODE[@]}"; do
            if [ -f "$candidate" ]; then
                OVMF_CODE="$candidate"
                break
            fi
        done
    fi
    if [ -z "$OVMF_VARS_SRC" ]; then
        for candidate in "${FW_VARS[@]}"; do
            if [ -f "$candidate" ]; then
                OVMF_VARS_SRC="$candidate"
                break
            fi
        done
    fi
}

need_firmware() {
    resolve_firmware
    if [ -n "$OVMF_CODE" ] && [ -f "$OVMF_CODE" ] \
        && [ -n "$OVMF_VARS_SRC" ] && [ -f "$OVMF_VARS_SRC" ]; then
        info "firmware: $OVMF_CODE"
        info "vars:     $OVMF_VARS_SRC"
        return 0
    fi
    if [ "$DRY" = 1 ]; then
        printf '   note: no UEFI firmware found - install edk2-ovmf\n'
        return 0
    fi
    die "no UEFI firmware found - install edk2-ovmf, or set OVMF_CODE and OVMF_VARS_SRC"
}

# Print a -display argument for the interactive steps, or fail if this QEMU has
# no usable backend. VM_DISPLAY overrides the search.
pick_display() {
    if [ -n "$VM_DISPLAY" ]; then
        printf '%s\n' "$VM_DISPLAY"
        return 0
    fi

    local available candidate
    available="$(qemu-system-x86_64 -display help 2>&1 || true)"

    for candidate in gtk sdl vnc; do
        if printf '%s\n' "$available" | grep -qx "$candidate"; then
            if [ "$candidate" = vnc ]; then
                printf 'vnc=:0\n'
            else
                printf '%s\n' "$candidate"
            fi
            return 0
        fi
    done
    return 1
}

running() {
    [ -f "$VM_PID" ] || return 1
    kill -0 "$(cat "$VM_PID")" 2>/dev/null
}

qemu_common() {
    printf '%s\n' \
        -enable-kvm -cpu host \
        -smp "$VM_CPUS" -m "$VM_MEM" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        -drive "if=pflash,format=raw,file=$VM_VARS" \
        -drive "file=$VM_DISK,if=virtio,format=qcow2" \
        -netdev "user,id=net0,hostfwd=tcp::$VM_PORT-:22" \
        -device virtio-net-pci,netdev=net0
}

vm_ssh() {
    if [ "$DRY" = 1 ]; then
        printf '   would ssh: %s\n' "$*"
        return 0
    fi
    ssh -t \
        -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="$VM_KNOWN" \
        -p "$VM_PORT" "$VM_USER@localhost" "$@"
}

# Wait until something actually speaks SSH on the forwarded port. QEMU's
# user-mode forwarding accepts the connection itself, so probing the port says
# nothing about the guest - reading the banner does, and it needs no
# authentication.
wait_ssh() {
    if [ "$DRY" = 1 ]; then
        return 0
    fi
    local tries="${1:-60}" i banner
    for i in $(seq 1 "$tries"); do
        banner="$( (
            exec 3<>"/dev/tcp/127.0.0.1/$VM_PORT" &&
            read -r -t 5 banner <&3 &&
            printf '%s' "$banner"
        ) 2>/dev/null || true )"
        case "$banner" in
            SSH-*) return 0 ;;
        esac
        sleep 5
    done
    return 1
}

# --- create -----------------------------------------------------------------
cmd_create() {
    require qemu-img
    require qemu-system-x86_64
    require curl
    need_firmware
    run mkdir -p "$VM_DIR"

    if [ ! -f "$VM_ISO" ]; then
        say "downloading the Arch ISO"
        run curl -L --fail -o "$VM_ISO" "$ISO_BASE/archlinux-x86_64.iso"
    fi

    # Arch publishes one sha256sums.txt covering the whole directory, not a
    # per-file .sha256, so fetch it independently of the ISO.
    if [ ! -f "$VM_SUMS" ]; then
        run curl -L --fail -o "$VM_SUMS" "$ISO_BASE/sha256sums.txt"
    fi

    say "verifying the ISO"
    if [ "$DRY" = 1 ]; then
        info "would check $(basename "$VM_ISO") against $(basename "$VM_SUMS")"
    else
        ( cd "$VM_DIR" && awk -v f="$(basename "$VM_ISO")" '$2 == f' "$VM_SUMS" | sha256sum -c - )
    fi

    if [ -f "$VM_DISK" ]; then
        info "disk already exists: $VM_DISK"
    else
        say "creating the disk"
        run qemu-img create -f qcow2 "$VM_DISK" "$VM_DISK_SIZE"
    fi

    if [ ! -f "$VM_VARS" ]; then
        say "copying UEFI vars"
        run cp "$OVMF_VARS_SRC" "$VM_VARS"
    fi

    say "next"
    info "./vm/vm.sh install    # boot the ISO and run archinstall by hand"
}

# --- install ----------------------------------------------------------------
cmd_install() {
    require qemu-system-x86_64
    need_firmware
    need_file "$VM_ISO" "run: ./vm/vm.sh create"
    need_file "$VM_DISK" "run: ./vm/vm.sh create"

    local display
    if ! display="$(pick_display)"; then
        die "this QEMU has no display backend - install qemu-ui-gtk (see packages/pacman.txt)"
    fi

    say "booting the ISO in a window - install Arch, then shut down"
    info "display: $display"
    case "$display" in
        vnc*) info "connect a VNC client to localhost:5900" ;;
    esac
    info "this terminal stays busy until the VM shuts down, and QEMU does not"
    info "forward its stdin to the guest - click inside the window and type there"
    info "pick UEFI, create the user $VM_USER with sudo, and take btrfs"
    info "snapshots if archinstall offers them, so the snapper units get exercised"

    mapfile -t common < <(qemu_common)
    run qemu-system-x86_64 "${common[@]}" -cdrom "$VM_ISO" -boot d -display "$display" -pidfile "$VM_PID"
}

# --- boot -------------------------------------------------------------------
cmd_boot() {
    require qemu-system-x86_64
    need_firmware
    need_file "$VM_DISK" "run: ./vm/vm.sh create"

    if running; then
        info "already running (pid $(cat "$VM_PID"))"
        return 0
    fi

    mapfile -t common < <(qemu_common)

    if [ "${1:-}" = "--display" ]; then
        local display
        if ! display="$(pick_display)"; then
            die "this QEMU has no display backend - install qemu-ui-gtk (see packages/pacman.txt)"
        fi
        run qemu-system-x86_64 "${common[@]}" -display "$display" -pidfile "$VM_PID"
    else
        run qemu-system-x86_64 "${common[@]}" -display none -daemonize -pidfile "$VM_PID"
    fi
}

# --- stop --------------------------------------------------------------------
cmd_stop() {
    if ! running; then
        info "not running"
        return 0
    fi

    local pid
    pid="$(cat "$VM_PID")"

    if [ "$DRY" = 1 ]; then
        printf '   would ssh: sudo poweroff\n'
        printf '   would wait for qemu (pid %s) to exit\n' "$pid"
        return 0
    fi

    say "powering the VM off"
    info "pid $pid"

    # A failed ssh is not fatal: the guest may already be unreachable, and QEMU
    # can still exit on its own. Fall through to waiting rather than giving up.
    vm_ssh "sudo poweroff" >/dev/null 2>&1 || true

    local tries=60 i
    for i in $(seq 1 "$tries"); do
        if ! kill -0 "$pid" 2>/dev/null; then
            rm -f "$VM_PID"
            info "stopped"
            return 0
        fi
        sleep 2
    done

    die "qemu (pid $pid) is still running after 2 minutes - power it off from the console, or kill $pid"
}

# --- snapshot ---------------------------------------------------------------
cmd_snapshot() {
    require qemu-img
    need_file "$VM_DISK" "run: ./vm/vm.sh create"
    if running; then
        die "shut the VM down first - snapshots need the disk offline"
    fi

    case "${1:-}" in
        create) run qemu-img snapshot -c "${2:-clean}" "$VM_DISK" ;;
        revert) run qemu-img snapshot -a "${2:-clean}" "$VM_DISK" ;;
        list)   run qemu-img snapshot -l "$VM_DISK" ;;
        *)      die "usage: vm.sh snapshot {create|revert|list} [name]" ;;
    esac
}

# --- test -------------------------------------------------------------------
cmd_test() {
    require ssh
    need_file "$VM_DISK" "run: ./vm/vm.sh create"

    if ! running; then
        say "booting the VM"
        cmd_boot
    fi

    say "waiting for ssh on port $VM_PORT"
    wait_ssh 60 || die "nothing is speaking SSH on port $VM_PORT - is sshd enabled in the VM?"
    info "you will be asked for the VM password a few times"

    say "installing git in the VM"
    vm_ssh "sudo pacman -S --needed --noconfirm git"

    say "cloning $REPO_URL"
    vm_ssh "rm -rf ~/dotfiles && git clone --depth 1 $REPO_URL ~/dotfiles"

    say "pass 1: bootstrap.sh"
    vm_ssh "cd ~/dotfiles && ./scripts/bootstrap.sh --yes"

    say "pass 1: check.sh"
    vm_ssh "cd ~/dotfiles && ./scripts/check.sh"

    say "pass 2: bootstrap.sh again, to prove it is idempotent"
    vm_ssh "cd ~/dotfiles && ./scripts/bootstrap.sh --yes"

    say "pass 2: check.sh"
    vm_ssh "cd ~/dotfiles && ./scripts/check.sh"

    say "done"
    info "revert with: ./vm/vm.sh snapshot revert clean"
}

# --- destroy ----------------------------------------------------------------
cmd_destroy() {
    if running; then
        die "shut the VM down first"
    fi

    say "this deletes $VM_DISK and $VM_VARS"
    local reply
    read -r -p "   type YES to continue: " reply
    if [ "$reply" != YES ]; then
        info "aborted, nothing changed"
        return 0
    fi
    run rm -f "$VM_DISK" "$VM_VARS" "$VM_PID" "$VM_KNOWN"
}

# --- dispatch ---------------------------------------------------------------
case "${1:-}" in
    create)   shift; cmd_create "$@" ;;
    install)  shift; cmd_install "$@" ;;
    boot)     shift; cmd_boot "$@" ;;
    stop)     shift; cmd_stop "$@" ;;
    snapshot) shift; cmd_snapshot "$@" ;;
    test)     shift; cmd_test "$@" ;;
    ssh)      shift; vm_ssh "$@" ;;
    destroy)  shift; cmd_destroy "$@" ;;
    ""|help|-h|--help) usage ;;
    *) die "unknown command: $1 (try: vm.sh help)" ;;
esac

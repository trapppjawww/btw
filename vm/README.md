# Testing on a VM

`vm/vm.sh` builds a throwaway Arch VM and runs `scripts/bootstrap.sh` in it, so
the restore path gets tested on a clean system instead of being taken on faith.

The disk, ISO and UEFI vars live in `$VM_DIR` (default `~/vm`), outside the
repo - nothing large is ever committed.

The hypervisor is part of the setup: `qemu-base` and `edk2-ovmf` come from
`packages/pacman.txt` and `kvm` from `groups.txt`, so `bootstrap.sh` installs
everything this harness needs.

## One-time setup

```bash
./vm/vm.sh create     # download + verify the ISO, make the disk
./vm/vm.sh install    # boot the ISO in a window
```

`install` opens a QEMU window on the Arch ISO. Run archinstall by hand:

- UEFI
- user `trapppjawww` with sudo (or set `VM_USER` to match the name you pick)
- btrfs snapshots, if archinstall offers them - otherwise `bootstrap.sh` skips
  the snapper units and `check.sh` reports them as a note

The harness reaches the VM over SSH, and archinstall does not enable sshd, so
once the install finishes, boot the new system with a window and turn it on:

```bash
./vm/vm.sh boot --display
# log in at the console, then:
sudo systemctl enable --now sshd
sudo poweroff
```

Shut the VM down, then take a snapshot of the clean system:

```bash
./vm/vm.sh snapshot create clean
```

## Running the test

```bash
./vm/vm.sh test
```

It boots the VM headless, waits for the forwarded SSH port, clones the repo
over HTTPS (public, so no keys needed in the VM), then runs:

1. `bootstrap.sh --yes`, then `check.sh`
2. `bootstrap.sh --yes` again, then `check.sh` - to prove it is idempotent

You'll be asked for the VM password a few times. To make it unattended, add a
sudoers drop-in inside the VM once:

```bash
echo "$USER ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/vmtest
```

## Iterating

```bash
./vm/vm.sh snapshot revert clean    # VM must be off
./vm/vm.sh test
```

Reverting to the post-install snapshot gives you a genuine fresh-machine run
every time, which is the only way to catch a bootstrap step that only works
because the host already had something installed.

## What this does and does not prove

**Proves:** the `pacman.conf` copy and multilib ordering, all 67 package names
installing on a clean system, every service enable, the group add, the ly patch,
`dconf load`, `link.sh`'s symlink-and-backup logic, idempotency, and `check.sh`
coming back clean.

**Does not:** niri actually rendering, NVIDIA, the brightness keys,
Steam/Discord/Brave, or the keyring and commit-signing flow - the VM has no keys
in it.

## Knobs

Everything is an environment variable, so nothing needs editing:

```bash
VM_DIR=~/vm VM_MEM=8G VM_CPUS=6 VM_PORT=2222 VM_USER=trapppjawww ./vm/vm.sh test
VM_DRY_RUN=1 ./vm/vm.sh create               # print what would run, change nothing
VM_ISO=/path/to/arch.iso ./vm/vm.sh create   # reuse an ISO you already have
```

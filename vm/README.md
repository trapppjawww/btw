# Testing on a VM

`vm/vm.sh` builds a throwaway Arch VM and runs `scripts/bootstrap.sh` in it, so
the restore path gets tested on a clean system instead of being taken on faith.

The disk, ISO and UEFI vars live in `$VM_DIR` (default `~/vm`), outside the
repo - nothing large is ever committed.

The hypervisor is part of the setup: `qemu-base`, `qemu-ui-gtk` and `edk2-ovmf`
come from `packages/common.txt` and `kvm` from `groups.txt`, so `bootstrap.sh`
installs everything this harness needs.

## One-time setup

```bash
./vm/vm.sh create     # download + verify the ISO, make the disk
./vm/vm.sh install    # boot the ISO in a window
```

`install` opens a QEMU window on the Arch ISO. Note that the terminal you
launched it from stays busy until the VM shuts down, and QEMU does not forward
its stdin to the guest - click inside the window and type there.

From here you can either run archinstall by hand or use the unattended path
below. The unattended path is much less fragile.

## Unattended install

Serve the scripts and your public key from the host:

```bash
mkdir -p ~/vm/share
cp vm/install.py vm/setup.sh ~/.ssh/id_ed25519.pub ~/vm/share/
python3 -m http.server 8000 --bind 0.0.0.0 --directory ~/vm/share
```

The guest reaches the host at `10.0.2.2`, and QEMU's user-mode forwarding
targets the host's real address - binding to `127.0.0.1` does not work.

In the live environment, once, by hand:

```bash
curl -sS http://10.0.2.2:8000/setup.sh | bash
```

That installs your public key for root and starts sshd. Everything after that
runs from the host:

```bash
ssh -p 2222 root@localhost
curl -sS http://10.0.2.2:8000/install.py -o /tmp/install.py
VM_PASSWORD=somepassword python3 /tmp/install.py
```

`install.py` builds a deliberately minimal system - no desktop profile, no
encryption, no swap - because `bootstrap.sh` installs everything else. It also
injects your public key and a NOPASSWD sudoers drop-in so `vm.sh test` runs
unattended. That sudoers file is test scaffolding for a throwaway VM; do not
copy it to a machine you care about.

Power off when it prints `INSTALL DONE` - the install session has the ISO
attached with `-boot d`, so a reboot drops you back into the live environment.

## Manual install

If you prefer archinstall in the window:

- UEFI, and the 40 GiB virtio disk (`/dev/vda`)
- user `trapppjawww` with a password and sudo (or set `VM_USER`)
- no desktop profile - `bootstrap.sh` installs everything
- btrfs snapshots if offered; otherwise the snapper units are skipped

archinstall does not enable sshd, so once the install finishes, boot the new
system with a window and turn it on:

```bash
./vm/vm.sh boot --display
# log in at the console, then:
sudo systemctl enable --now sshd
sudo poweroff
```

## Snapshot, then test

```bash
./vm/vm.sh snapshot create clean
./vm/vm.sh test
```

`test` boots the VM headless, waits for an SSH banner on the forwarded port,
clones the repo over HTTPS (public, so no keys needed in the VM), then runs:

1. `bootstrap.sh --yes`, then `check.sh`
2. `bootstrap.sh --yes` again, then `check.sh` - to prove it is idempotent

## Iterating

```bash
./vm/vm.sh stop                     # snapshots need the disk offline
./vm/vm.sh snapshot revert clean
./vm/vm.sh test
```

`stop` asks the guest to power off and then waits for QEMU to actually exit, so
you never have to guess whether the disk is free.

Reverting to the post-install snapshot gives you a genuine fresh-machine run
every time, which is the only way to catch a bootstrap step that only works
because the host already had something installed.

## What this does and does not prove

**Proves:** the `pacman.conf` copy and multilib ordering, all package names from
the manifest installing on a clean system, every service enable, the group
add, the `/etc` files (greetd/PAM), `dconf load`, `link.sh`'s
symlink-and-backup logic, idempotency, and `check.sh` coming back clean.

**Does not:** niri actually rendering, NVIDIA, the brightness keys,
Steam/Discord/Brave, or the keyring and commit-signing flow - the VM has no keys
in it.

## Knobs

Everything is an environment variable, so nothing needs editing:

```bash
VM_DIR=~/vm VM_MEM=8G VM_CPUS=6 VM_PORT=2222 VM_USER=trapppjawww ./vm/vm.sh test
VM_DRY_RUN=1 ./vm/vm.sh create               # print what would run, change nothing
VM_ISO=/path/to/arch.iso ./vm/vm.sh create   # reuse an ISO you already have
VM_DISPLAY=gtk ./vm/vm.sh install            # force a display backend
```

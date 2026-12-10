# btw

Dotfiles and system manifest for an Arch + niri machine.

## What's here

```
home/            symlinked into ~ by scripts/link.sh
etc/             system files copied into /etc by scripts/bootstrap.sh
packages/        pacman.txt (repo packages), aur.txt (manual builds)
services/        system.txt and user.txt - units to enable
settings/        dconf.ini - loaded with `dconf load /`
groups.txt       supplementary groups your user must be in
scripts/         link.sh, bootstrap.sh, check.sh
vm/              vm.sh - throwaway Arch VM for testing bootstrap.sh
```

## Restore on a fresh install

This repo does not automate the install itself. Install Arch however you like
(archinstall with LUKS + btrfs subvolumes is what this machine used), create
your user **with sudo**, then:

```bash
sudo pacman -S git
git clone git@github.com:trapppjawww/btw.git ~/dotfiles
cd ~/dotfiles
./scripts/bootstrap.sh
```

Then build the AUR packages listed in `packages/aur.txt`, and log out and back
in so gnome-keyring gets unlocked by PAM and any added group takes effect.

## What bootstrap.sh does

1. `etc/pacman.conf` into `/etc` - shows a diff and asks first, backs up the
   old file. This has to happen before installing anything, because steam
   needs multilib.
2. `pacman -Syu --needed` with everything in `packages/pacman.txt`, hypervisor
   included.
3. Enables the units in `services/system.txt` and `services/user.txt`. It skips
   the snapper timers with a warning if `/etc/snapper/configs` is empty, and
   warns if a different display manager is enabled.
4. Adds you to the groups in `groups.txt`.
5. Sets `allow_empty_password = false` in `/etc/ly/config.ini`. ly ships it as
   `true`, which lets an empty password log in.
6. `dconf load / < settings/dconf.ini`.
7. `scripts/link.sh`, which symlinks `home/` into place and backs up anything
   it replaces.

It is safe to re-run: packages use `--needed`, service enables and group adds
are idempotent, and `link.sh` only fixes what is wrong.

It assumes you already have sudo, and it will not add you to the sudo group.

## What it does not do

- The install: disk layout, LUKS, LVM, btrfs subvolumes, snapper configs.
- AUR packages - see `packages/aur.txt`.
- The games drive: the format script, the `/mnt/ssd` fstab entry, and the Steam
  library on it are all outside this repo.
- SSH keys, git identity and `gh auth` - machine-specific and interactive.

## Checking for drift

```bash
./scripts/check.sh
```

Reports packages in the manifest that aren't installed, installed packages that
aren't in the manifest, units that aren't enabled, missing group membership, and
any tracked file that is missing, unlinked or has different content. It changes
nothing and exits non-zero if it finds drift.

## Testing

`vm/vm.sh` builds a throwaway Arch VM and runs `bootstrap.sh` in it twice, so
the restore path is tested on a clean system rather than assumed. See
[vm/README.md](vm/README.md).

The hypervisor is part of the setup, not an extra: `qemu-base` and `edk2-ovmf`
are in `packages/pacman.txt`, and `kvm` is in `groups.txt`, so a rebuilt machine
can run the tests too.

## Notes

- **The niri config is niri 26.04's default plus two lines**
  (`repeat-delay 225`, `repeat-rate 60`). The `output "eDP-1"` block is niri's
  commented-out template, so niri auto-configures the display. After a niri
  upgrade, re-diff against `/usr/share/doc/niri/default-config.kdl` to pick up
  new default binds.
- **`SSH_AUTH_SOCK` is exported from `.bashrc`**, not from a niri `environment`
  block, so it is available in terminals but not in apps niri launches
  directly. No GUI git client is installed, so nothing needs it today.
- **gnome-keyring is unlocked by PAM at login.** `/etc/pam.d/ly` already ships
  the `pam_gnome_keyring.so` hooks, inert until the module is installed.
  `gcr-ssh-agent` loads the keys from the keyring; verify with `ssh-add -l`
  after a re-login.
- **Commits are SSH-signed.** The signing key has to be registered on GitHub as
  a *Signing Key* (not an Authentication Key) for commits to show as Verified.
- SSH keys are never tracked here.

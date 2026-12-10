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

### 1. Install Arch

This repo does not automate the install. archinstall or a manual install, with:

- UEFI
- LUKS + LVM + btrfs subvolumes (`@`, `@home`, `@log`, `@pkg`)
- snapper configs - without them `bootstrap.sh` skips the two snapper timers
- a user `trapppjawww` **with sudo**
- working network

### 2. Clone and bootstrap

```bash
sudo pacman -S git
git clone https://github.com/trapppjawww/btw.git ~/dotfiles
cd ~/dotfiles
./scripts/bootstrap.sh          # add --yes to run it unattended
```

Clone over HTTPS: a fresh machine has no SSH keys yet. Switch the remote back
to SSH in step 5.

### 3. AUR packages

Manual by design; `bootstrap.sh` prints these when it finishes.

```bash
git clone https://aur.archlinux.org/brave-origin-bin.git
cd brave-origin-bin && makepkg -fcsi
```

### 4. Log out and back in

gnome-keyring is unlocked by PAM at login, `gcr-ssh-agent` loads your keys from
it, and the `kvm` group takes effect. Confirm with:

```bash
ssh-add -l
```

### 5. Git identity and signing

Machine-specific and interactive, so `bootstrap.sh` does not do it.

```bash
ssh-keygen -t ed25519 -C "trapppjawww@arch" -f ~/.ssh/id_ed25519
ssh-keygen -t ed25519 -C "trapppjawww@arch signing" -f ~/.ssh/id_ed25519_signing
```

Upload the first to GitHub as an **Authentication Key** and the second as a
**Signing Key** - the second is what makes commits show as Verified. Then:

```bash
git config --global user.name tj
git config --global user.email 238725676+trapppjawww@users.noreply.github.com
git config --global init.defaultBranch main
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_ed25519_signing.pub
git config --global commit.gpgsign true
git config --global tag.gpgsign true
git config --global gpg.ssh.allowedSignersFile ~/.ssh/allowed_signers
echo "238725676+trapppjawww@users.noreply.github.com ssh-ed25519 <signing pubkey>" > ~/.ssh/allowed_signers
git -C ~/dotfiles remote set-url origin git@github.com:trapppjawww/btw.git
```

Give both keys a passphrase equal to your login password and the keyring
unlocks them at login. `gh auth login` is optional, for repo management.

### 6. The games drive

Not versioned, so manual: the format script, the `/mnt/ssd` fstab entry, and
the Steam library on it.

### 7. Verify

```bash
cd ~/dotfiles && ./scripts/check.sh
```

Clean means the machine matches the repo; see Checking for drift below.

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

# btw

Dotfiles and system manifest for an Arch + niri machine.

## What's here

```
home/            symlinked into ~ by scripts/link.sh
etc/             system files copied into /etc by scripts/bootstrap.sh
packages/        common.txt, features/, machines/, aur.txt
services/        system.txt and user.txt - units to enable
settings/        dconf.ini - loaded with `dconf load /`
groups.txt       supplementary groups your user must be in
scripts/         hardware, manifest, link, bootstrap, check, update
vm/              vm.sh - throwaway Arch VM for testing bootstrap.sh
```

`packages/common.txt` is the hardware-independent package baseline.
`packages/features/` holds vendor packages selected by CPU and GPU detection,
and `packages/machines/` holds per-machine packages and quirks. `scripts/manifest.sh`
combines them for the current machine:

```bash
./scripts/manifest.sh explain
./scripts/manifest.sh packages
```

## Restore on a fresh install

### 1. Install Arch

This repo does not automate the install. archinstall or a manual install, with:

- UEFI
- LUKS + LVM + btrfs subvolumes (`@`, `@home`, `@log`, `@pkg`)
- snapper configs - without them `bootstrap.sh` skips the two snapper timers
- a user **with sudo**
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

The script prints the detected hardware features and resolved package count.
If the GPU is unsupported or a feature fragment is missing, it stops rather
than silently installing the wrong drivers. `BTW_FEATURES` can override
detection for unusual hardware; see `scripts/hardware.sh`.

### 3. AUR packages

Manual by design; `bootstrap.sh` prints the missing ones when it finishes.
Build in the order listed in `packages/aur.txt` (`argagg` before
`appimagelauncher`):

```bash
git clone https://aur.archlinux.org/argagg.git
(cd argagg && makepkg -fcsi)
git clone https://aur.archlinux.org/appimagelauncher.git
(cd appimagelauncher && makepkg -fcsi)
git clone https://aur.archlinux.org/brave-origin-bin.git
(cd brave-origin-bin && makepkg -fcsi)
```

`appimagelauncher`'s build installs its split `appimagelauncher-debug` package
too; that package is listed in `packages/aur-provided.txt`, not built separately.

### 4. Log out and back in

gnome-keyring is unlocked by PAM at login and `gcr-ssh-agent` starts with the
session. It lists public keys from `~/.ssh`; encrypted keys can sign without a
prompt once their passphrase is stored in the login keyring. The `kvm` group
also takes effect. Confirm the agent is running with:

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
# Optional: also add the old auth key to verify commits signed before the switch.
git -C ~/dotfiles remote set-url origin git@github.com:trapppjawww/btw.git
```

Give both keys a passphrase equal to your login password. On first use,
gcr-ssh-agent needs that passphrase stored in the login keyring so it can sign
without prompting. If it does not offer to remember it, store it explicitly:

```bash
secret-tool store --label="SSH key: id_ed25519_signing" \
  unique "ssh-store:$HOME/.ssh/id_ed25519_signing"
```

`ssh-add -l` only shows that a public key is listed, not that its passphrase is
stored. Test with a signed commit; it should not prompt. `gh auth login` is
optional, for repo management.

### 6. The games drive

Not versioned, so manual: the format script, the `/mnt/ssd` fstab entry, and
the Steam library on it.

### 7. Verify

```bash
cd ~/dotfiles && ./scripts/check.sh
```

Clean means the machine matches the resolved repo target; see Checking for
drift below.

## Updating an existing machine

`update.sh` converges an existing clone to a commit without changing the
symlinked dotfiles until packages and `/etc` files are ready:

```bash
cd ~/dotfiles
git fetch origin
./scripts/update.sh --to origin/main --dry-run
./scripts/update.sh --to origin/main
./scripts/check.sh
```

It fetches the target into a temporary directory, resolves that machine's
hardware features, and previews pending package, `/etc`, service, group and
dotfile changes. On apply it snapshots with snapper, installs missing official
and AUR packages, applies `/etc` files, enables units, loads dconf, then
fast-forwards the checkout and runs `link.sh`.

Extra explicit packages are removed only with `--prune` or after an explicit
interactive confirmation; `--yes` alone never removes packages. When pruning,
a competing `display-manager.service` alias is disabled so `greetd` owns tty1
on the next boot. The first rollout of `update.sh` itself has to be pulled
manually because older clones do not have it yet.

## What bootstrap.sh does

1. `etc/pacman.conf` into `/etc` - shows a diff and asks first, backs up the
   old file. This has to happen before installing anything, because steam
   needs multilib.
2. Resolves and installs the official package manifest with
   `pacman -Syu --needed`, including hardware features such as microcode and
   GPU userspace, then copies the remaining files in `etc/` into `/etc`.
3. Enables the units in `services/system.txt` and `services/user.txt`. It skips
   the snapper timers with a warning if `/etc/snapper/configs` is empty, and
   warns if a different display manager is enabled. `greetd` takes over tty1
   from `ly` (which stays installed as a fallback until the greeter is
   verified).
4. Adds you to the groups in `groups.txt` and the `greeter` account to `video`.
5. Keeps `allow_empty_password = false` in `/etc/ly/config.ini` for the ly
   fallback. ly ships it as `true`, which lets an empty password log in.
6. `dconf load / < settings/dconf.ini`.
7. `scripts/link.sh`, which symlinks `home/` into place, backs up anything it
   replaces, and prunes symlinks for files removed from the repo.

It is safe to re-run: packages use `--needed`, service enables and group adds
are idempotent, and `link.sh` only fixes what is wrong.

It assumes you already have sudo, and it will not add you to the sudo group.

## What it does not do

- The install: disk layout, LUKS, LVM, btrfs subvolumes, snapper configs.
- AUR packages - see `packages/aur.txt`.
- The games drive: the format script, the `/mnt/ssd` fstab entry, and the Steam
  library on it are all outside this repo.
- SSH keys, git identity and `gh auth` - machine-specific and interactive.
- Removing `ly` automatically once the Quickshell greeter is verified.

## Checking for drift

```bash
./scripts/check.sh
```

Reports resolved hardware features, packages missing from or extra to the
resolved manifest, units that aren't enabled, missing group membership,
missing/unlinked/changed dotfiles, `/etc` differences, missing dconf keys
(matched per section), and the ly empty-password setting. It changes nothing
and exits non-zero if it finds drift.

## Testing

`vm/vm.sh` builds a throwaway Arch VM and runs `bootstrap.sh` in it twice, so
the restore path is tested on a clean system rather than assumed. See
[vm/README.md](vm/README.md).

The hypervisor is part of the setup, not an extra: `qemu-base` and `edk2-ovmf`
are in `packages/common.txt`, and `kvm` is in `groups.txt`, so a rebuilt
machine can run the tests too.

## Notes

- **The niri config is niri 26.04's default plus `repeat-delay`/`repeat-rate`
  and a startup line for Quickshell.** Quickshell lives in
  `home/.config/quickshell/` and provides the bar, wallpaper, notifications,
  launcher, lock screen, OSD and control center. The wallpaper ships at
  `home/.config/btw/wallpaper.png` and is referenced through `$HOME`, so no
  path contains a username. After a niri upgrade, re-diff against
  `/usr/share/doc/niri/default-config.kdl` to pick up new default binds.
- **The login greeter is greetd + Quickshell.** greetd runs a minimal niri
  session from `etc/greetd/niri.kdl` as the `greeter` user, and Quickshell
  loads the greeter copy in `etc/greetd/quickshell/` (a readable copy of
  `Theme.qml` and the wallpaper lives there because the greeter cannot read
  `$HOME`). After authentication it launches `/usr/bin/niri-session`. `ly`
  remains installed but disabled as a fallback; remove it from
  `packages/common.txt` once the greeter is verified. If you change
  `home/.config/quickshell/Theme.qml`, copy it to
  `etc/greetd/quickshell/Theme.qml` (`scripts/check.sh` reports drift).
- **Local shell functions are preserved.** `.bashrc` sources
  `~/.config/bash/functions.d/*.bash` if present and adds `~/.local/bin` to
  `PATH`; those files are intentionally not tracked.
- **`SSH_AUTH_SOCK` is exported from `.bashrc`**, not from a niri `environment`
  block, so it is available in terminals but not in apps niri launches
  directly. No GUI git client is installed, so nothing needs it today.
- **gnome-keyring is unlocked by PAM at login.** `etc/pam.d/greetd` carries the
  same `pam_gnome_keyring.so` hooks as `/etc/pam.d/ly`, inert until the module
  is installed.
  `gcr-ssh-agent` lists public keys from `~/.ssh` and gets encrypted keys'
  passphrases from the login keyring. A listed key is not proof that signing
  will work without a prompt; verify with a signed commit after re-login.
- **Commits are SSH-signed.** The signing key has to be registered on GitHub as
  a *Signing Key* (not an Authentication Key) for commits to show as Verified.
- SSH keys are never tracked here.

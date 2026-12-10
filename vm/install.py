#!/usr/bin/env python3
"""Unattended Arch install for the btw VM test harness.

Run as root in the Arch live environment, after vm/setup.sh has put the host's
public key in /root/.ssh/authorized_keys:

    VM_PASSWORD=somepassword python3 /tmp/install.py

Deliberately minimal: no desktop profile, no encryption, no swap. The point is
to exercise scripts/bootstrap.sh, which installs everything else.

It also injects the host's public key and a NOPASSWD sudoers drop-in into the
installed system, so `vm.sh test` runs unattended. That is test scaffolding for
a throwaway VM - do not copy it into a machine you care about.
"""

import os
from pathlib import Path

from archinstall.default_profiles.minimal import MinimalProfile
from archinstall.lib.disk.device_handler import device_handler
from archinstall.lib.disk.filesystem import FilesystemHandler
from archinstall.lib.installer import Installer
from archinstall.lib.models import Bootloader
from archinstall.lib.models.device import (
    DeviceModification,
    DiskLayoutConfiguration,
    DiskLayoutType,
    FilesystemType,
    ModificationStatus,
    PartitionFlag,
    PartitionModification,
    PartitionType,
    Size,
    Unit,
)
from archinstall.lib.models.profile import ProfileConfiguration
from archinstall.lib.models.users import Password, User
from archinstall.lib.profile.profiles_handler import profile_handler

MOUNT = Path('/mnt')
USER = 'trapppjawww'
HOSTNAME = 'archvm'

PASSWORD = os.environ.get('VM_PASSWORD', '')
if not PASSWORD:
    raise SystemExit('set VM_PASSWORD before running this')

device = device_handler.get_device(Path('/dev/vda'))
if not device:
    raise SystemExit('no /dev/vda')

sector = device.device_info.sector_size
mod = DeviceModification(device, wipe=True)

mod.add_partition(PartitionModification(
    status=ModificationStatus.CREATE,
    type=PartitionType.PRIMARY,
    start=Size(1, Unit.MiB, sector),
    length=Size(512, Unit.MiB, sector),
    mountpoint=Path('/boot'),
    fs_type=FilesystemType.FAT32,
    # Both flags are required: is_boot() looks for BOOT and is_efi() for ESP,
    # and add_bootloader() needs both partitions to resolve.
    flags=[PartitionFlag.BOOT, PartitionFlag.ESP],
))

mod.add_partition(PartitionModification(
    status=ModificationStatus.CREATE,
    type=PartitionType.PRIMARY,
    start=Size(513, Unit.MiB, sector),
    length=Size(30, Unit.GiB, sector),
    mountpoint=Path('/'),
    fs_type=FilesystemType.EXT4,
    mount_options=[],
))

disk_config = DiskLayoutConfiguration(
    config_type=DiskLayoutType.Default,
    device_modifications=[mod],
)

FilesystemHandler(disk_config).perform_filesystem_operations()

pubkey = Path('/root/.ssh/authorized_keys').read_text().strip()

with Installer(MOUNT, disk_config, kernels=['linux'], silent=True) as installation:
    installation.mount_ordered_layout()
    installation.minimal_installation(hostname=HOSTNAME)
    installation.add_additional_packages(['networkmanager', 'openssh', 'git', 'sudo'])

    # sshd is only here so vm.sh can reach the VM. The manifest does not list
    # openssh, and the real machine has it as a dependency rather than an
    # explicit install - so mark it the same way, or check.sh reports it as
    # drift the moment the first pass finishes.
    installation.arch_chroot('pacman -D --asdeps openssh')
    installation.add_bootloader(Bootloader.Systemd)
    installation.enable_service(['NetworkManager', 'sshd'])
    installation.create_users(User(USER, Password(plaintext=PASSWORD), True))

    ssh_dir = MOUNT / 'home' / USER / '.ssh'
    ssh_dir.mkdir(parents=True, exist_ok=True)
    (ssh_dir / 'authorized_keys').write_text(pubkey + '\n')

    sudoers = MOUNT / 'etc' / 'sudoers.d' / 'vmtest'
    sudoers.parent.mkdir(parents=True, exist_ok=True)
    sudoers.write_text(f'{USER} ALL=(ALL) NOPASSWD:ALL\n')

    installation.arch_chroot(f'chmod 700 /home/{USER}/.ssh')
    installation.arch_chroot(f'chmod 600 /home/{USER}/.ssh/authorized_keys')
    installation.arch_chroot(f'chown -R {USER}:{USER} /home/{USER}/.ssh')
    installation.arch_chroot('chmod 440 /etc/sudoers.d/vmtest')

    profile_handler.install_profile_config(installation, ProfileConfiguration(MinimalProfile()))

    # guided.py calls this last; the "automated" examples do not, and would
    # leave a system with no fstab. It appends, so call it exactly once.
    installation.genfstab()

print('INSTALL DONE')

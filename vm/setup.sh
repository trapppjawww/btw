#!/bin/sh
# Run inside the Arch live environment to let the host in over SSH:
#
#     curl -sS http://10.0.2.2:8000/setup.sh | bash
#
# Installs the host's public key for root and starts sshd, so the install can
# be driven from the host instead of typed into a QEMU window.
#
# SETUP_BASE overrides the server address if vm.sh serve uses another port.

set -e

base="${SETUP_BASE:-http://10.0.2.2:8000}"

echo "== adding the host's public key =="
mkdir -p /root/.ssh
curl -sS "$base/id_ed25519.pub" -o /root/.ssh/authorized_keys
chmod 700 /root/.ssh
chmod 600 /root/.ssh/authorized_keys

echo "== starting sshd =="
systemctl start sshd

echo "== done =="
echo "sshd: $(systemctl is-active sshd)"
ip -4 -o addr show scope global 2>/dev/null | awk '{print "addr: " $2, $4}'

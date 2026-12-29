#!/bin/sh
# Minimal environment for the greetd greeter session. greetd starts the greeter
# without a logind/PAM session, so create a private runtime directory ourselves.
set -eu

export XDG_RUNTIME_DIR="$(mktemp -d /tmp/greeter-runtime.XXXXXX)"
cleanup() {
    rm -rf "$XDG_RUNTIME_DIR"
}
trap cleanup EXIT INT TERM

if [ -d /var/lib/greeter ] && [ -w /var/lib/greeter ]; then
    export HOME=/var/lib/greeter
else
    export HOME="$XDG_RUNTIME_DIR/home"
    mkdir -p "$HOME"
fi

export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_CACHE_HOME="$HOME/.cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"

dbus-run-session -- niri -c /etc/greetd/niri.kdl

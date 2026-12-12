#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '

# Drop duplicate history entries, and ignore commands that start with a space.
export HISTCONTROL="erasedups:ignorespace"

# Starship replaces PS1 when it is installed. The line above remains the
# fallback for a shell started before the package exists.
if command -v starship >/dev/null 2>&1; then
    eval "$(starship init bash)"
fi

# Suggest a package when a command is not installed. Needs the pkgfile database.
if [ -r /usr/share/doc/pkgfile/command-not-found.bash ]; then
    source /usr/share/doc/pkgfile/command-not-found.bash
fi

# SSH agent (gcr-ssh-agent, keys loaded from gnome-keyring at login).
# Only set it if the session didn't already provide one.
if [ -z "${SSH_AUTH_SOCK:-}" ] && [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/gcr/ssh"
fi

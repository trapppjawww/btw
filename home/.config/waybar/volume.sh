#!/bin/sh
# Control the sink that is actually playing, not whichever device
# happens to be @DEFAULT_SINK@ (often the muted HDMI monitor).
PACTL=/usr/sbin/pactl

display=$($PACTL list short sinks | awk '
    $NF == "RUNNING" { running = $2 }
    $2 !~ /[Hh][Dd][Mm][Ii]/ { analog = $2 }
    { fallback = $2 }
    END {
        if (running != "") print running
        else if (analog != "") print analog
        else print fallback
    }
')

case "$1" in
    toggle)
        [ -n "$display" ] && $PACTL set-sink-mute "$display" toggle
        ;;
    up)
        [ -n "$display" ] && $PACTL set-sink-mute "$display" 0
        [ -n "$display" ] && $PACTL set-sink-volume "$display" +5%
        ;;
    down)
        [ -n "$display" ] && $PACTL set-sink-mute "$display" 0
        [ -n "$display" ] && $PACTL set-sink-volume "$display" -5%
        ;;
esac

if [ -z "$display" ]; then
    printf '{"text":"--","alt":"muted","class":"muted","tooltip":"No output"}\n'
    exit 0
fi

volume=$($PACTL get-sink-volume "$display" | grep -o '[0-9]*%' | head -1)
name=$($PACTL list sinks | awk -v sink="$display" '
    $1 == "Name:" && $2 == sink { found = 1 }
    found && $1 == "Description:" {
        sub(/^[[:space:]]*Description:[[:space:]]*/, "")
        print
        exit
    }
')

if $PACTL get-sink-mute "$display" | grep -q 'yes'; then
    alt="muted"
    shown="0%"
else
    alt="unmuted"
    shown="$volume"
fi

printf '{"text":"%s","alt":"%s","class":"%s","tooltip":"%s %s"}\n' \
    "$shown" "$alt" "$alt" "$name" "$volume"

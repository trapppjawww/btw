#!/bin/sh
# Control real microphones, not monitor sources and not whichever
# device happens to be @DEFAULT_SOURCE@ (often the webcam).
PACTL=/usr/sbin/pactl

sources=$($PACTL list short sources | awk '$2 ~ /^alsa_input\./ { print $2 }')

# Prefer a dedicated mic over a webcam when both exist.
display=""
fallback=""
for source in $sources; do
    fallback=$source
    case $source in
        *[Ww]ebcam*|*[Cc]920*) ;;
        *) display=$source; break ;;
    esac
done
[ -n "$display" ] || display=$fallback

mute_state() {
    $PACTL get-source-mute "$1" | grep -q 'yes'
}

set_all() {
    target=$1
    for source in $sources; do
        $PACTL set-source-mute "$source" "$target"
    done
}

case "$1" in
    toggle)
        any_open=0
        for source in $sources; do
            mute_state "$source" || any_open=1
        done
        if [ "$any_open" -eq 1 ]; then
            set_all 1
        else
            set_all 0
        fi
        ;;
    up)
        [ -n "$display" ] && $PACTL set-source-mute "$display" 0
        [ -n "$display" ] && $PACTL set-source-volume "$display" +5%
        ;;
    down)
        [ -n "$display" ] && $PACTL set-source-mute "$display" 0
        [ -n "$display" ] && $PACTL set-source-volume "$display" -5%
        ;;
esac

if [ -z "$display" ]; then
    printf '{"text":"--","alt":"muted","class":"muted","tooltip":"No microphone"}\n'
    exit 0
fi

volume=$($PACTL get-source-volume "$display" | grep -o '[0-9]*%' | head -1)
name=$($PACTL list sources | awk -v source="$display" '
    $1 == "Name:" && $2 == source { found = 1 }
    found && $1 == "Description:" {
        sub(/^[[:space:]]*Description:[[:space:]]*/, "")
        print
        exit
    }
')

if mute_state "$display"; then
    alt="muted"
    state="muted"
    shown="0%"
else
    alt="unmuted"
    state="live"
    shown="$volume"
fi

printf '{"text":"%s","alt":"%s","class":"%s","tooltip":"%s gain %s (%s)"}\n' \
    "$shown" "$alt" "$alt" "$name" "$volume" "$state"

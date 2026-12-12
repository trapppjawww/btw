#!/bin/sh
volume=$(pactl get-sink-volume @DEFAULT_SINK@ | grep -o '[0-9]*%' | head -1)
mute=$(pactl get-sink-mute @DEFAULT_SINK@ | grep -q 'yes' && echo "yes" || echo "no")

if [ "$mute" = "yes" ]; then
    icon="MUTED"
else
    icon="VOL"
fi

echo "{\"text\": \"$icon $volume\", \"alt\": \"$mute\", \"class\": \"$mute\"}"
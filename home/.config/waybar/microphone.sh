#!/bin/sh
volume=$(pactl get-source-volume @DEFAULT_SOURCE@ | grep -o '[0-9]*%' | head -1)
mute=$(pactl get-source-mute @DEFAULT_SOURCE@ | grep -q 'yes' && echo "yes" || echo "no")

if [ "$mute" = "yes" ]; then
    icon="MUTED"
else
    icon="MIC"
fi

echo "{\"text\": \"$icon $volume\", \"alt\": \"$mute\", \"class\": \"$mute\"}"
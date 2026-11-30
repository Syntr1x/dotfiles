#!/bin/bash
# little-zen.sh — open Zen's "Little Zen" window from anywhere (SUPER + L)
set -euo pipefail

ZEN_BIN="$HOME/zen/zen"
ZEN_KEY="L"         
LITTLE_TITLE="Little Zen"

# Address of a regular Zen window (falls back to any Zen window).
find_zen() {
    hyprctl clients -j | python3 -c '
import json, sys

regular = None
fallback = None
for client in json.load(sys.stdin):
    if client.get("class") != "zen":
        continue
    fallback = fallback or client["address"]
    if client.get("title") != "Little Zen":
        regular = client["address"]
        break
print(regular or fallback or "")
'
}

addr="$(find_zen)"

# Zen isn't running: start it and wait for its window to show up.
if [ -z "$addr" ]; then
    setsid "$ZEN_BIN" >/dev/null 2>&1 &
    for _ in $(seq 1 100); do
        sleep 0.1
        addr="$(find_zen)"
        if [ -n "$addr" ]; then
            break
        fi
    done
    [ -n "$addr" ] || exit 0
    sleep 1   # let the browser chrome finish starting up
fi

hyprctl dispatch "hl.dsp.send_shortcut({ mods = \"ALT\", key = \"$ZEN_KEY\", window = \"address:$addr\" })" >/dev/null

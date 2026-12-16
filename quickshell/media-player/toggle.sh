#!/bin/bash
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! qs kill --path "$HERE/shell.qml" 2>/dev/null; then
    nohup qs -n -p "$HERE/shell.qml" >/dev/null 2>&1 & disown
fi

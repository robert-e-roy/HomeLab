#!/bin/zsh
TITLE="$1"
BODY="$2"
osascript - "$TITLE" "$BODY" <<"EOF"
on run argv
    set theTitle to item 1 of argv
    set theBody to item 2 of argv
    display notification theBody with title "K8" subtitle theTitle
end run
EOF

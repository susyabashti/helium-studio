#!/bin/bash
# Gives GitHub's Mac a display like that of a MacBook Pro, and a projector next to it. They stay until the job ends.
set -e
cd "$(dirname "$0")"
clang -fobjc-arc -framework AppKit display.m -o "$RUNNER_TEMP/display"
defaults write com.apple.dock autohide -bool true
killall Dock || true
nohup "$RUNNER_TEMP/display" 1512 945 > "$RUNNER_TEMP/display-1.txt" 2>&1 &
sleep 6
nohup "$RUNNER_TEMP/display" 960 540 second > "$RUNNER_TEMP/display-2.txt" 2>&1 &
sleep 6
cat "$RUNNER_TEMP/display-1.txt" "$RUNNER_TEMP/display-2.txt"

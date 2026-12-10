#!/bin/zsh
# Builds Pulsar and installs it into /Applications (or ~/Applications if that
# isn't writable), replacing any older copy, then opens it.
# Your scripts and settings are kept: they live in the app's preferences, not the app.
set -e
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Pulsar needs Apple's developer tools to build. Run:  xcode-select --install"
  echo "then run this script again."
  exit 1
fi

./build.sh

DEST=/Applications
[[ -w $DEST ]] || DEST=$HOME/Applications
mkdir -p "$DEST"

# Quit a running Pulsar first (it saves on quit), and wait for it to close.
if pgrep -x Pulsar >/dev/null; then
  pkill -TERM -x Pulsar
  for _ in {1..50}; do pgrep -x Pulsar >/dev/null || break; sleep 0.1; done
fi

rm -rf "$DEST/Pulsar.app"
mv dist/Pulsar.app "$DEST/Pulsar.app"   # move, not copy: one Pulsar on your Mac
echo "✓ Installed $DEST/Pulsar.app"
open "$DEST/Pulsar.app"

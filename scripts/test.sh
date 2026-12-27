#!/bin/sh
# Runs the tests with only the Command Line Tools installed (no Xcode needed).
set -e
cd "$(dirname "$0")/.."
PLUGINS=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [ -d "$PLUGINS" ] && ! xcodebuild -version >/dev/null 2>&1; then
  exec swift test -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
fi
exec swift test "$@"

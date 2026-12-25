#!/bin/bash
# Compiles each recorded model reply against Experiment/emulator (a stand-in for
# SE-0568, which Xcode 27.3 does not ship) and runs four scenarios.
#
# WARNING: this compiles and runs model-written code on your Mac. Read every
# reply first. Each binary runs under sandbox-exec with network access and
# file writes denied except in your per-user temp directory
# (getconf DARWIN_USER_TEMP_DIR) and /dev/null, and is killed after 30
# seconds. Reads of your home directory and IPC to other processes are NOT
# blocked, so a hostile reply could leak data or get an unsandboxed process
# to write files or use the network: for replies you haven't read, use a
# throwaway VM.
# Usage: Scripts/run-scenarios.sh [replies-dir] > Experiment/scenarios.log
# replies-dir defaults to Tests/SpecPinTests/Fixtures/runs (*.txt replies).
set -euo pipefail
cd "$(dirname "$0")/.."
replies=${1:-Tests/SpecPinTests/Fixtures/runs}
[ -d "$replies" ] || { echo "no such directory: $replies" >&2; exit 2; }
out=$(mktemp -d)
usertmp=$(cd "$(getconf DARWIN_USER_TEMP_DIR)" && pwd -P)
profile="(version 1)(allow default)(deny network*)(deny file-write*)(allow file-write* (subpath \"$usertmp\") (literal \"/dev/null\"))"
echo "commit: $(git rev-parse --short HEAD 2>/dev/null || echo uncommitted)"
echo "toolchain: $(swiftc --version 2>&1 | head -1)"
for reply in "$replies"/*.txt; do
  name=$(basename "$reply" .txt)
  code="$out/$name.swift"
  python3 - "$reply" "$code" <<'EOF'
import re, sys
text = open(sys.argv[1]).read()
match = re.search(r"```swift\n(.*?)```", text, re.S)
open(sys.argv[2], "w").write(match.group(1) if match else "")
EOF
  if [ ! -s "$code" ]; then
    echo "### $name: no code in the reply"
    continue
  fi
  if swiftc -swift-version 6 Experiment/emulator/Emulator.swift Experiment/emulator/main.swift "$code" -o "$out/$name" > "$out/$name.log" 2>&1; then
    echo "### $name"
    set +e
    perl -e 'alarm shift; exec @ARGV' 30 sandbox-exec -p "$profile" "$out/$name"
    status=$?
    set -e
    if [ "$status" -ne 0 ]; then echo "(exit status $status)"; fi
  else
    echo "### $name: BUILD FAILED"
    head -20 "$out/$name.log"
  fi
done

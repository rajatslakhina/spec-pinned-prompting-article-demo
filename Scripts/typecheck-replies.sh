#!/bin/bash
# Typechecks each recorded reply's code against Experiment/stub/Stub.swift,
# which declares withTaskCancellationScope with the accepted proposal's signature.
# Usage: Scripts/typecheck-replies.sh [replies-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
replies=${1:-Tests/SpecPinTests/Fixtures/runs}
[ -d "$replies" ] || { echo "no such directory: $replies" >&2; exit 2; }
out=$(mktemp -d)
echo "commit: $(git rev-parse --short HEAD 2>/dev/null || echo uncommitted)"
echo "toolchain: $(swiftc --version 2>&1 | head -1)"
for reply in "$replies"/*.txt; do
  name=$(basename "$reply" .txt)
  python3 - "$reply" "$out/$name.swift" <<'PY'
import re, sys
m = re.search(r"```swift\n(.*?)```", open(sys.argv[1]).read(), re.S)
open(sys.argv[2], "w").write(m.group(1) if m else "")
PY
  if [ ! -s "$out/$name.swift" ]; then echo "$name: no code"; continue; fi
  if swiftc -typecheck -swift-version 6 Experiment/stub/Stub.swift "$out/$name.swift" > "$out/$name.log" 2>&1; then
    echo "$name: typechecks"
  else
    echo "$name: FAILS"; head -10 "$out/$name.log"
  fi
done

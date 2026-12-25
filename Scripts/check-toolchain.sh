#!/bin/bash
# Shows whether the selected toolchain knows withTaskCancellationScope (SE-0568).
# Usage: Scripts/check-toolchain.sh > Experiment/toolchain.log
set -uo pipefail
cd "$(dirname "$0")/.."
probe=$(mktemp -d)/probe.swift
cat > "$probe" <<'SWIFT'
func probe() async {
    await withTaskCancellationScope { scope in
        scope.cancel()
        print(Task.isCancelled)
    }
}
SWIFT
echo "commit: $(git rev-parse --short HEAD 2>/dev/null || echo uncommitted)"
echo "xcode: $(xcodebuild -version | tr '\n' ' ')"
echo "toolchain: $(swiftc --version 2>&1 | head -1)"
echo "command: swiftc -typecheck probe.swift"
swiftc -typecheck "$probe" 2>&1 | sed "s#$probe#probe.swift#"
echo "exit code: ${PIPESTATUS[0]}"

#!/bin/bash
# Records new replies: N cold and N pinned, from Claude Code in print mode with
# no tools, no MCP servers and no settings files, run from an empty temp dir so
# no project files or git state reach the prompt.
# Usage: Scripts/run-experiment.sh [N] [model]   (defaults: 5, claude-sonnet-5-6; N at most 10)
# Writes to Experiment/new-runs/<timestamp>/ and never touches the recorded
# replies (Experiment/runs, the test fixtures), so `swift test` keeps passing.
# Costs real tokens: the recorded batch of ten cost about $0.25.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$(pwd)
n=${1:-5}; model=${2:-claude-sonnet-5-6}
case "$n" in ''|*[!0-9]*) echo "N must be a number" >&2; exit 2;; esac
if [ "$n" -lt 1 ] || [ "$n" -gt 10 ]; then echo "N must be 1 to 10" >&2; exit 2; fi
dest="$repo/Experiment/new-runs/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$dest"
version=$(claude --version)
echo "claude: $version, model: $model, N: $n" | tee "$dest/run.log"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
for arm in cold pinned; do
  prompt="$repo/Experiment/task.txt"; [ "$arm" = pinned ] && prompt="$repo/Experiment/pinned.txt"
  for i in $(seq 1 "$n"); do
    claude -p --model "$model" --tools "" --strict-mcp-config --setting-sources "" \
      --no-session-persistence --output-format json < "$prompt" > "$dest/$arm-$i.json"
    python3 - "$dest/$arm-$i.json" "$dest/$arm-$i.txt" "$version" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for k in ("session_id", "uuid", "credential_expires_at"):
    d.pop(k, None)
d["claude_code_version"] = sys.argv[3]
open(sys.argv[1], "w").write(json.dumps(d, indent=1) + "\n")
open(sys.argv[2], "w").write(d["result"])
PY
    echo "$arm-$i: \$$(python3 -c "import json;print(json.load(open('$dest/$arm-$i.json'))['total_cost_usd'])")" | tee -a "$dest/run.log"
  done
done
echo "done: $dest  (check with Scripts/typecheck-replies.sh \"$dest\" and Scripts/run-scenarios.sh \"$dest\")"

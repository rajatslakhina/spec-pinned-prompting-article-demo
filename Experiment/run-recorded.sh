#!/bin/bash
# The runner the recorded batch used, kept as it was (it was run.sh in a scratch
# directory holding only task.txt, pinned.txt, card.txt and this file, with a
# runs/ subdirectory). It was started as:
#   for k in cold pinned; do for i in 1 2 3 4 5; do ./run.sh $k $i & done; done; wait
# The trial batch used the same claude flags from an inline loop, three per arm.
# Claude Code was 2.1.351 (`claude --version` at the time; not stored in the
# JSON). Use Scripts/run-experiment.sh for new runs.
# Usage: run.sh <cold|pinned> <n>
k=$1; i=$2; src=task.txt; [ "$k" = pinned ] && src=pinned.txt
claude -p --model claude-sonnet-5-6 --tools "" --strict-mcp-config --setting-sources "" --no-session-persistence --output-format json < "$src" > "runs/$k-$i.json" 2> "runs/$k-$i.err"
echo "exit $?" >> "runs/$k-$i.err"

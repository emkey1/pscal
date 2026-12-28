#!/usr/bin/env bash
# Every shell and Python script of ours that starts with #! can be run as it
# stands. One without the execute bit fails with "Permission denied" for
# whoever starts it by its name, a test runner among them.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# Read by other scripts, or data of a benchmark.
not_run_alone='^(Tests/tools/harness_utils\.sh|tools/shellbench_cacheable/sample/.*)$'

bad="$(comm -12 \
    <(git grep -n -I -e '^#!' -- 'Tests/*.sh' 'Tests/*.py' 'tools/*.sh' 'tools/*.py' 'ios/*.sh' 'ios/*.py' | sed -n 's/:1:#!.*//p' | LC_ALL=C sort) \
    <(git ls-files -s | sed -n 's/^100644 [^	]*	//p' | LC_ALL=C sort) | grep -vE "$not_run_alone" || true)"
if [ -n "$bad" ]; then
    echo "These start with #! and have no execute bit (git update-index --chmod=+x FILE):"
    echo "$bad"
    exit 1
fi
echo "Every script that starts with #! is executable."

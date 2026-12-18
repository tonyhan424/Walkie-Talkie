#!/usr/bin/env bash
# Configures git to use the tracked hooks in scripts/hooks/.

set -euo pipefail

REPO_ROOT=$(git rev-parse --show-toplevel)
cd "$REPO_ROOT"

chmod +x scripts/hooks/pre-push scripts/check-conflicts.sh scripts/install-hooks.sh
git config core.hooksPath scripts/hooks

echo "Installed repo git hooks (core.hooksPath = scripts/hooks)."
echo "Direct pushes to 'main' are now blocked locally."

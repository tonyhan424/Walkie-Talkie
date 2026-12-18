#!/usr/bin/env bash
# Checks active remote feature branches for file overlaps against your current
# branch/working tree and any target paths you plan to edit.
#
# Usage:
#   ./scripts/check-conflicts.sh [--no-fetch] [--strict] [path ...]
#
# Examples:
#   ./scripts/check-conflicts.sh
#   ./scripts/check-conflicts.sh macos/Sources/WalkieKit/UI server/src/relay.js
#   ./scripts/check-conflicts.sh --strict

set -euo pipefail

NO_FETCH=0
STRICT=0
TARGET_PATHS=()

for arg in "$@"; do
  case "$arg" in
    --no-fetch) NO_FETCH=1 ;;
    --strict) STRICT=1 ;;
    -h|--help)
      sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) TARGET_PATHS+=("$arg") ;;
  esac
done

REPO_ROOT=$(git rev-parse --show-toplevel)
cd "$REPO_ROOT"

CURRENT_BRANCH=$(git symbolic-ref --short HEAD 2>/dev/null || echo "DETACHED")
if [ "$CURRENT_BRANCH" = "main" ]; then
  echo "WARNING: You are currently on 'main'. Create a feature branch before editing:"
  echo "  git checkout -b <your-name>/<area>-<slug> origin/main"
  echo ""
fi

if [ "$NO_FETCH" -eq 0 ]; then
  if ! git fetch --prune origin >/dev/null 2>&1; then
    echo "NOTE: Could not reach 'origin' (offline or network restricted); using cached remote refs."
    echo ""
  fi
fi

BASE_REF="origin/main"
if ! git rev-parse --verify "$BASE_REF" >/dev/null 2>&1; then
  BASE_REF="main"
fi

# Collect local files modified in current branch (vs base) + staged + unstaged + untracked
LOCAL_FILES_TMP=$(mktemp)
trap 'rm -f "$LOCAL_FILES_TMP"' EXIT

{
  if [ "$CURRENT_BRANCH" != "main" ]; then
    git diff --name-only "${BASE_REF}...HEAD" 2>/dev/null || true
  fi
  git diff --name-only 2>/dev/null || true
  git diff --name-only --cached 2>/dev/null || true
  git ls-files --others --exclude-standard 2>/dev/null || true
} | awk 'NF' | sort -u > "$LOCAL_FILES_TMP"

REMOTE_BRANCHES=()
while IFS= read -r full_ref; do
  [ -z "$full_ref" ] && continue
  case "$full_ref" in
    refs/remotes/origin/HEAD|refs/remotes/origin/main) continue ;;
    "refs/remotes/origin/${CURRENT_BRANCH}") continue ;;
  esac
  REMOTE_BRANCHES+=("${full_ref#refs/remotes/}")
done < <(git for-each-ref --format='%(refname)' refs/remotes/origin)

if [ "${#REMOTE_BRANCHES[@]}" -eq 0 ]; then
  echo "No other active remote branches found (compared against ${BASE_REF})."
  exit 0
fi

echo "Active remote branches (vs ${BASE_REF}):"
OVERLAP_FOUND=0

for branch in "${REMOTE_BRANCHES[@]}"; do
  meta=$(git log -1 --format='%an, %cr' "$branch" 2>/dev/null || echo "unknown")
  changed_list=$(git diff --name-only "${BASE_REF}...${branch}" 2>/dev/null || true)

  if [ -z "$changed_list" ]; then
    echo "  - ${branch} (${meta}): no file diffs vs ${BASE_REF}"
    continue
  fi

  file_count=$(printf '%s\n' "$changed_list" | awk 'NF' | wc -l | tr -d ' ')
  echo "  - ${branch} (${meta}): ${file_count} file(s) changed"

  # Check overlap against local branch/working-tree edits
  while IFS= read -r remote_file; do
    [ -z "$remote_file" ] && continue
    if grep -Fxq "$remote_file" "$LOCAL_FILES_TMP"; then
      echo "      [OVERLAP with local changes] ${remote_file}"
      OVERLAP_FOUND=1
    fi

    # Check overlap against planned target paths (exact file or directory prefix)
    if [ "${#TARGET_PATHS[@]}" -gt 0 ]; then
      for target in "${TARGET_PATHS[@]}"; do
        clean_target="${target#./}"
        clean_target="${clean_target%/}"
        if [ "$remote_file" = "$clean_target" ] || [[ "$remote_file" == "${clean_target}/"* ]]; then
          echo "      [OVERLAP with planned path '${target}'] ${remote_file}"
          OVERLAP_FOUND=1
        fi
      done
    fi
  done <<< "$changed_list"
done

echo ""
if [ "$OVERLAP_FOUND" -eq 1 ]; then
  echo "WARNING: File overlap detected with another active remote branch."
  echo "Coordinate with your teammate before modifying those files to avoid merge conflicts."
  if [ "$STRICT" -eq 1 ]; then
    exit 1
  fi
else
  echo "OK: No file overlaps detected with other active remote branches."
fi

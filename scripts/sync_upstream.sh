#!/usr/bin/env bash
# Move a pin file (default UPSTREAM) to the newest commit of its tracked branch.
# Prints "changed <old> <new>" or "unchanged <ref>". Needs gh.
set -euo pipefail

FILE="$(cd "$(dirname "$0")/.." && pwd)/${1:-UPSTREAM}"
repo="$(grep -E '^repo=' "$FILE" | cut -d= -f2-)"
branch="$(grep -E '^branch=' "$FILE" | cut -d= -f2-)"
old="$(grep -E '^ref=' "$FILE" | cut -d= -f2-)"
new="$(gh api "repos/${repo}/commits?sha=${branch}&per_page=1" --jq '.[0].sha' | cut -c1-7)"
[ -n "$new" ] || { echo "no commit found for $repo@$branch" >&2; exit 2; }

if [ "$new" = "$old" ]; then
  echo "unchanged $old"
else
  sed -i "s/^ref=.*/ref=${new}/" "$FILE"
  echo "changed $old $new"
fi

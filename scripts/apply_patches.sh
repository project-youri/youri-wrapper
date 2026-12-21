#!/usr/bin/env bash
# Apply a driver's patch series to a source tree.
# Usage: bash apply_patches.sh <src_dir> <patch_dir> [variant]
# Order: <patch_dir>/series, then <patch_dir>/variants/<variant>.series when a variant is given.
# A series line is a path under <patch_dir>: a .patch (git apply) or a .py script (run in <src_dir>).
# Blank lines and # comments are ignored. Any failure stops the build.
set -euo pipefail

SRC="$(cd "${1:?src dir}" && pwd)"
PD="$(cd "${2:?patch dir}" && pwd)"
VARIANT="${3:-}"

apply_series() {
  local f="$1" line p
  [ -f "$f" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    [ -z "$line" ] && continue
    p="$PD/$line"
    [ -f "$p" ] || { echo "missing patch: $line" >&2; exit 1; }
    case "$p" in
      *.patch) git -C "$SRC" apply --check "$p"; git -C "$SRC" apply "$p" ;;
      *.py) ( cd "$SRC" && python3 -B "$p" ) ;;
      *) echo "unknown patch type: $line" >&2; exit 1 ;;
    esac
    echo "applied $line"
  done < "$f"
}

apply_series "$PD/series"
if [ -n "$VARIANT" ]; then apply_series "$PD/variants/$VARIANT.series"; fi

#!/bin/bash
# Check that every program in a folder is made for one processor only.
# Usage: scripts/check-arch.sh <x86_64|arm64> <file or folder>
set -euo pipefail
ARCH=$1; found=0 wrong=0
while IFS= read -r -d '' file; do
  kind=$(file -b "$file")
  case "$kind" in
    *Mach-O*universal*) echo "Not only for $ARCH: $file" >&2; wrong=1 ;;
    *Mach-O*"$ARCH"*) found=1 ;;
    *Mach-O*) echo "Not for $ARCH: $file" >&2; wrong=1 ;;
  esac
done < <(find "$2" -type f -print0)
[ "$wrong" = 0 ] || exit 1
[ "$found" = 1 ] || { echo "No program in $2" >&2; exit 1; }

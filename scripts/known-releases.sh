#!/bin/bash
# Print the SHA-256 tables of official OpenCore releases, for KnownReleases.swift and KnownDrivers.swift
# in App/Sources/BaoEFIInfrastructure. Never copy a digest by hand: run this and paste what it prints.
# Needs curl, unzip and shasum, on a Mac or on Linux. Nothing but the two tables goes to the output.
# Usage: scripts/known-releases.sh <version>...   for example: scripts/known-releases.sh 1.0.9
set -euo pipefail
[ $# -gt 0 ] || { echo "Usage: $0 <version>..." >&2; exit 2; }
for version; do [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Not a version: $version" >&2; exit 2; }; done

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export LC_ALL=C

release() { # release <version> <type>: writes the lines of one download to two files
  local name=$1-$2 files
  local folder=$WORK/$name; mkdir "$folder"
  curl -sSfL --retry 3 --connect-timeout 20 --max-time 300 -o "$folder.zip" \
    "https://github.com/acidanthera/OpenCorePkg/releases/download/$1/OpenCore-$name.zip"
  # unzip compares each file with its checksum.
  unzip -qj "$folder.zip" 'X64/EFI/OC/OpenCore.efi' 'X64/EFI/OC/Drivers/*.efi' -d "$folder"
  rm "$folder.zip"
  cd "$folder"
  for files in OpenCore.efi OpenRuntime.efi; do [ -s "$files" ] || { echo "$name has no $files" >&2; return 1; }; done
  echo "$1 $2 $(digest OpenCore.efi) $(digest OpenRuntime.efi)" > "$WORK/$name.release"
  rm OpenCore.efi
  for files in *; do
    [[ $files != *[[:space:]]* ]] || { echo "$name has a driver with a space in its name: $files" >&2; return 1; }
    echo "$1 $2 $files $(digest "$files")"
  done > "$WORK/$name.drivers"
}
digest() { shasum -a 256 "$1" | cut -c 1-64; }

PIDS=()
for version; do
  for type in DEBUG RELEASE; do
    # At most 4 downloads at the same time.
    [ "${#PIDS[@]}" -lt 4 ] || { wait "${PIDS[0]}"; PIDS=("${PIDS[@]:1}"); }
    (set -e; release "$version" "$type") & PIDS+=($!)
  done
done
for pid in "${PIDS[@]}"; do wait "$pid"; done

for table in release drivers; do
  case $table in release) echo "KnownReleases.swift" ;; *) echo; echo "KnownDrivers.swift" ;; esac
  for version; do for type in DEBUG RELEASE; do sed 's/^/        /' "$WORK/$version-$type.$table"; done; done
done

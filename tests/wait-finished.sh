# shellcheck shell=bash
# wait_finished <dir> [<seconds>]: wait until the writer that logs to <dir> is done.
# Fails at once if the writer died, and says so; a slow writer is something else.
wait_finished() {
  local log="$1/efi-safe.log" limit=${2:-600} uuid pid waited=0
  read -r uuid _ < "$1/partition.txt"
  while ! grep -q '^finished$' "$log"; do
    pid=$(cat "${LOCKS:-/var/run}/efi-safe-$uuid.lock/pid" 2>/dev/null || true)
    if [ -z "$pid" ] || ! ps -p "$pid" >/dev/null; then
      sleep 2   # it may have started or ended just now
      grep -q '^finished$' "$log" && return 0
      pid=$(cat "${LOCKS:-/var/run}/efi-safe-$uuid.lock/pid" 2>/dev/null || true)
      if [ -z "$pid" ] || ! ps -p "$pid" >/dev/null; then
        cat "$log"; echo "The writer is gone without finishing (pid ${pid:-unknown})"; return 1
      fi
    fi
    if [ "$waited" -ge "$limit" ]; then
      cat "$log"; echo "The writer is still running after $waited s:"
      # shellcheck disable=SC2009
      ps -axo pid,ppid,stat,etime,command | grep -E 'efi-safe|[ /]dd |shasum|sync' | grep -v grep
      return 1
    fi
    sleep 1; waited=$((waited + 1))
  done
}

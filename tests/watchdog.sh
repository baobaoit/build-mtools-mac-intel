# shellcheck shell=bash
# watchdog <seconds>: if the calling script is still running after that time,
# print what it is doing and stop it. Source this file, then call it once.
watchdog() {
  local limit=$1 script=$$
  (
    trap - EXIT
    me=$(sh -c 'echo $PPID'); waited=0
    while [ "$waited" -lt "$limit" ]; do
      sleep 1; waited=$((waited + 1))
      kill -0 "$script" 2>/dev/null || exit 0
    done
    # Everything below the script except this watchdog, parents first.
    list=$(ps -axo pid=,ppid=,stat=,etime=,command= | awk -v root="$script" -v me="$me" '
      { parent[$1] = $2; line[$1] = $0; order[++n] = $1 }
      function below(p,  i) { for (i = 0; i < 50 && p in parent; i++) { if (p == me) return 0; if (p == root) return 1; p = parent[p] } return 0 }
      END { for (i = 1; i <= n; i++) if (below(order[i])) print line[order[i]] }')
    echo "WATCHDOG: still running after $limit s. PID, PPID, state, elapsed, command:"
    echo "$list"
    # The script first, so that it cannot start its next command.
    kill -KILL "$script"
    # shellcheck disable=SC2046
    kill -KILL $(echo "$list" | awk '{print $1}') 2>/dev/null ||
      sudo -n kill -KILL $(echo "$list" | awk '{print $1}') 2>/dev/null || true
  ) >&2 </dev/null &
}

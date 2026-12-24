# The app tells "still writing" from "cut off" by the lock and the log.
fake rm "case \"\$*\" in *efi-safe-U-1.lock*)
  grep -q '^finished\$' '$W/w/efi-safe.log' || touch '$W/too-early'
  /usr/bin/stat -c %a '$W/run/efi-safe-U-1.lock' '$W/run/efi-safe-U-1.lock/pid' > '$W/modes' ;;
esac; exec /bin/rm \"\$@\""
setup; run push w >/dev/null
ok "$([ -e "$W/too-early" ] && echo early)" "" "the log says finished before the lock goes"
ok "$(paste -sd, "$W/modes")" "755,644" "everyone can see which process is writing"
/bin/rm "$W/bin/rm"; hash -r

# shellcheck source=tests/wait-finished.sh
. "$ROOT/tests/wait-finished.sh"
LOCKS="$W/run"; lock="$LOCKS/efi-safe-U-1.lock"
echo "@ verifying" > "$W/w/efi-safe.log"
mkdir "$lock"; (sleep 3; echo finished >> "$W/w/efi-safe.log") & echo $! > "$lock/pid"
ok "$(wait_finished "$W/w" 20; echo $?)" 0 "waits while the writer is alive"

echo "@ verifying" > "$W/w/efi-safe.log"; true & wait $!; echo $! > "$lock/pid"
start=$(date +%s); wait_finished "$W/w" 20 > "$W/out"
ok "$?" 1 "a dead writer is a failure"
ok "$([ $(($(date +%s) - start)) -lt 10 ] && echo quick)" quick "and is noticed at once"
ok "$(grep -c 'is gone' "$W/out")" 1 "and is called dead"

sleep 30 & echo $! > "$lock/pid"
wait_finished "$W/w" 2 > "$W/out"
ok "$?" 1 "a writer that takes too long is a failure"
ok "$(grep -c 'still running' "$W/out")" 1 "and is called slow, not dead"
kill $! 2>/dev/null; rm -r "$lock"

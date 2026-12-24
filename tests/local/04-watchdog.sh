# T0.7: a test that hangs must name the command it hangs on and then stop.
cat > "$W/hang.sh" <<F
. "$ROOT/tests/watchdog.sh"
watchdog 1
sleep 54321
echo "not reached"
F
start=$(date +%s)
timeout 15 bash "$W/hang.sh" > "$W/out" 2>&1; code=$?
ok "$([ $(($(date +%s) - start)) -lt 10 ] && echo quick)" quick "the hanging test is stopped"
ok "$([ "$code" != 0 ] && echo fails)" fails "it counts as a failure"
ok "$(grep -c 'sleep 54321' "$W/out")" 1 "the hanging command is named"
ok "$(grep -c 'not reached' "$W/out")" 0 "nothing runs after it"

printf '. "%s/tests/watchdog.sh"\nwatchdog 60\necho fine\n' "$ROOT" > "$W/quick.sh"
start=$(date +%s)
ok "$(bash "$W/quick.sh")" fine "a normal test is not disturbed"
ok "$([ $(($(date +%s) - start)) -lt 5 ] && echo quick)" quick "and does not wait for the watchdog"

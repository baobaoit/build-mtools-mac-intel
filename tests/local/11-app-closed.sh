# Someone may type the password after the app was forced to quit. Then nothing may be written,
# because nobody would see how it ends. A write that has begun goes on.
sleep 60 & app=$!
setup
ok "$(EFI_SAFE_APP=$app run push w)" 0 "writes while the app is open"
ok "$(stages)" "checking,writing,verifying,result written" "as usual"

quit_when() { # quit_when <command>: the app ends when efi-safe runs this command as root
  fake "$1" "kill $app 2>/dev/null; while kill -0 $app 2>/dev/null; do sleep 0.1; done; ${2:-exec /usr/bin/$1 \"\$@\"}"
}
setup; fake sudo "kill $app; while kill -0 $app 2>/dev/null; do sleep 0.1; done; \"\$@\""
ok "$(EFI_SAFE_APP=$app run push w)" 1 "the app was closed while the password dialog was open"
ok "$(same "$DEVICE" "$W/before")" same "nothing is written"
ok "$(stages)" "checking,result not-written stopped" "and the log says why"
fake sudo '"$@"'
wait "$app" 2>/dev/null

sleep 60 & app=$!
setup; EFI_SAFE_APP=$app run push w >/dev/null; cp "$DEVICE" "$W/after"
quit_when caffeinate 'shift; exec "$@"'
ok "$(EFI_SAFE_APP=$app run restore w)" 0 "the app is closed after the write began: it goes on"
ok "$(same "$DEVICE" "$W/before")" same "to its end"
fake caffeinate 'shift; exec "$@"'
wait "$app" 2>/dev/null

# The number of a closed app can be given to another program.
sleep 60 & app=$!
setup; fake ps "echo x >> $W/ps-calls; [ \$(wc -l < $W/ps-calls) = 1 ] && echo 'Thu Dec 24 10:00:00 2026' || echo 'Thu Dec 24 11:00:00 2026'"
ok "$(EFI_SAFE_APP=$app run push w)" 1 "another program with the same number does not count"
ok "$(same "$DEVICE" "$W/before")" same "and nothing is written"
rm "$W/bin/ps"; kill "$app"; hash -r

true & app=$!; wait "$app"
setup
ok "$(EFI_SAFE_APP=$app run push w)$(stages)" "1checking,result not-written stopped" "an app that is gone from the start does not count either"

# T0.4: the log tells the app what is happening and how it ended.
setup
ok "$(run push w)" 0 "push succeeds"
ok "$(stages)" "checking,writing,verifying,result written" "stages of a normal push"
ok "$(grep -c '^@' "$W/out")" 0 "stages are not shown in the terminal"

setup; echo 1 > "$W/faults"
ok "$(run push w)" 1 "a failed write is an error"
ok "$(stages)" "checking,writing,verifying,restoring,result rolled-back" "stages of a rollback"

setup; echo 2 > "$W/faults"
ok "$(run push w)" 1 "a failed rollback is an error"
ok "$(stages)" "checking,writing,verifying,restoring,result damaged" "stages of a failed rollback"

setup; echo blocked > "$W/faults"; run push w >/dev/null
ok "$(stages)" "checking,writing,verifying,result not-written blocked" "macOS refuses the write"

setup; mcopy -i "$DEVICE" "$W/file" ::/other; run push w >/dev/null
ok "$(stages)" "checking,result not-written changed" "the partition changed since pull"

setup; mkdir "$W/run/efi-safe-U-1.lock"; echo $$ > "$W/run/efi-safe-U-1.lock/pid"; run push w >/dev/null
ok "$(stages)" "checking,result not-written busy" "another write is running"
rm -r "$W/run/efi-safe-U-1.lock"

setup; run push w >/dev/null; rm "$W/w/efi-safe.log"
ok "$(run restore w)" 0 "restore succeeds"
ok "$(stages)" "checking,writing,verifying,result restored" "stages of a restore"
ok "$(same "$DEVICE" "$W/before")" same "restore brings the original back"
ok "$(ls "$W/run")" "" "no lock is left behind"

setup; touch "$W/unreadable"; run push w >/dev/null
ok "$(stages)" "checking,result not-written other" "the partition cannot be read"
ok "$(grep -c 'cannot read' "$W/out")" 1 "the message says it cannot be read"

# After a power failure the backup must be on the disk, and a log without "@ writing" must
# prove that nothing was written. So both have to reach the disk before the first write.
flushed() { # what perl was asked to flush, the last stage and the state of the device at that moment
  fake perl "echo \"\$*\" > $W/flushed; tail -n 1 $W/w/efi-safe.log > $W/stage
    cmp -s $DEVICE $W/before && echo same > $W/device || echo different > $W/device; ${1:-exec /usr/bin/perl \"\$@\"}"
}
setup; flushed
ok "$(run push w)" 0 "push succeeds"
ok "$(grep -c "w/original.img .*w/efi-safe.log" "$W/flushed")" 1 "the backup and the log are flushed"
ok "$(cat "$W/stage")" "@ writing" "after the log says that writing begins"
ok "$(cat "$W/device")" same "and before the first write"

setup; flushed 'exit 1'
ok "$(run push w)" 1 "when they cannot be flushed, the push fails"
ok "$(same "$DEVICE" "$W/before")" same "and nothing is written"
ok "$(stages)" "checking,writing,result not-written other" "which the log says too"
rm "$W/bin/perl"; hash -r

setup; run push w >/dev/null; flushed
ok "$(run restore w)$(grep -c 'w/original.img' "$W/flushed")" 01 "a restore flushes them as well"
rm "$W/bin/perl"; hash -r
ok "$(perl -e 'exit 0'; echo $?)" 0 "perl is there, like on every Mac"

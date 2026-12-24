# The app must know why something failed without reading messages.
fake osascript "[ ! -e $W/cancel ] || { echo 'execution error: User canceled. (-128)' >&2; exit 1; }
while [ \"\$1\" = -e ]; do shift 2; done; \"\$@\""
export EFI_SAFE_DIALOG=1
setup; touch "$W/cancel"
ok "$(run pull disk9s1 w2)" 3 "pull: the password dialog was closed"
ok "$(run push w)" 3 "push: the password dialog was closed"
ok "$(run restore w)" 3 "restore: the password dialog was closed"
rm "$W/cancel"

fake df 'printf "header\ndisk 1000 900 100 90%% /\n"'
ok "$(run pull disk9s1 w2)" 4 "pull: not enough space on this Mac"
rm "$W/bin/df"; hash -r

fake shasum "echo x >> $W/hashes; [ \$# = 2 ] && { echo \"\$RANDOM\$RANDOM  -\"; exit; }; exec /usr/bin/shasum \"\$@\""
ok "$(run pull disk9s1 w2)" 5 "pull: two reads differ"
ok "$([ -e "$W/w2" ] && echo exists)" "" "and nothing is left behind"
rm -r "$W/bin/shasum" "$W/w2" 2>/dev/null; hash -r

setup; sha=$(sha256sum < "$W/w/work.img" | cut -d' ' -f1)
ok "$(EFI_SAFE_EXPECT=0000 run push w)" 1 "push: the image is not the one that was checked"
ok "$(same "$DEVICE" "$W/before")" same "and nothing is written"
ok "$(EFI_SAFE_EXPECT=$sha run push w)" 0 "push: the image is the one that was checked"
unset EFI_SAFE_DIALOG

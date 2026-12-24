# T0.5: when the app calls efi-safe, macOS asks for the password in a dialog.
# The stand-in behaves like osascript: arguments after the script are the command.
fake osascript "echo x >> $W/osa-calls; echo \"\$*\" > $W/osa-text
[ ! -e $W/cancel ] || { echo 'execution error: User canceled. (-128)' >&2; exit 1; }
while [ \"\$1\" = -e ]; do shift 2; done; \"\$@\""
export EFI_SAFE_DIALOG=1
setup
ok "$(same "$W/w/original.img" "$W/before")" same "pull works through the dialog"
ok "$(run push w)" 0 "push works through the dialog"
ok "$(ls "$W/sudo-calls" 2>/dev/null)" "" "sudo is not used"
ok "$(wc -l < "$W/osa-calls" | tr -d ' ')" 2 "one dialog for pull, one for push"

ok "$(grep -c 'with prompt "BaoEFI needs' "$W/osa-text")" 1 "the dialog names the app that asks"

setup; touch "$W/cancel"
ok "$(run push w)" 1 "Cancel stops the push"
ok "$(same "$DEVICE" "$W/before")" same "Cancel writes nothing"
ok "$(grep -c 'nothing was written' "$W/out")" 1 "Cancel says so"
ok "$(run pull disk9s1 w2)" 1 "Cancel stops the pull"
ok "$([ -e "$W/w2" ] && echo exists)" "" "a cancelled pull leaves nothing behind"
rm "$W/cancel"; unset EFI_SAFE_DIALOG

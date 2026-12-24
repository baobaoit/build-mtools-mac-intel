# T0.3: the partition must not travel through the output of the administrator
# process, because the macOS password dialog cannot carry it.
setup
ok "$(same "$W/w/original.img" "$W/before")" same "pull copies the partition"
ok "$(wc -l < "$W/sudo-calls" | tr -d ' ')" 1 "pull asks for the password once"
ok "$([ "$(wc -c < "$W/sudo-output")" -lt 1000 ] && echo small)" small "no image data in the output"

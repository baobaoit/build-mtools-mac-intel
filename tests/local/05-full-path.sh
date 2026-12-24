# docs/THU_USB.md tells people to run efi-safe by its full path, from any folder,
# on a copy in a folder with spaces, and to type the device name to confirm.
setup; run push w >/dev/null
mkdir -p "$W/App Support"; mv "$W/w" "$W/App Support/disk9s1 2026-12-24T06-10-02"
out=$(cd / && echo disk9s1 | env -u EFI_SAFE_YES "$W/efi-safe" restore "$W/App Support/disk9s1 2026-12-24T06-10-02" 2>&1); code=$?
ok "$code" 0 "restore works by full path"
ok "$(same "$DEVICE" "$W/before")" same "the original is back"
ok "$(echo "$out" | grep -c 'restored and verified')" 1 "it says so"

setup; run push w >/dev/null; cp "$DEVICE" "$W/after"
(cd / && echo yes | env -u EFI_SAFE_YES "$W/efi-safe" restore "$W/w") >/dev/null 2>&1; code=$?
ok "$code" 1 "anything but the device name stops it"
ok "$(same "$DEVICE" "$W/after")" same "and nothing is written"

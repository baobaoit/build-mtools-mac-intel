# Only EFI/OC is looked at. What other systems keep on the EFI, such as Windows, is their business.
: > "$W/empty"
start() { setup; mmd -i "$W/w/work.img" ::/EFI/OC ::/EFI/BOOT ::/EFI/OC-old ::/EFI/OC-old/A.kext ::/EFI/OC-old/A.kext/Contents; }
start
mcopy -i "$W/w/work.img" "$W/empty" ::/EFI/BOOT/BOOTx64.efi
mcopy -i "$W/w/work.img" "$W/empty" ::/EFI/OC-old/config.plist
ok "$(run push w)" 0 "empty files and kexts outside EFI/OC do not stop the push"
ok "$(grep -ciE 'BOOTx64|OC-old|empty' "$W/out")" 0 "and are not mentioned"

start; mmd -i "$W/w/work.img" ::/EFI/OC/Kexts ::/EFI/OC/Kexts/A.kext
ok "$(run push w)" 1 "an empty kext inside EFI/OC still stops it"
ok "$(grep -c '^Empty kext: /EFI/OC/Kexts/A.kext$' "$W/out")" 1 "with its full path"
ok "$(same "$DEVICE" "$W/before")" same "and nothing is written"

# The app puts EFI/OC of a backup back exactly as it was, whatever its files look like.
ok "$(EFI_SAFE_FROM_BACKUP=1 run push w)" 0 "files of a backup are written as they are"
ok "$(grep -c '^Empty kext: ' "$W/out")" 1 "but are still mentioned"
start; dd if=/dev/zero of="$W/w/work.img" bs=1M count=8 conv=notrunc 2>/dev/null
ok "$(EFI_SAFE_FROM_BACKUP=1 run push w)" 1 "an unreadable image is never written"

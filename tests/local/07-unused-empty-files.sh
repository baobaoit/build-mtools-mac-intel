# An empty file that config.plist mentions stops the push. One that it does not
# mention is never loaded by OpenCore, so it is only worth a warning.
config() { # config <path>...: a config.plist on the image that declares these files
  { echo '<plist><dict><key>ACPI</key><dict><key>Add</key><array>'
    for p in "$@"; do printf '<dict>\n<key>Path</key>\n\t<string>%s</string>\n</dict>\n' "$p"; done
    echo '</array></dict></dict></plist>'; } > "$W/config.plist"
  mcopy -o -i "$W/w/work.img" "$W/config.plist" ::/EFI/OC/config.plist
}
: > "$W/empty"
start() { setup; mmd -i "$W/w/work.img" ::/EFI/OC ::/EFI/OC/ACPI ::/EFI/OC/ACPI/Sub ::/EFI/OC/Drivers; }

start; config SSDT-EC.aml; mcopy -i "$W/w/work.img" "$W/empty" ::/EFI/OC/ACPI/SSDT-OLD.aml
ok "$(run push w)" 0 "an unused empty file does not stop the push"
ok "$(grep -c 'Warning: empty, but not used by config.plist: /EFI/OC/ACPI/SSDT-OLD.aml' "$W/out")" 1 "but is mentioned"

refused() { # refused <declared path> <file> <what>
  start; config "$1"; mcopy -i "$W/w/work.img" "$W/empty" "::/EFI/OC/$2"
  ok "$(run push w)$(grep -c "Empty file: /EFI/OC/" "$W/out")" 11 "$3"
  ok "$(same "$DEVICE" "$W/before")" same "  and nothing is written"
}
refused SSDT-EC.aml ACPI/SSDT-EC.aml "a declared empty file stops the push"
refused ssdt-ec.AML ACPI/SSDT-EC.aml "also in other letter case"
refused 'Sub\A.aml' ACPI/Sub/A.aml "also in a subfolder"
refused 'A &amp; B.aml' 'ACPI/A & B.aml' "also with special characters"
refused x OpenCore.efi "an empty OpenCore.efi always stops the push"

start; config 'Sub/A.aml' ; mcopy -i "$W/w/work.img" "$W/empty" ::/EFI/OC/ACPI/A.aml
ok "$(run push w)" 0 "a file of the same name in another folder does not count"

start; mcopy -i "$W/w/work.img" "$W/empty" ::/EFI/OC/ACPI/SSDT-OLD.aml
ok "$(run push w)" 1 "without a readable config.plist every empty file stops the push"

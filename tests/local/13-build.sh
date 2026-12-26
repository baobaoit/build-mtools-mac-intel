# The app and mtools are for Intel Macs, also when they are built on a Mac with Apple silicon.
# The scripts run in a copy of the repository, with stand-ins for the compiler and the commands of macOS.
R="$W/repo"; mkdir -p "$R"; cp -R "$ROOT/scripts" "$ROOT/tests" "$R/"; cp "$ROOT/README.md" "$R/"
# Only the first bytes of a program: enough for "file" to know what it is made for.
intel='\xcf\xfa\xed\xfe\x07\x00\x00\x01\x03\x00\x00\x00\x02\x00\x00\x00'
apple='\xcf\xfa\xed\xfe\x0c\x00\x00\x01\x00\x00\x00\x00\x02\x00\x00\x00'
empty='\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00'
list='\xca\xfe\xba\xbe\x00\x00\x00\x02\x01\x00\x00\x07\x00\x00\x00\x03\x00\x00\x00\x40\x00\x00\x00\x20\x00\x00\x00\x0c\x01\x00\x00\x0c\x00\x00\x00\x00\x00\x00\x00\x60\x00\x00\x00\x20\x00\x00\x00\x0c'
program() { # program <x86_64|arm64|both> <file>
  case "$1" in
    x86_64) printf "$intel$empty$empty" ;;
    arm64) printf "$apple$empty$empty" ;;
    both) printf "$list$empty$intel$empty$apple$empty" ;;
  esac > "$2"
  chmod +x "$2"
}
for a in x86_64 arm64 both; do program $a "$W/program-$a"; done
ok "$(file -b "$W/program-both" | grep -c 'universal binary with 2 architectures')" 1 "the made-up program for both is one"

echo "  -- check-arch.sh"
mkdir "$W/tools"; program x86_64 "$W/tools/a tool"; echo text > "$W/tools/readme"
check() { "$R/scripts/check-arch.sh" "$@" > "$W/out" 2>&1; echo $?; }
ok "$(check x86_64 "$W/tools")" 0 "programs for Intel are accepted, other files do not matter"
ok "$(check arm64 "$W/tools")" 1 "but not if they should be for Apple silicon"
ok "$(grep -c 'a tool' "$W/out")" 1 "and the file is named"
program arm64 "$W/tools/other"
ok "$(check x86_64 "$W/tools")" 1 "one program for Apple silicon among them is refused"
program both "$W/tools/other"
ok "$(check x86_64 "$W/tools")" 1 "one program for both is refused"
rm "$W/tools/other" "$W/tools/a tool"
ok "$(check x86_64 "$W/tools")" 1 "a folder without programs is refused, because nothing was checked"

echo "  -- build.sh"
# The source of mtools: "make" gives a program for the processor that configure was told.
mkdir -p "$W/source/mtools-4.0.50"
cat > "$W/source/mtools-4.0.50/configure" <<F
#!/bin/bash
echo "\$*" > "$W/configured"
case "\$*" in *"CC=clang -arch x86_64"*) cp "$W/program-x86_64" made ;; *"CC=clang -arch arm64"*) cp "$W/program-arm64" made ;; esac
F
chmod +x "$W/source/mtools-4.0.50/configure"; echo license > "$W/source/mtools-4.0.50/COPYING"
tar -czf "$W/source.tar.gz" -C "$W/source" mtools-4.0.50
fake make 'mv made mtools'
fake otool 'echo "$2:"; echo "	/usr/lib/libSystem.B.dylib (compatibility version 1.0.0)"'
# The checksum is that of the real source, so only this stand-in can accept the made-up one.
# It reads its input like the real one: otherwise the command before it sometimes fails.
fake shasum "case \"\$*\" in *-c*) cat > /dev/null; [ -e $R/build/mtools-4.0.50.tar.gz ] ;; *) echo \"0  \${!#}\" ;; esac"
fake curl "echo \"\$*\" >> $W/curl-calls; while [ \"\$1\" != -o ]; do shift; done; cp $W/source.tar.gz \"\$2\""
build() { rm -rf "$R/dist" "$R/build" "$W/configured"; (cd "$R" && scripts/build.sh "$@") > "$W/out" 2>&1; echo $?; }
D="$R/dist/mtools-4.0.50-macos"
ok "$(build)" 0 "mtools is built"
ok "$(check x86_64 "$D-x86_64/bin")" 0 "for Intel, if nothing else is asked for"
ok "$([ -s "$D-x86_64.tar.gz" ] && echo made)" made "with its package"
ok "$(grep -c -- '--host=x86_64-apple-darwin ' "$W/configured")" 1 "and configure knows it"
ok "$(grep -c -- '--max-time ' "$W/curl-calls")" 1 "the download cannot wait for ever"
ok "$(build arm64)$(check arm64 "$D-arm64/bin")" 00 "for Apple silicon, if asked for"
ok "$(grep -c -- '--host=arm64-apple-darwin ' "$W/configured")" 1 "and configure knows it"
ok "$([ -e "$D-x86_64" ] && echo mixed)" "" "it is not called a package for Intel"
ok "$(build ppc)$([ -e "$R/dist" ] && echo made)" 1 "any other processor is refused before anything is made"

echo "  -- build-app.sh"
build x86_64 > /dev/null; build_app() { rm -rf "$R/dist/BaoEFI"* "$W/built-"*; (cd "$R" && env -u GITHUB_ACTIONS scripts/build-app.sh "$1") > "$W/out" 2>&1; echo $?; }
# A Mac with Apple silicon: swift builds for arm64 unless it is told something else.
fake swift "arch=arm64; a=(\"\$@\"); for i in \"\${!a[@]}\"; do [ \"\${a[\$i]}\" != --arch ] || arch=\${a[\$((i + 1))]}; done
arch=\$(cat $W/ignores-arch 2>/dev/null || echo \$arch)
mkdir -p $W/built-\$arch
case \"\$*\" in *--show-bin-path*) echo $W/built-\$arch ;; *) cp $W/program-\$arch $W/built-\$arch/BaoEFI ;; esac"
fake codesign true
fake ditto 'cd "$(dirname "$4")" && tar -cf "$OLDPWD/$5" "$(basename "$4")"'
ok "$(build_app "$D-x86_64")" 0 "the app is built on a Mac with Apple silicon"
ok "$(check x86_64 "$R/dist/BaoEFI.app")" 0 "and everything in it is for Intel"
ok "$([ -s "$R/dist/BaoEFI.zip" ] && echo made)" made "ready to download"
echo arm64 > "$W/ignores-arch"
ok "$(build_app "$D-x86_64")$([ -e "$R/dist/BaoEFI.zip" ] && echo made)" 1 "an app for Apple silicon is never packed"
ok "$(grep -c 'MacOS/BaoEFI' "$W/out")" 1 "and the message names it"
rm "$W/ignores-arch"; cp "$W/program-arm64" "$D-x86_64/bin/mtools"
ok "$(build_app "$D-x86_64")$([ -e "$R/dist/BaoEFI.zip" ] && echo made)" 1 "nor one with mtools for Apple silicon"

echo "  -- open-app.sh"
mkdir -p "$W/app/BaoEFI.app/Contents/"{MacOS,Resources/bin}; A="$W/app/BaoEFI.app/Contents"
echo license > "$A/Resources/mtools-license.txt"; printf '#!/bin/bash\necho "mtools 4"\n' > "$A/Resources/bin/mtools"
printf '#!/bin/bash\necho "$*" >> %s\n' "$W/efi-safe-calls" > "$A/Resources/bin/efi-safe"
touch "$A/MacOS/BaoEFI"; chmod +x "$A/Resources/bin/"* "$A/MacOS/BaoEFI"
touch "$W/BaoEFI.zip"
fake ditto "cp -R $W/app/BaoEFI.app \"\$4/\""
fake open "echo x >> $W/opened; /usr/bin/sleep 30 >/dev/null 2>&1 & echo \$! > $W/app-pid"
fake sleep 'exec /usr/bin/sleep 0.1'
fake pgrep "cat $W/app-pid 2>/dev/null"
fake screencapture "echo x >> $W/screen-calls; echo picture > \"\${!#}\""
fake osascript "case \"\$*\" in *quit*) kill \$(cat $W/app-pid) ;; *) cat > /dev/null; echo x >> $W/names-calls ;; esac"
fake sips 'echo small > "${!#}"'
fake base64 'echo encoded'
open_app() { rm -f "$W/app-pid" "$W/opened" "$W/screen-calls" "$W/names-calls"; timeout 20 "$R/tests/open-app.sh" "$@" > "$W/out" 2>&1; echo $?; }
ok "$(open_app "$W/BaoEFI.zip")" 0 "the app opens and quits without a picture"
ok "$(grep -c x "$W/opened")$(cat "$W/screen-calls" "$W/names-calls" 2>/dev/null)" 1 "nothing looks at the screen then"
ok "$(grep -c 'still open' "$W/out")" 0 "and it is closed"
ok "$(open_app "$W/BaoEFI.zip" "$W/screen.png")$(cat "$W/screen-calls" "$W/names-calls" 2>/dev/null | tr -d '\n')" 0xx "with a picture, everything is done as before"
ok "$(grep -c '^PICTURE app' "$W/out")" 1 "and the picture is in the log"
fake open true
ok "$(open_app "$W/BaoEFI.zip")" 1 "an app that does not start is an error"

# The script that draws the pictures, in a copy of the repository, with stand-ins for macOS.
# Whether a picture has the right size is checked by the program that draws it, which needs a Mac.
R="$W/repo"; mkdir -p "$R/App/Sources/BaoEFIScreens"; cp -R "$ROOT/tests" "$R/"
printf 'Screen(name: "one")\nScreen(name: "two")\n' > "$R/App/Sources/BaoEFIScreens/Screens.swift"
fake swift "case \"\$*\" in *--show-bin-path*) echo $W/built ;; esac"
fake sips 'while [ "$2" != --out ]; do shift; done; cp "$1" "$3"'
fake base64 'echo "content of $(basename "$4")"'
mkdir "$W/built"
draw() { # draw <exit status of the program> <pictures it makes...>
  local status=$1; shift
  printf '#!/bin/bash\nfor p in %s; do head -c 30000 /dev/zero > "$1/$p.png"; done\nexit %s\n' "$*" "$status" > "$W/built/BaoEFIScreens"
  chmod +x "$W/built/BaoEFIScreens"; rm -rf "$W/pictures"
  "$R/tests/screens.sh" "$W/pictures" > "$W/out" 2>&1; echo $?
}
printed() { grep -c '^content of ' "$W/out"; }
ok "$(draw 0 one-light one-dark two-light two-dark)" 0 "all pictures are drawn"
ok "$(printed)" 4 "and printed in the log"
ok "$(draw 1 one-light one-dark two-light two-dark)" 1 "a picture with the wrong size is an error"
ok "$(printed)" 4 "but all pictures are in the log, to see what is wrong"
ok "$(draw 0 one-light one-dark two-light)" 1 "a missing picture is an error"
ok "$(printed)" 3 "and the others are in the log"
ok "$([ "$(draw 1)" = 0 ] && echo accepted)" "" "no picture at all is an error"

# GNU tools from Homebrew can come first in PATH and work differently. The ones of macOS are used.
mkdir "$W/gnubin"
for c in stat dd date df find sed grep; do printf '#!/bin/bash\necho %s >> %s\nexit 1\n' "$c" "$W/used" > "$W/gnubin/$c"; done
chmod +x "$W/gnubin"/*
setup
ok "$(PATH="$W/gnubin:$PATH" run push w)" 0 "push works with other tools first in PATH"
ok "$(cat "$W/used" 2>/dev/null)" "" "and uses none of them"

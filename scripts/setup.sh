#!/bin/sh
# duck-statusline setup: copy statusline.sh to a stable path and point settings.json at it.
# Usage: sh setup.sh [--replace]
# Exit 3: a different statusLine is configured and --replace was not given; nothing changed.
. "$(dirname "$0")/lib.sh"

src=$(dirname "$0")/../statusline.sh
[ -f "$src" ] || die "statusline.sh not found at $src"

if [ "$current" != null ] && ! ours && [ "${1:-}" != --replace ]; then
  echo "A different status line is already configured:"
  printf '%s\n' "$current" | jq .
  echo "Nothing was changed. To replace it (uninstall restores it), run again with --replace."
  exit 3
fi

mkdir -p "$dir"
cp "$src" "$script.$$"
chmod 755 "$script.$$"
mv -f "$script.$$" "$script"

if ours; then
  echo "Already set up. Refreshed $script"
  exit 0
fi
if [ "$current" != null ]; then printf '%s\n' "$current" > "$saved"; else rm -f "$saved"; fi
save_settings '.statusLine = {type: "command", command: $c, refreshInterval: 1}' --arg c "$cmd"
echo "duck-statusline is set up: $script"
echo "Icons need a Nerd Font in your terminal (https://www.nerdfonts.com)."

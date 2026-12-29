# Shared by duck-statusline's setup.sh and uninstall.sh (sourced, not run).
set -eu
die() { echo "duck-statusline: $*" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || die "jq is required and was not found (macOS: brew install jq)"

config=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
case $config in /*) ;; *) config=$PWD/$config ;; esac
dir=$config/duck-statusline   # outside the versioned plugin folder, so it survives updates
script=$dir/statusline.sh
saved=$dir/previous.json      # the statusLine we replaced
conf=$dir/duck-statusline.conf  # the chosen items and animation
cmd=$(jq -nr --arg p "$script" '"sh " + ($p | @sh)')

# follow a symlinked settings.json, so the link stays and its target is rewritten
settings=$config/settings.json
hops=0
while [ -L "$settings" ]; do
  hops=$((hops + 1)); [ "$hops" -le 40 ] || die "symlink loop at $config/settings.json"
  link=$(readlink "$settings")
  case $link in /*) settings=$link ;; *) settings=${settings%/*}/$link ;; esac
done

current=null
if [ -e "$settings" ]; then
  # empty counts as {}
  { [ -f "$settings" ] && jq -es 'length == 0 or (length == 1 and (.[0] | type == "object"))' "$settings" >/dev/null 2>&1; } ||
    die "$settings is not a valid JSON object. Nothing was changed; fix it and run this again."
  current=$(jq -cs '.[0].statusLine' "$settings")
fi

ours() { printf '%s' "$current" | jq -e --arg c "$cmd" 'type == "object" and .command == $c' >/dev/null; }

# save_settings <jq filter> [jq options]: back up, then replace atomically, keeping the file mode
save_settings() {
  filter=$1; shift
  tmp=$(mktemp "$settings.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  input=/dev/null
  if [ -e "$settings" ]; then
    backup=$config/settings.json.duck-backup-$(date +%Y%m%d-%H%M%S)-$$
    cp -p "$settings" "$backup"
    echo "Backup: $backup"
    cp -p "$settings" "$tmp"
    input=$settings
  fi
  jq -s "$@" "(.[0] // {}) | $filter" "$input" > "$tmp"
  mv -f "$tmp" "$settings"
}

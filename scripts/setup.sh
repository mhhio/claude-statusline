#!/bin/sh
# duck-statusline setup: copy statusline.sh to a stable path and point settings.json at it.
# Usage: sh setup.sh [--replace] [--items "NAME ..." | --items all] [--animation NAME]
#        sh setup.sh --show
#        sh setup.sh --preview [--items "NAME ..."] [--animation NAME]
# Exit 3: a different statusLine is configured and --replace was not given; nothing changed.
. "$(dirname "$0")/lib.sh"
set -f
nl='
'

# The one list of choices and their hints, in the order they are shown.
# statusline.sh must accept exactly these names (test-setup.sh checks it).
ITEMS='branch The git branch: which version of your code you are on
worktree The extra copy of your project folder you are in, if you use one
model Which Claude is answering you
effort How hard Claude thinks before it answers
context How much Claude can still remember in this chat
input How much text Claude read for its latest reply, counted in tokens (pieces of words)
output How much Claude has written since you last cleared the chat, counted in tokens
cost Estimated price of this chat at pay-as-you-go (API) prices, in US dollars. On a subscription you are not charged this.
quota5h How much of your 5-hour usage limit is left, in percent (subscription plans only, after the first answer)
quota7d How much of your weekly usage limit is left, in percent (subscription plans only, after the first answer)
repo Which project or folder you are in'
ANIMATIONS='duck A duck that paddles, gets sleepy and panics as Claude runs low on memory
cat A cat that blinks
crab A crab that snaps its claws
bat A bat that flaps its wings
owl An owl that blinks
bunny A bunny that twitches
fish A swimming fish
pacman A round muncher eating dots
none No animation'
names() { printf '%s\n' "$1" | while read -r n _; do printf '%s ' "$n"; done; }
all_items=$(names "$ITEMS")
all_anims=$(names "$ANIMATIONS")

src=$(dirname "$0")/../statusline.sh
[ -f "$src" ] || die "statusline.sh not found at $src"

replace="" mode=install items_set="" anim_set="" new_items="" new_anim=""
while [ $# -gt 0 ]; do
  case $1 in
    --replace) replace=1 ;;
    --show) mode=show ;;
    --preview) mode=preview ;;
    --items) [ $# -ge 2 ] || die "--items needs a value. Nothing was changed."
             shift; items_set=1 new_items=$1 ;;
    --animation) [ $# -ge 2 ] || die "--animation needs a value. Nothing was changed."
             shift; anim_set=1 new_anim=$1 ;;
    *) die "unknown option: $1 (use --replace, --show, --preview, --items \"NAMES\" or --animation NAME). Nothing was changed." ;;
  esac
  shift
done

# what is chosen now (defaults without a conf), then what was asked for on top
[ ! -f "$conf" ] || [ -r "$conf" ] ||
  die "cannot read $conf. Fix its permissions or remove it, then run this again. Nothing was changed."
now=$(sh "$src" --choices "$conf")
items=${now%%"$nl"*}; items=${items#items=}
anim=${now##*animation=}
# every=1: all items, saved without an items= line so that later ones show up too
every=""
if [ -n "$items_set" ]; then
  set -- $new_items
  if [ "$*" = all ]; then
    items=all
  else
    bad=""
    for w in $new_items; do
      case " $all_items" in *" $w "*) ;; *) bad="$bad $w" ;; esac
    done
    [ -z "$bad" ] || die "unknown item:$bad. Valid items: ${all_items% } (or all by itself). Nothing was changed."
    items=$new_items
  fi
fi
[ "$items" != all ] || every=1 items=$all_items
if [ -n "$anim_set" ]; then
  valid=""
  case $new_anim in
    ''|*[!a-z]*) ;;
    *) case " $all_anims" in *" $new_anim "*) valid=1 ;; esac ;;
  esac
  [ -n "$valid" ] || die "unknown animation: '$new_anim'. Valid animations: ${all_anims% }. Nothing was changed."
  anim=$new_anim
fi
# each name once, in the order of the list
words=" "
for w in $items; do words="$words$w "; done
items=""
for n in $all_items; do
  case $words in *" $n "*) items="$items${items:+ }$n" ;; esac
done
if [ -n "$items_set$anim_set" ] && [ -z "$items" ] && [ "$anim" = none ]; then
  die "nothing would be shown: choose at least one item or an animation. Nothing was changed."
fi

# list <kind> <list> <chosen names>: one "kind name on|off hint" line each
list() {
  printf '%s\n' "$2" | while read -r n hint; do
    case " $3 " in *" $n "*) on=on ;; *) on=off ;; esac
    printf '%-9s %-8s %-3s %s\n' "$1" "$n" "$on" "$hint"
  done
}
if [ "$mode" = show ]; then
  [ -z "$items_set$anim_set" ] || die "--show takes no --items or --animation"
  printf 'items=%s\nanimation=%s\n' "$items" "$anim"
  list item "$ITEMS" "$items"
  list animation "$ANIMATIONS" "$anim"
  exit 0
fi

if [ "$mode" = preview ]; then
  # the real statusline.sh, in a temp folder with a made-up project and chat.
  # No session_id, so it keeps no state.
  t=$(mktemp -d "${TMPDIR:-/tmp}/duck-preview.XXXXXX")
  trap 'rm -rf "$t"' EXIT
  trap 'exit 1' INT TERM HUP PIPE   # dash and busybox skip the EXIT trap on a signal
  cp "$src" "$t/statusline.sh"
  # a linked worktree by hand: enough for branch and worktree, without git
  mkdir -p "$t/git/refs/heads" "$t/gitdir" "$t/my-worktree"
  echo "gitdir: $t/gitdir" > "$t/my-worktree/.git"
  echo 'ref: refs/heads/my-branch' > "$t/gitdir/HEAD"
  echo "$t/git" > "$t/gitdir/commondir"
  : > "$t/git/refs/heads/my-branch"
  echo '{"type":"assistant","message":{"model":"claude-opus-5","stop_reason":"end_turn","usage":{"input_tokens":53100,"output_tokens":12400}}}' > "$t/chat.jsonl"
  input=$(jq -nc --arg d "$t/my-worktree" --arg c "$t/chat.jsonl" '{
    transcript_path: $c,
    workspace: {current_dir: $d, repo: {owner: "you", name: "my-project"}},
    model: {id: "claude-opus-5", display_name: "Opus 5"}, effort: {level: "high"},
    context_window: {remaining_percentage: 73},
    rate_limits: {five_hour: {used_percentage: 18}, seven_day: {used_percentage: 36}}}')
  esc=$(printf '\033')
  sample() {  # items animation -> the line, without colors
    printf 'items=%s\nanimation=%s\n' "$1" "$2" > "$t/duck-statusline.conf"
    printf '%s' "$input" | (unset GIT_DIR; COLUMNS='' TMPDIR=$t sh "$t/statusline.sh") | sed "s/$esc\[[0-9;]*m//g"
  }
  echo "Your status line:"
  sample "$items" "$anim"
  echo "Animations:"
  for a in $all_anims; do
    [ "$a" = none ] || printf '%-7s %s\n' "$a" "$(sample '' "$a")"
  done
  exit 0
fi

if [ "$current" != null ] && ! ours && [ -z "$replace" ]; then
  echo "A different status line is already configured:"
  printf '%s\n' "$current" | jq .
  echo "Nothing was changed. To replace it (uninstall restores it), run again with --replace."
  exit 3
fi
[ ! -d "$conf" ] || die "$conf is a folder; remove it and run this again. Nothing was changed."

mkdir -p "$dir"
cp "$src" "$script.$$"
chmod 755 "$script.$$"
mv -f "$script.$$" "$script"

# only when asked: without arguments an existing conf stays as it is
if [ -n "$items_set$anim_set" ]; then
  { [ -n "$every" ] || printf 'items=%s\n' "$items"
    printf 'animation=%s\n' "$anim"; } > "$conf.$$"
  mv -f "$conf.$$" "$conf"
  echo "Saved your choices: $conf"
fi

if ours; then
  echo "Already set up. Refreshed $script"
  exit 0
fi
if [ "$current" != null ]; then printf '%s\n' "$current" > "$saved"; else rm -f "$saved"; fi
save_settings '.statusLine = {type: "command", command: $c, refreshInterval: 1}' --arg c "$cmd"
echo "duck-statusline is set up: $script"
echo "Icons need a Nerd Font in your terminal (https://www.nerdfonts.com)."

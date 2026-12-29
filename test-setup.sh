#!/bin/sh
# Self-check for scripts/setup.sh and uninstall.sh: sh test-setup.sh   (SH=dash for another shell)
# Works only inside a temporary HOME and CLAUDE_CONFIG_DIR.
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d) && trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/it's a cfg"
c=$CLAUDE_CONFIG_DIR s=$CLAUDE_CONFIG_DIR/settings.json copy=$CLAUDE_CONFIG_DIR/duck-statusline/statusline.sh
fail=0
ok() { n=$1; shift; "$@" >/dev/null 2>&1 || { echo "FAIL $n"; fail=1; }; }
setup() { ${SH:-sh} "$here/scripts/setup.sh" "$@" >"$tmp/out" 2>&1; rc=$?; }
uninstall() { ${SH:-sh} "$here/scripts/uninstall.sh" >"$tmp/out" 2>&1; rc=$?; }
has() { jq -e "$1" "$s" >/dev/null 2>&1; }
fresh() { rm -rf "$c" "$tmp/real.json"; mkdir -p "$c" "$HOME"; }
mode() { ls -lL "$1" | cut -c1-10; }
is_ours() { has '.statusLine.type == "command" and .statusLine.refreshInterval == 1 and (.statusLine.command | startswith("sh ") and contains("duck-statusline"))'; }

# missing settings.json
fresh; setup
ok missing-rc test $rc = 0; ok missing-set is_ours; ok missing-copy cmp "$copy" "$here/statusline.sh"
ok command-runs sh -c "printf '{}' | sh -c \"\$(jq -r .statusLine.command \"\$1\")\"" _ "$s"
uninstall; ok missing-uninstall has '. == {}'; ok missing-clean test ! -e "$c/duck-statusline"

# empty settings.json
fresh; : > "$s"; setup; ok empty-set is_ours

# other keys, mode, rerun, backup
fresh; echo '{"model":"opus","env":{"A":"1"}}' > "$s"; chmod 640 "$s"; setup
ok keys has '.model == "opus" and .env == {A:"1"} and (keys | length) == 3'
ok mode test "$(mode "$s")" = -rw-r-----
ok backup sh -c 'jq -e ".statusLine == null and .model == \"opus\"" "$1"/settings.json.duck-backup-*' _ "$c"
cp "$s" "$tmp/first"; echo stale > "$copy"; setup
ok rerun-rc test $rc = 0; ok rerun-same cmp "$s" "$tmp/first"; ok rerun-refreshes cmp "$copy" "$here/statusline.sh"
ok rerun-no-backup test "$(ls "$c"/settings.json.duck-backup-* | wc -l)" -eq 1
uninstall; ok uninstall-keys has '. == {model:"opus",env:{A:"1"}}'; ok uninstall-mode test "$(mode "$s")" = -rw-r-----

# a different statusLine: ask first, then replace, rerun, restore
fresh; echo '{"statusLine":{"type":"command","command":"mine","padding":2},"x":1}' > "$s"; cp "$s" "$tmp/orig"; setup
ok other-rc test $rc = 3; ok other-untouched cmp "$s" "$tmp/orig"; ok other-shown grep -q mine "$tmp/out"
ok other-no-copy test ! -e "$c/duck-statusline"
setup --replace; ok replaced is_ours; setup; setup --replace
uninstall; ok restored has '.statusLine == {type:"command",command:"mine",padding:2} and .x == 1'
ok restored-clean test ! -e "$c/duck-statusline"

# uninstall leaves someone else's statusLine alone
fresh; setup; echo '{"statusLine":{"type":"command","command":"later"}}' > "$s"; cp "$s" "$tmp/orig"; uninstall
ok foreign-untouched cmp "$s" "$tmp/orig"; ok foreign-copy-gone test ! -e "$copy"
fresh; setup; jq '.statusLine.command += " | cat"' "$s" > "$tmp/n" && cp "$tmp/n" "$s"; uninstall
ok wrapped-keeps-copy test -f "$copy"

# symlinked settings.json (relative link)
fresh; echo '{"a":1}' > "$tmp/real.json"; ln -s ../real.json "$s"; setup
ok link-kept test -L "$s"; ok link-target jq -e '.a == 1 and .statusLine' "$tmp/real.json"
uninstall; ok link-kept-2 test -L "$s"; ok link-restored jq -e '. == {a:1}' "$tmp/real.json"

# invalid settings.json: stop, change nothing
for bad in '{"a":' '[1]' '{} {}'; do
  fresh; printf '%s' "$bad" > "$s"; setup
  ok "invalid-rc $bad" test $rc = 1
  ok "invalid-same $bad" test "$(cat "$s")" = "$bad"
  ok "invalid-nothing $bad" test "$(ls "$c")" = settings.json
done
fresh; setup; echo '{' > "$s"; uninstall; ok invalid-uninstall test $rc = 1; ok invalid-keeps-copy test -f "$copy"

# no jq: say so, change nothing
fresh; mkdir -p "$tmp/bin"; ln -sf "$(command -v dirname)" "$tmp/bin/dirname"
PATH="$tmp/bin" "$(command -v "${SH:-sh}")" "$here/scripts/setup.sh" >"$tmp/out" 2>&1; rc=$?
ok nojq-rc test $rc = 1; ok nojq-msg grep -q 'jq is required' "$tmp/out"; ok nojq-nothing test -z "$(ls "$c")"

# choices: stored next to the copy, without touching settings.json
conf=$c/duck-statusline/duck-statusline.conf
saved_is() { printf 'items=%s\nanimation=%s\n' "$1" "$2" | cmp -s - "$conf"; }
fresh; setup; ok no-args-no-conf test ! -e "$conf"
cp "$s" "$tmp/orig"; ls -i "$s" > "$tmp/inode"
setup --items "cost  model cost" --animation cat
ok choose-rc test $rc = 0; ok choose-saved saved_is "model cost" cat
setup --animation owl; ok keep-items saved_is "model cost" owl
setup --items "branch"; ok keep-anim saved_is branch owl
setup --items ""; ok no-items saved_is "" owl
setup --items repo --animation none; ok no-anim saved_is repo none
setup; ok rerun-keeps-conf saved_is repo none
ok choose-settings-same cmp "$s" "$tmp/orig"; ok choose-settings-not-rewritten sh -c 'ls -i "$1" | cmp -s - "$2"' _ "$s" "$tmp/inode"
ok choose-no-backup test -z "$(ls "$c" | grep duck-backup)"
cp "$conf" "$tmp/conf"
refused() {  # name, message, args...
  n=$1 m=$2; shift 2; setup "$@"
  ok "$n-rc" test $rc = 1; ok "$n-msg" grep -q -- "$m" "$tmp/out"; ok "$n-conf" cmp "$conf" "$tmp/conf"; ok "$n-settings" cmp "$s" "$tmp/orig"
}
refused bad-item   'unknown item: nope \*. Valid items: branch' --items "model nope *"
refused comma      'unknown item: model,cost'          --items model,cost
refused bad-anim   "unknown animation: 'dog'. Valid animations: duck" --animation dog
refused two-anims  "unknown animation: 'cat crab'"     --animation "cat crab"
refused no-anim    "unknown animation: ''"             --animation ""
refused half-bad   'unknown animation'                 --items cost --animation dog
refused nothing-1  'nothing would be shown'            --items ""
refused nothing-2  'nothing would be shown'            --items "" --animation none
refused no-value   '--items needs a value'             --items
refused bad-option 'unknown option: --item'            --item cost
setup --items model --animation duck; setup --items "" ; setup --items model --animation none; cp "$conf" "$tmp/conf"
refused nothing-3  'nothing would be shown'            --items ""
uninstall; ok uninstall-conf test ! -e "$c/duck-statusline"

# another status line: choices are not saved without --replace
fresh; echo '{"statusLine":{"type":"command","command":"mine"}}' > "$s"; setup --animation cat
ok other-choice-rc test $rc = 3; ok other-choice-nothing test ! -e "$c/duck-statusline"
setup --replace --animation cat; ok replace-choice sh -c 'echo animation=cat | cmp -s - "$1"' _ "$conf"
echo '{"statusLine":{"type":"command","command":"later"}}' > "$s"; uninstall; ok foreign-conf-gone test ! -e "$conf"

fresh; setup; mkdir "$conf"; setup --animation cat; ok conf-folder-rc test $rc = 1; ok conf-folder-empty test -z "$(ls -A "$conf")"

# all = every item, kept as "no items line"
only_anim() { echo "animation=$1" | cmp -s - "$conf"; }
shows_all() { setup --show; test "$(grep -c '^item .* on ' "$tmp/out")" = "$(grep -c '^item ' "$tmp/out")"; }
fresh; setup --items all --animation duck; ok all-saved only_anim duck; ok all-shown shows_all
setup --animation cat; ok all-keeps-no-line only_anim cat
setup --items cost; ok all-to-list saved_is cost cat
setup --items " all "; ok list-to-all only_anim cat
setup --items "all cost"; ok all-mixed test $rc = 1; ok all-mixed-same only_anim cat
: > "$conf"; setup --show; ok empty-conf-all shows_all
echo 'items=cost' > "$conf"; setup --animation owl; ok list-stays saved_is cost owl

# an unreadable conf is not replaced by the defaults
chmod 000 "$conf"
if [ ! -r "$conf" ]; then  # root reads anything
  setup --animation fish; ok unreadable-rc test $rc = 1; ok unreadable-msg grep -q 'cannot read' "$tmp/out"
  setup; ok unreadable-rerun test $rc = 1; setup --show; ok unreadable-show test $rc = 1
  chmod 644 "$conf"; ok unreadable-kept saved_is cost owl
fi

# uninstall removes what a killed run left behind, and only that
d=$c/duck-statusline
: > "$d/statusline.sh.123"; : > "$d/duck-statusline.conf.45"; : > "$c/settings.json.AbC123"
uninstall; ok leftovers-gone test ! -e "$d"; ok leftovers-others test -e "$c/settings.json.AbC123"
fresh; setup; : > "$d/statusline.sh.bak"; : > "$d/notes.1"; uninstall
ok leftovers-strangers-kept sh -c 'test -e "$1/statusline.sh.bak" && test -e "$1/notes.1"' _ "$d"

# --show and --preview change nothing and need no installed copy
fresh; setup --show; ok show-rc test $rc = 0
ok show-items grep -q '^items=branch worktree ' "$tmp/out"; ok show-anim grep -q '^animation=duck$' "$tmp/out"
ok show-hint grep -q '^item      cost     on  Estimated price .*you are not charged this' "$tmp/out"
ok show-none grep -q '^animation none     off No animation' "$tmp/out"
setup --show --animation cat; ok show-extra test $rc = 1
mkdir "$tmp/t"; TMPDIR="$tmp/t" setup --preview --items "branch worktree cost" --animation owl
ok preview-rc test $rc = 0; ok preview-line grep -q 'my-branch.*my-worktree.*\$0\..*{' "$tmp/out"
ok preview-all test "$(sed -n '/^Animations:/,$p' "$tmp/out" | wc -l)" -eq 9
setup --preview; ok preview-quota grep -q '5h 82% 7d 64%' "$tmp/out"
ok preview-fish grep -q '^fish .*><>' "$tmp/out"
ok preview-cleans test -z "$(ls -A "$tmp/t")"; ok preview-touches-nothing test -z "$(ls -A "$c")"
# the temp folder also goes when the reader closes the pipe, or on TERM and HUP
TMPDIR="$tmp/t" ${SH:-sh} "$here/scripts/setup.sh" --preview 2>/dev/null | :
ok preview-pipe test -z "$(ls -A "$tmp/t")"
mkdir "$tmp/slow"; printf '#!/bin/sh\nsleep 1\nexec %s "$@"\n' "$(command -v sed)" > "$tmp/slow/sed"; chmod +x "$tmp/slow/sed"
for sig in TERM HUP; do
  TMPDIR="$tmp/t" PATH="$tmp/slow:$PATH" ${SH:-sh} "$here/scripts/setup.sh" --preview >/dev/null 2>&1 & pid=$!
  sleep 0.5; ok "preview-$sig-running" test -n "$(ls -A "$tmp/t")"
  kill -$sig $pid; wait $pid 2>/dev/null
  ok "preview-$sig" test -z "$(ls -A "$tmp/t")"
done
setup --show; ok show-quota5h grep -q '^item      quota5h  on  How much of your 5-hour' "$tmp/out"; ok show-quota7d grep -q '^item      quota7d  on  How much of your weekly' "$tmp/out"
setup --preview --animation dog; ok preview-bad test $rc = 1

# the list in setup.sh and what statusline.sh accepts are the same
setup --show
listed() { awk -v k="$1" '$1 == k { print $2 }' "$tmp/out" | sort; }
ok same-items test "$(listed item)" = "$(sed -n 's/^all="\(.*\)"$/\1/p' "$here/statusline.sh" | tr ' ' '\n' | sort)"
ok same-anims test "$(listed animation)" = "$(sed -n 's/.*case \$w in \(duck|[a-z|]*\)) anim=.*/\1/p' "$here/statusline.sh" | tr '|' '\n' | sort)"
for a in $(listed animation); do  # and each one really draws something
  echo "animation=$a" > "$tmp/one"
  ok "accepts-$a" test "$(sh "$here/statusline.sh" --choices "$tmp/one" | tail -1)" = "animation=$a"
  [ "$a" = none ] || ok "draws-$a" test -n "$(printf '{}' | { mkdir -p "$tmp/d"; cp "$here/statusline.sh" "$tmp/d/"; echo "items=" > "$tmp/d/duck-statusline.conf"; echo "animation=$a" >> "$tmp/d/duck-statusline.conf"; sh "$tmp/d/statusline.sh"; })"
done

[ "$fail" = 0 ] && echo ok
exit $fail

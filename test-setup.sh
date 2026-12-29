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

[ "$fail" = 0 ] && echo ok
exit $fail

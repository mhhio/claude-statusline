#!/bin/sh
# Self-check for statusline.sh: sh test.sh   (set SH=dash to try another shell)
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d) && trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp"
t=$tmp/t.jsonl state=$tmp/cc-statusline/s
fail=0
B=$(printf '\356\202\240') W=$(printf '\357\206\273')  # branch U+E0A0, worktree U+F1BB

row() { printf '{"type":"assistant","message":{"model":"claude-%s","stop_reason":"end_turn","content":"é€😀","usage":{"input_tokens":%s,"output_tokens":%s,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}\n' "$1" "$2" "$3"; }
run() {  # [remaining_percentage] [transcript] -> plain text without the duck
  printf '{"session_id":"s","transcript_path":"%s","cwd":"%s","context_window":{"remaining_percentage":%s}}' "${2:-$t}" "$tmp/repo" "${1:-50}" |
    ${SH:-sh} "$here/statusline.sh" 2>&1 | sed 's/.\[[0-9;]*m//g; s/  | *[<>](.*//'
}
is() { case $(run "$3" "$4") in *"$2"*) ;; *) echo "FAIL $1: wanted '$2', got '$(run "$3" "$4")'"; fail=1 ;; esac; }
zero() { mkdir -p "${state%/*}"; echo '50|0|0' > "$state"; }  # old-version state format

git init -q -b one "$tmp/repo"; git -C "$tmp/repo" -c user.email=a@b -c user.name=a commit -qm x --allow-empty

row opus 1000 2000 > "$t"
is first-run        '↑1.0k ↓0.0k $0.00'
is branch           'one '
is main-checkout    "$B one  |"
git -C "$tmp/repo" checkout -qb feat/two
is branch-switch    'feat/two '
git -C "$tmp/repo" checkout -q --detach
is detached         'HEAD '
git -C "$tmp/repo" checkout -q one; git -C "$tmp/repo" pack-refs --all
is packed-ref       'one '

zero; is migrated   '↓2.0k $0.06'
row sonnet 3000 4000 > "$tmp/next"
head -c 60 "$tmp/next" >> "$t"
is half-line        '↑1.0k ↓2.0k $0.06'
tail -c +61 "$tmp/next" >> "$t"
is completed-line   '↑3.0k ↓6.0k $0.12'
[ "$(sed -n 2p "$state" | cut -d'|' -f3)" -eq "$(wc -c < "$t")" ] || { echo "FAIL offset is not the byte size"; fail=1; }

is clear            '↓0.0k $0.00' 90
row opus 500 1000 >> "$t"
is after-clear      '↑0.5k ↓1.0k $0.03' 89

zero
row opus 1 100 > "$t";                              is shrunk       '↓0.1k'
{ row opus 1 200; row opus 1 200; } > "$tmp/n"; mv "$tmp/n" "$t"; is replaced '↓0.4k'
{ row opus 1 30000; row opus 1 10; row opus 1 10; } > "$t"; is rewritten-in-place '↓30.0k'
row haiku 7000 700 > "$tmp/other";                  is other-file   '↑7.0k ↓0.7k' 50 "$tmp/other"

for junk in '' 'garbage' '50|x|y' '50|0|0
1|2|3|4|5|6|7
'"$t" "\$(touch $tmp/pwned)|a|b"; do
  printf '%s\n' "$junk" > "$state"
  out=$(run)
  case $out in *rror*|*'not found'*|'') echo "FAIL corrupt state '$junk': $out"; fail=1 ;; esac
done
[ ! -e "$tmp/pwned" ] || { echo "FAIL state was executed"; fail=1; }
zero; is recovered  '↓30.0k'

# malformed usage rows: only their bad part is skipped, nothing is printed about them
zero; row opus 1000 2000 > "$t"
for bad in '"usage":{"output_tokens":"x"}' '"usage":5' '"usage":true' '"model":5,"usage":{"output_tokens":100}' \
           '"usage":{"input_tokens":"a","cache_read_input_tokens":"b","output_tokens":"c"}'; do
  printf '{"message":{%s}}\n' "$bad" >> "$t"
done
row opus 500 100 >> "$t"
is bad-rows         '50% ↑0.5k ↓2.2k $0.06'
case $(run) in *rror*) echo "FAIL bad-rows stderr: $(run)"; fail=1 ;; esac
[ "$(sed -n 2p "$state" | cut -d'|' -f3)" -eq "$(wc -c < "$t")" ] || { echo "FAIL bad rows stalled the offset"; fail=1; }

# a relative transcript_path resolves from where the script was started, not the session dir
cd "$tmp" || exit 1
zero; row opus 1000 2000 > rel.jsonl;               is relative        '↑1.0k ↓2.0k' 50 rel.jsonl
row opus 3000 4000 >> rel.jsonl;                    is relative-grown  '↑3.0k ↓6.0k' 50 rel.jsonl

# one API message spans several rows with the same usage: counted once, by the last
idrow() { row opus 1000 "$2" | sed "s/\"model\"/\"id\":\"$1\",&/"; }  # id (JSON-escaped) output
zero; { idrow a 2000; idrow a 2000; idrow a 2000; } > "$t"; is repeated-rows   '↓2.0k $0.06'
idrow a 2000 >> "$t";                                       is repeated-split  '↓2.0k $0.06'
idrow a 5000 >> "$t";                                       is last-row-grows  '↓5.0k $0.13'
idrow b 3000 >> "$t";                                       is next-id         '↓8.0k $0.21'
{ row opus 1000 2000; row opus 1000 2000; } >> "$t";        is no-id           '↓12.0k $0.32'
hostile='x|y\\n$(touch pwned) null *'
idrow "$hostile" 3000 >> "$t";                              is hostile-id      '↓15.0k $0.40'
idrow "$hostile" 3000 >> "$t";                              is hostile-again   '↓15.0k $0.40'
[ ! -e "$tmp/repo/pwned" ] && [ "$(wc -l < "$state")" -eq 4 ] || { echo "FAIL message id broke the state"; fail=1; }

# state holding per-row totals: recounted, bases shrunk by new total / old total
{ idrow a 2000; idrow a 2000; } > "$t"
printf '50|1000|0.01\n1|1|1|1000|4000|0.11|0\n%s\n' "$t" > "$state"
is migrate-scaled   '↓1.5k $0.05'
is migrate-once     '↓1.5k $0.05'
echo '50|9000|9' > "$state";                                is migrate-no-total '↓0.0k $0.00'

# linked worktree: stdin here has no git_worktree, so it comes from .git
git -C "$tmp/repo" worktree add -q "$tmp/repo-x" -b topic
wtrun() { printf '{"cwd":"%s"%s}' "$1" "$2" | ${SH:-sh} "$here/statusline.sh" | sed 's/.\[[0-9;]*m//g; s/  | *[<>](.*//'; }
has() { out=$(wtrun "$2" "$4"); case $out in *"$3"*) ;; *) echo "FAIL $1: wanted '$3', got '$out'"; fail=1 ;; esac; }
has wt-name           "$tmp/repo-x" "$B topic  $W  |"
mkdir "$tmp/repo-x/sub"
git -C "$tmp/repo" worktree add -q "$tmp/uuid-1" -b other && git -C "$tmp/repo" worktree move "$tmp/uuid-1" "$tmp/nice"
mkdir "$tmp/nice/sub"
has wt-folder-name    "$tmp/nice/sub" "$B other  $W nice" ',"workspace":{"current_dir":"'"$tmp/nice/sub"'","git_worktree":"uuid-1"}'
has wt-subdir         "$tmp/repo-x/sub" "$W repo-x"
git -C "$tmp/repo" worktree add -q "$tmp/same" -b same
has wt-equals-branch  "$tmp/same" "$B same  $W  |"
has wt-stdin-field    "$tmp/same" "$B same  $W  |" ',"workspace":{"current_dir":"'"$tmp/same"'","git_worktree":"same"}'
# model icon by family, from id or display name, any case; the name stays one space after it
model() { has "model-$1" "$tmp/repo" "$(printf "$2") $4" ",\"model\":{\"id\":\"$3\",\"display_name\":\"$4\"}"; }
model opus    '\357\210\231' claude-opus-5   'Opus 5'       # U+F219
model sonnet  '\357\200\201' x               'SONNET 5'     # U+F001
model haiku   '\357\203\247' claude-HAIKU-5  'Small'        # U+F0E7
model fable   '\357\203\220' claude-fable-5  'Fable 5'      # U+F0D0
model mythos  '\357\203\220' x               'Mythos 5'
model unknown '\342\234\246' other-1         'Other'        # U+2726

git -C "$tmp/repo" -c protocol.file.allow=always submodule --quiet add "$tmp/repo" mod 2>/dev/null
[ -f "$tmp/repo/mod/.git" ] || { echo "FAIL no submodule to test"; fail=1; }
case $(wtrun "$tmp/repo/mod") in *"$W"*|'') echo "FAIL submodule: '$(wtrun "$tmp/repo/mod")'"; fail=1 ;; esac

# duck-statusline.conf next to the script picks items and animation
mkdir "$tmp/bin"; cp "$here/statusline.sh" "$tmp/bin/"
conf=$tmp/bin/duck-statusline.conf
row opus 1000 2000 > "$tmp/c.jsonl"
cfg() {  # conf content (printf format) -> plain status line
  printf "$1" > "$conf"
  printf '{"session_id":"c","transcript_path":"%s","cwd":"%s","context_window":{"remaining_percentage":73},"model":{"display_name":"Opus"},"effort":{"level":"high"}}' "$tmp/c.jsonl" "$tmp/repo" |
    ${SH:-sh} "$tmp/bin/statusline.sh" 2>&1 | sed 's/.\[[0-9;]*m//g'
}
eq() { out=$(cfg "$2"); [ "$out" = "$3" ] || { echo "FAIL conf-$1: wanted '$3', got '$out'"; fail=1; }; }
eq hidden-all   'items=\nanimation=none\n'                    ''
# totals count while hidden: two rows arrive unseen, then show
echo '73|0|0' > "$tmp/cc-statusline/c"
eq hidden-first 'items=\nanimation=none\n'                    ''
row opus 1000 2000 >> "$tmp/c.jsonl"
eq hidden-again 'items=\nanimation=none\n'                    ''
eq still-counts 'items=output cost\nanimation=none\n'         '↓4.0k $0.11'
eq effort-only  'items=effort\r\nanimation=none\r\n'          'high effort'
eq unknown-word 'items=nope context *\nanimation=none\n'       '◔ 73%'
path=$tmp/repo; [ ${#path} -le 20 ] || path=…$(printf %s "$path" | tail -c 19)
eq no-stray     'items=branch repo\nanimation=none\n'         "$B one  | $(printf '\357\201\273') $path"
for a in 'duck [<>].* 8' 'cat =^.* 6' 'crab [Vv].* 7' 'bat [/\\-].* 7' 'owl {.* 5' 'bunny (=.* 7' 'fish [~>].* 8' 'pacman [-C].* 7'; do
  set -f; set -- $a; set +f
  out=$(cfg "items=\nanimation=$1")
  [ ${#out} -eq "$3" ] && expr "x$out" : "x$2" >/dev/null || { echo "FAIL animation $1: '$out'"; fail=1; }
done
eq line-cap     "items=model\nanimation=none\n$(printf 'x=1\\n%.0s' $(seq 20))items=cost\n" "$(printf '\357\210\231') Opus"
eq trailing     'items=cost \t\r\r\nanimation=none\r\r\n'          '$0.11'
# plan limits left: rate_limits JSON -> the group, alone on the line
G=$(printf '\357\203\244') later=4000000000
quota() {  # name, rate_limits JSON, wanted [, items]
  printf 'items=%s\nanimation=none\n' "${4:-quota5h quota7d}" > "$conf"
  out=$(printf '{"rate_limits":%s}' "$2" | ${SH:-sh} "$tmp/bin/statusline.sh" 2>&1 | sed 's/.\[[0-9;]*m//g')
  [ "$out" = "$3" ] || { echo "FAIL quota-$1: wanted '$3', got '$out'"; fail=1; }
}
w() { printf '{"used_percentage":%s,"resets_at":%s}' "$1" "${2:-$later}"; }
both() { printf '{"five_hour":%s,"seven_day":%s}' "$(w "$1")" "$(w "$2")"; }
quota both       "$(both 18 36)"                 "$G 5h 82% 7d 64%"
quota only-5h    "{\"five_hour\":$(w 18)}"        "$G 5h 82%"
quota only-7d    "{\"seven_day\":$(w 36)}"        "$G 7d 64%"
quota none       '{}'                            ''
quota null       'null'                          ''
quota not-object '"x"'                           ''
quota bad-window '{"five_hour":5,"seven_day":[]}' ''
quota zero-full  "$(both 0 100)"                 "$G 5h 100% 7d 0%"
quota over       "$(both 130 -5)"                "$G 5h 0% 7d 100%"
quota fraction   "$(both 23.5 99.1)"             "$G 5h 76% 7d 0%"
quota string     "$(both '"50"' 36)"             "$G 7d 64%"
quota null-used  "$(both null null)"             ''
quota stale      "{\"five_hour\":$(w 18 1000),\"seven_day\":$(w 36)}" "$G 7d 64%"
quota no-reset   '{"five_hour":{"used_percentage":18}}' "$G 5h 82%"
quota one-item   "$(both 18 36)"                 "$G 7d 64%"  quota7d
quota hidden     "$(both 18 36)"                 ''           effort
# green over 50, yellow over 20, red at 20 or less; dim icon and labels
printf 'items=quota5h quota7d\nanimation=none\n' > "$conf"
for c in '49 51 32' '50 50 33' '79 21 33' '80 20 31'; do
  set -- $c
  out=$(printf '{"rate_limits":%s}' "$(both "$1" 0)" | ${SH:-sh} "$tmp/bin/statusline.sh")
  case $out in *"[$3m$2%"*) ;; *) echo "FAIL quota color at $2% left: $out"; fail=1 ;; esac
done
case $out in *'[90m5h'*) ;; *) echo "FAIL quota label not dim"; fail=1 ;; esac
# between the usage block and the repo, one "|" on each side
printf 'items=cost quota5h quota7d repo\nanimation=none\n' > "$conf"
out=$(printf '{"session_id":"c","transcript_path":"%s","cwd":"/x","rate_limits":%s}' "$tmp/c.jsonl" "$(both 18 36)" | ${SH:-sh} "$tmp/bin/statusline.sh" | sed 's/.\[[0-9;]*m//g')
case $out in "\$"*"  | $G 5h 82% 7d 64%  | "*"/x") ;; *) echo "FAIL quota placement: $out"; fail=1 ;; esac

# wrapped rows share their "|" columns, and nothing gets wider than the line
printf 'items=branch model effort context input output cost quota5h quota7d repo\n' > "$conf"
for cols in $(seq 30 3 170); do
  out=$(printf '{"session_id":"c","transcript_path":"%s","cwd":"%s","context_window":{"remaining_percentage":73},"model":{"display_name":"Opus 5.6"},"effort":{"level":"medium"},"rate_limits":%s,"workspace":{"repo":{"owner":"mhhio","name":"duck-statusline"}}}' "$tmp/c.jsonl" "$tmp/repo" "$(both 14 21)" |
    COLUMNS=$cols ${SH:-sh} "$tmp/bin/statusline.sh" | sed 's/.\[[0-9;]*m//g')
  printf '%s' "$out" | jq -Rse --argjson max $((cols - 4)) 'split("\n") | map(explode) |
    any(.[]; implode | contains("Opus 5.6")) and (length == 1 or all(.[]; (indices(124) == [] or length == $max) and length <= ([$max, 30] | max))
     and ([.[] | indices(124) | to_entries[]] | group_by(.key) | all(.[]; map(.value) | unique | length == 1)))' >/dev/null ||
    { printf 'FAIL align at COLUMNS=%s:\n%s\n' "$cols" "$out"; fail=1; break; }
  # a full first row must not pin columns that push later items onto rows of their own
  [ "$cols" != 90 ] || [ "$(printf '%s\n' "$out" | wc -l)" -eq 2 ] ||
    { printf 'FAIL wrap at COLUMNS=90:\n%s\n' "$out"; fail=1; }
done

dflt=$(cfg '' | sed 's/  | *[<>](.*//')
for junk in 'items=nope\nanimation=dragon' 'animation=\nwhat=1' '\000\377\001garbage\nitems' 'items=$(touch pwned);`touch pwned`' \
            "items=$(printf 'model %.0s' $(seq 100))"; do
  out=$(cfg "$junk" | sed 's/  | *[<>](.*//')
  [ "$out" = "$dflt" ] || { echo "FAIL junk conf '$junk': '$out'"; fail=1; }
done
[ ! -e "$tmp/repo/pwned" ] && [ ! -e pwned ] || { echo "FAIL conf was executed"; fail=1; }

[ "$fail" = 0 ] && echo ok
exit $fail

#!/bin/sh
# duck-statusline: a status line for Claude Code in the Powerlevel10k lean prompt style
# Shows: branch  worktree  |  model effort  |  ctx% ↑input ↓output $cost  |  5h% 7d% left  |  repo  |  duck,
# each with a hint icon
#
# Install: drop this anywhere, chmod +x, then in ~/.claude/settings.json:
#   "statusLine": { "type": "command", "command": "sh /path/to/statusline.sh", "refreshInterval": 1 }
# refreshInterval (seconds) keeps the duck moving while the session is idle.
# The duck steps every 2s when idle and 5x a second (as far as redraws show it)
# while a turn is in progress.
# Requires: jq, awk, ls, tail (POSIX sh otherwise) and a Nerd Font for most icons.
# Each row is justified to $COLUMNS - 4, wrapping between segments when needed;
# wrapped rows line up their "|" separators.
# Optional duck-statusline.conf next to this script picks what to show:
#   items=branch worktree model effort context input output cost quota5h quota7d repo
#   animation=duck        (duck cat crab bat owl bunny fish pacman none)
# Only its first 20 lines are read. "--choices FILE" prints what FILE means.
#
# /clear keeps the SAME session_id + transcript file and does NOT reset
# cost.total_cost_usd, and the transcript retains every prior usage row. So a
# naive output-sum and the piped cost both carry across /clear. We snapshot a
# per-session baseline and subtract it, resetting output+cost whenever the
# context window frees up — i.e. on /clear or /compact, the only times
# remaining_percentage rises (normal turns only ever consume context).
#
# CPU: one jq per run. The transcript is read incrementally: per-session state
# keeps running totals and the byte offset of the last complete line, so only
# appended bytes are parsed (tail), and nothing when inode + size are unchanged.
# State, one file per session, replaced atomically:
#   pct|out_base|cost_base               <- the whole format of older versions
#   inode|size|offset|in|out|cost|busy|last_out|last_cost
#   transcript path
#   id of the last usage row's message (base64), whose share of out/cost is last_*
# One API message spans several rows that repeat its usage (always consecutive
# among usage rows), so each message.id counts once, by its last row. A line 2
# without last_* holds per-row (inflated) totals: recount once, rescale the bases.

set -f

# --- choices (read as data only; before any cd, $0 may be relative) ---
# A missing or wholly unknown line keeps its default; an empty items= hides all.
all="branch worktree model effort context input output cost quota5h quota7d repo"
items=" $all " anim=duck listed=""
case $0 in */*) conf=${0%/*}/duck-statusline.conf ;; *) conf=./duck-statusline.conf ;; esac
[ "${1:-}" != --choices ] || conf=$2   # for setup.sh: one parser for both
if [ -f "$conf" ] && [ -r "$conf" ]; then
  n=0
  # capped, so a huge file cannot stall the line (one giant line still costs)
  while [ "$n" -lt 20 ] && { IFS= read -r line || [ -n "$line" ]; }; do
    n=$((n + 1))
    [ ${#line} -lt 500 ] || continue   # no real choice is that long
    line=${line%"${line##*[![:space:]]}"}   # trailing blanks, CRLF
    case $line in
      items=*)
        want=" " any=""
        for w in ${line#*=}; do
          any=1
          case " $all " in *" $w "*) want="$want$w " ;; esac
        done
        [ -n "$any" ] && [ "$want" = " " ] || { items=$want listed=1; } ;;
      animation=*)
        for w in ${line#*=}; do
          case $w in duck|cat|crab|bat|owl|bunny|fish|pacman|none) anim=$w ;; esac
        done ;;
    esac
  done < "$conf"
fi
if [ "${1:-}" = --choices ]; then
  set -- $items
  [ -n "$listed" ] || set -- all   # no items line: every item, later ones too
  printf 'items=%s\nanimation=%s\n' "$*" "$anim"
  exit
fi

nl='
'
input=""
while IFS= read -r line || [ -n "$line" ]; do input="$input$line$nl"; done

# string value of a JSON key, without a process; jq only if it holds escapes
field() {
  V=""
  case $input in *"\"$1\""*) ;; *) return ;; esac
  V=${input#*"\"$1\""}
  case ${V%%\"*} in *[!:[:space:]]*) V=""; return ;; esac
  V=${V#*\"}
  V=${V%%\"*}
  case $V in *\\*) V=$(printf '%s' "$input" | jq -r --arg k "$1" 'first(.. | objects | .[$k] | strings)') ;; esac
}
field session_id; sid=$V
field transcript_path; transcript=$V
field current_dir; cwd=$V
[ -n "$cwd" ] || { field cwd; cwd=$V; }

# --- saved state (read as data only; anything odd means recompute) ---
state="" line1="" line2="" spath="" lid=""
if [ -n "$sid" ]; then
  state_dir="${TMPDIR:-/tmp}/cc-statusline"
  [ -d "$state_dir" ] || mkdir -p "$state_dir" 2>/dev/null
  state="$state_dir/$sid"
  if [ -f "$state" ]; then
    { IFS= read -r line1; IFS= read -r line2; IFS= read -r spath; IFS= read -r lid; } 2>/dev/null < "$state"
  fi
fi
has_state=""
prev_pct="" out_base="" cost_base=""
case $line1 in
  *[!0-9.eE+\|-]*) ;;
  *\|*\|*) has_state=1; IFS='|' read -r prev_pct out_base cost_base <<EOF
$line1
EOF
  ;;
esac
sino="" ssize="" off="" s_in="" s_out="" s_cost="" busy="" lout="" lcost=""
old_out="" old_cost="" migrate=$has_state
[ ${#lid} -lt 2000 ] || lid=""
case $line2 in
  *[!0-9.eE+\|-]*) ;;
  *\|*\|*\|*\|*\|*\|*\|*\|*) migrate=""; IFS='|' read -r sino ssize off s_in s_out s_cost busy lout lcost <<EOF
$line2
EOF
  ;;
  *\|*\|*\|*\|*\|*\|*) IFS='|' read -r _ _ _ _ old_out old_cost _ <<EOF
$line2
EOF
  ;;
esac
case "$sino$ssize$off" in *[!0-9]*) off="" ;; esac

# --- which part of the transcript is new? ---
ino="" size="" read_new=""
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  # absolute, because we cd to the session dir before reading it
  case $transcript in /*) file=$transcript ;; *) file=$PWD/$transcript ;; esac
  set -- $(ls -lniL -- "$file" 2>/dev/null)
  ino=$1 size=$6
fi
if [ -z "$ino" ]; then
  # nothing to recount from: a migration waits for the transcript
  off="" s_in="" s_out="" s_cost="" busy="" lout="" lcost="" migrate=""
elif [ -z "$off" ] || [ "$spath" != "$transcript" ] || [ "$sino" != "$ino" ] || [ "$size" -lt "$off" ]; then
  off=0 s_in="" s_out="" s_cost="" busy="" lout="" lcost="" lid="" read_new=1
elif [ "$size" != "$ssize" ]; then
  read_new=1
fi

# --- git branch of the current dir ---
# Read .git/HEAD directly; ask git only for the unusual layouts.
branch="" wtname=""
if [ -n "$cwd" ] && cd -P "$cwd" 2>/dev/null; then
  d=$PWD gd="" head=""
  while :; do
    if [ -d "$d/.git" ]; then gd="$d/.git"; break; fi
    if [ -f "$d/.git" ]; then
      IFS= read -r gd < "$d/.git"; gd=${gd#gitdir: }
      case $gd in /*) ;; *) gd="$d/$gd" ;; esac
      break
    fi
    if [ -f "$d/HEAD" ] && [ -d "$d/objects" ]; then gd="$d"; break; fi
    [ -n "$d" ] || break
    d=${d%/*}
  done
  if [ -n "$gd${GIT_DIR:-}" ]; then
    [ -f "$gd/HEAD" ] && IFS= read -r head < "$gd/HEAD"
    common=$gd
    if [ -f "$gd/commondir" ]; then
      # only a linked worktree has one (a submodule's .git file leads to none)
      wtname=${d##*/}
      IFS= read -r common < "$gd/commondir"
      case $common in /*) ;; *) common="$gd/$common" ;; esac
    fi
    ref=${head#ref: refs/heads/}
    if [ -z "${GIT_DIR:-}" ] && [ "$ref" != "$head" ] \
       && [ -f "$common/refs/heads/$ref" ] && [ ! -e "$common/refs/tags/$ref" ]; then
      branch=$ref
    elif [ -z "${GIT_DIR:-}" ] && [ ${#head} -ge 40 ] && [ "${head#*[!0-9a-f]}" = "$head" ]; then
      branch=HEAD
    else
      branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
    fi
  fi
fi

# Everything else is one jq: new transcript lines on stdin, the piped JSON in $j.
# First three output lines are the new state (lines 1, 2, 4), the rest is the status line.
# Cost is computed here because Claude Code's piped total_cost_usd misprices
# claude-fable-5 (bills it at Opus rates). Rates are $/MTok input,output; cache
# read 0.1x input, cache write 1.25x (5m TTL) / 2x (1h TTL).
prog='
  def num: tonumber? // null;
  # section hint and model icons, from a Nerd Font; swap any of them here (one column each)
  { branch: "\ue0a0",   # Powerline branch
    wt:     "\uf1bb",   # tree
    repo:   "\uf07b",   # folder
    limit:  "\uf0e4",   # gauge: plan limits left
    opus:   "\uf219",   # gem
    sonnet: "\uf001",   # music note
    haiku:  "\uf0e7",   # lightning bolt
    fable:  "\uf0d0",   # magic wand (Mythos too)
    other:  "\u2726" }  # four-pointed star: any other model
  as $icon |
  def rates(m):
    if   (m | test("fable|mythos")) then [10, 50]
    elif (m | test("opus"))         then [5, 25]
    elif (m | test("sonnet"))       then [3, 15]
    elif (m | test("haiku"))        then [1, 5]
    else [10, 50] end;
  def price: rates(.model // "") as [$in, $out]
    | .usage
    | ((.input_tokens // 0) * $in
       + (.output_tokens // 0) * $out
       + (.cache_read_input_tokens // 0) * $in * 0.1
       + (if .cache_creation then
            (.cache_creation.ephemeral_5m_input_tokens // 0) * $in * 1.25
            + (.cache_creation.ephemeral_1h_input_tokens // 0) * $in * 2
          else (.cache_creation_input_tokens // 0) * $in * 1.25 end)
      ) / 1e6;
  def text: .message.content
    | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | first // "") end;
  # --- working or idle? ---
  # stdin has no busy field, so read it off the transcript: a turn is in progress
  # unless the last main-chain message ends one. Unreadable = idle.
  # ponytail: a session killed mid-turn reads as working until the next prompt.
  def turn:
    select(.isSidechain != true and .isCompactSummary != true)
    | select(
        .type == "assistant"
        or (.type == "system" and .subtype == "turn_duration")
        # skip local slash commands and meta notes; peer messages do start a turn
        or (.type == "user" and (.isMeta != true or .origin != null)
            and (text | test("^<(command-name|local-command-)") | not)))
    | if .type == "user" then (text | startswith("[Request interrupted") | not)
      elif .type == "assistant" then
        .isApiErrorMessage != true
        and (.message.stop_reason | IN("end_turn", "stop_sequence", "max_tokens", "refusal") | not)
      else false end;
  # a malformed row loses only its own bad part: no error, no non-number in a total
  def safe(f): [try f catch empty | numbers] | first;
  # .lout/.lcost: what message .id has added so far; a repeat of it replaces that
  def count($m):
    ([$m.id | strings | select(length < 200) | @base64] | first) as $id
    | safe($m.usage.output_tokens) as $o | safe($m | price) as $c
    | (if $id != null and $id == .id then . else .lout = null | .lcost = null end)
    | (if $o == null then . else .out = (.out // 0) - (.lout // 0) + $o | .lout = $o end)
    | (if $c == null then . else .cost = (.cost // 0) - (.lcost // 0) + $c | .lcost = $c end)
    | .id = $id;
  def row($line):
    ([$line | fromjson? | objects] | first // null) as $e
    | if $e == null then . else
        ([$e.message | objects | select(.usage)] | first) as $m
        | (if $m == null then . else
             .in = safe($m.usage | .input_tokens + .cache_read_input_tokens + .cache_creation_input_tokens)
             | count($m)
           end)
        | ([try ($e | turn) catch empty] | first) as $t
        | if $t == null then . else .busy = (if $t then 1 else 0 end) end
      end;
  # printf "%.Nf" for x >= 0, with m = 10^N (half-even on the exact binary value)
  def fix($x; $m):
    ($x * $m) as $p | ($p | floor) as $f
    | fma($x; $m; -$p) as $e
    | (if $p - $f > 0.5 or ($p - $f == 0.5 and ($e > 0 or ($e == 0 and $f % 2 == 1))) then $f + 1 else $f end) as $n
    | "\($n / $m | floor).\("\($n % $m + $m)"[1:])";
  def fmtk: fix(. / 1000; 10) + "k";

  # lines are consumed one late: the last one is not a transcript line but the
  # number of bytes they took (from complete(), absent when nothing was read)
  reduce inputs as $line (
    {held: null, bad: false, in: ($in | num), out: ($out | num),
     cost: ($cost | num), busy: ($busy | num), lout: ($lout | num),
     lcost: ($lcost | num), id: (if $lid == "" then null else $lid end)};
    if .held == null then .held = $line | .bad = ($resume == "1" and $line != "")
    else .held as $h | row($h) | .held = $line end)
  | .off = ($start | num) + (.held // "0" | num)
  | . as $t
  | if $t.bad then "!" else
    $j
    # --- per-session baseline so output + cost reset on /clear (and /compact) ---
    | (.context_window.remaining_percentage) as $pct
    # remaining_percentage only RISES on /clear or /compact -> treat as a reset.
    | ($sid != "" and ($has_state == "" or
        ($pct != null and ($prev_pct | num) != null and $pct - ($prev_pct | num) > 2))) as $cleared
    # a base stored with per-row totals shrinks as much as its total did; with
    # no stored total, restart at the current one
    | def base($b; $old; $new):
        if $cleared then $new // 0
        else ($b | num // 0) as $b
          | if $migrate == "" or $b == 0 then $b
            elif ($old | num // 0) > 0 then $b * ($new // 0) / ($old | num)
            else $new // 0 end
        end;
      base($out_base; $old_out; $t.out) as $ob
    | base($cost_base; $old_cost; $t.cost) as $cb
    | (if $t.in == null then "" else $t.in | fmtk end) as $tok
    | (if $t.out == null then "" else [$t.out - $ob, 0] | max | fmtk end) as $outs
    | (if $t.cost == null then "" else fix([$t.cost - $cb, 0] | max; 100) end) as $costs
    | "\($pct // $prev_pct)|\($ob)|\($cb)",
      "\($t.off)|\($t.in)|\($t.out)|\($t.cost)|\($t.busy)|\($t.lout)|\($t.lcost)",
      ($t.id // ""),
      (
  # is this item chosen?
  def on($k): $items | contains(" " + $k + " ");
  # ANSI helpers
  def c(n): "[" + n + "m";       # ESC[ … m
  def R: c("0");                       # reset
  def col(n; s): c(n) + s + R;
  def bar: col("90"; "| ");
  # color of a percentage that is left: green >50, yellow 20-50, red 20 or less
  def level: if . > 50 then "32" elif . > 20 then "33" else "31" end;
  # percent of a plan limit still left, rounded down so it never says too much;
  # null when stdin lacks it, or its window has already reset
  def left($w):
    [ .rate_limits[$w]? | objects
      | select((.resets_at | type) != "number" or .resets_at > now)
      | .used_percentage | numbers | 100 - . | floor | if . < 0 then 0 elif . > 100 then 100 else . end ] | first;
  # visible width. ponytail: counts codepoints, so wide (CJK) names measure short
  def vis: gsub("\u001b\\[[0-9;]*m"; "") | length;
  def plain: map((if .b then bar else "" end) + .s) | join("  ");
  # spread a row over $max columns: gaps differ by at most 1, "|" sits mid-gap
  def justify($max):
    . as $r | (length - 1) as $n
    | if $n == 0 then .[0].s else
        ($max - (map(.s | vis) | add)) as $space
        # leftover columns go to "|" gaps first, so they never get too narrow
        | ([range(1; $n + 1) | select($r[.].b)] + [range(1; $n + 1) | select($r[.].b | not)])[0:$space % $n] as $wide
        | reduce range(1; $n + 1) as $i ($r[0].s;
            (($space / $n | floor) + (if any($wide[]; . == $i) then 1 else 0 end)) as $g
            | (($g - 1) / 2 | floor) as $right
            | . + (if $r[$i].b then " " * ($g - 1 - $right) + col("90"; "|") + " " * $right else " " * $g end)
                + $r[$i].s)
      end;
  # wrapped rows share their "|" columns. A cell is what sits between two "|"
  def cells: reduce .[] as $g ([]; if length == 0 or $g.b then . + [$g.s] else .[-1] += "  " + $g.s end);
  def cellw: reduce .[] as $g ([]; if length == 0 or $g.b then . + [$g.w] else .[-1] += 2 + $g.w end);
  # those columns, midway between the leftmost and rightmost that fit every row;
  # null if the rows cannot share any
  def pipes($width):
    (map(cellw | select(length > 1))) as $w
    | (($w | map(length) | max // 1) - 1) as $n
    | [range($n) as $k | [$w[] | select(length > $k + 1) | .[$k]] | max] as $m
    | [range($n) as $k | ($m[0:$k + 1] | add) + 4 * $k + 2] as $lo
    | (reduce range($n - 1; -1; -1) as $k ([]; . as $hi
        | [([$w[] | select(length == $k + 2) | $width - .[-1] - 2]
            + (if $k < $n - 1 then [$hi[0] - $m[$k + 1] - 4] else [] end) | min)] + $hi)) as $hi
    | if any(range($n); $lo[.] > $hi[.]) then null
      else [range($n) | ($lo[.] + $hi[.]) / 2 | floor] end;
  # a wrapped row on those columns: cells left-aligned, the last one flush right
  def align($p; $max):
    cells as $c
    | if ($c | length) == 1 then justify($max) else
        reduce range(1; $c | length) as $i ($c[0];
          . + " " * ($p[$i - 1] - vis) + col("90"; "|") + " "
          | . + (if $i == ($c | length) - 1 then " " * ($max - vis - ($c[$i] | vis)) else "" end) + $c[$i])
      end;
  # greedy rows of at most $cap segments
  def wrap($width; $cap):
    reduce .[] as $g ([];
      if length > 0 and (.[-1] | length) < $cap and (.[-1] + [$g] | cellw | add + 4 * (length - 1)) <= $width
         and ((.[-1] += [$g]) | pipes($width)) != null then .[-1] += [$g]
      else . + [[$g]] end);
  # truncate to ~20 chars: tclip keeps the tail (…leaf), hclip keeps the head (head…)
  def tclip($s): if ($s | length) > 20 then "…" + $s[($s | length) - 19:] else $s end;
  def hclip($s): if ($s | length) > 20 then $s[0:19] + "…" else $s end;
  ((.workspace.current_dir // .cwd // "") | sub("^" + $home; "~")) as $dir
  | (.workspace.repo | if . then .owner + "/" + .name else $dir end) as $repo
  | (.model.display_name // "") as $model
  | (.effort.level // "") as $effort
  | (((.model.id // "") + " " + $model | ascii_downcase) as $m
     | if   ($m | test("fable|mythos")) then $icon.fable
       elif ($m | test("opus"))         then $icon.opus
       elif ($m | test("sonnet"))       then $icon.sonnet
       elif ($m | test("haiku"))        then $icon.haiku
       else $icon.other end) as $mi
  # linked worktree, absent in the main checkout: its folder name, read off .git.
  # stdin carries the internal git name (can be a UUID), only used if .git gave nothing.
  # Icon only when the branch or dir already prints that name.
  | (if $wtname != "" then $wtname else .workspace.git_worktree // "" end) as $wtn
  | (if $wtn == "" or (on("worktree") | not) then ""
     elif (on("branch") and hclip($wtn) == hclip($branch))
          or (on("repo") and $wtn == ($repo | split("/") | last)) then col("35"; $icon.wt)
     else col("35"; $icon.wt + " " + hclip($wtn)) end) as $wt
  | (.context_window.remaining_percentage // null) as $ctx
  | (if $ctx == null then null else $ctx | level end) as $cc
  | (if $ctx == null then "" else col($cc; "◔ " + (($ctx | floor) | tostring) + "%") end) as $ctxs
  | ([ ["quota5h", "5h", left("five_hour")], ["quota7d", "7d", left("seven_day")] ]
     | map(. as [$item, $label, $n] | select($n != null and on($item))
           | col("90"; $label) + " " + col($n | level; "\($n)%"))
     | join(" ")) as $quota
  # duck mood follows the ctx color; all frames 8 columns wide
  | (if $cc == "31" then ["<(O )__!", ">(O )__!", "<(O )__!", ">(O )__!"]   # panic
     elif $cc == "33" then [">(- )___", ">(- )___", ">(o )___", ">(- )__~"] # sleepy
     else [">(o )___", ">(o )__~", ">(- )___", "<(o )___"] end) as $duck
  # the other animations have no moods; \u0027 is an apostrophe
  | { duck: $duck,
      cat:    ["=^.^=~", "=^.^=-", "=^-^=~", "=^o^=-"],
      crab:   ["V(o.o)V", "v(o.o)V", "V(o.o)v", "V(-.-)V"],
      bat:    ["/\\o.o/\\", "--o.o--", "\\/o.o\\/", "--o.o--"],
      owl:    ["{o,o}", "{o,o}", "{-,-}", "{O,O}"],
      bunny:  ["(=\u0027.\u0027=)", "(=^.^=)", "(=\u0027.\u0027=)", "(=-.-=)"],
      fish:   ["><>~~~~~", "~~><>~~~", "~~~~><>~", "~~~~~><>"],
      pacman: ["C . . .", "-c. . .", "--C . .", "---c. ."] }[$anim] as $frames
  # s = segment, b = preceded by "| " (dropped when the segment starts a line)
  | [ {s: (if $branch == "" or (on("branch") | not) then "" else col("35;1"; $icon.branch + " " + hclip($branch)) end)},
      {s: $wt},
      # effort without the model says what it is
      {s: (if on("model") then
             if $model == "" then "" else col("36;1"; $mi + " " + $model)
               + (if $effort == "" or (on("effort") | not) then "" else " " + col("36"; $effort) end) end
           elif $effort == "" or (on("effort") | not) then ""
           else col("36"; $effort + " effort") end),
       b: true},
      # usage block, single-spaced: ctx remaining, input, output, cost
      {s: ([ (if on("context") then $ctxs else "" end),
             (if $tok == "" or (on("input") | not) then "" else col("94"; "↑" + $tok) end),
             (if $outs == "" or (on("output") | not) then "" else col("33"; "↓" + $outs) end),
             (if $costs == "" or (on("cost") | not) then "" else col("32;1"; "$" + $costs) end)
           ] | map(select(. != "")) | join(" ")),
       b: true},
      # plan limits, a group of their own
      {s: (if $quota == "" then "" else col("90"; $icon.limit) + " " + $quota end), b: true},
      {s: (if on("repo") then col("34;1"; $icon.repo + " " + tclip($repo)) else "" end), b: true},
      # frame off the clock. Working: 5/s, so a 1s tick still steps one frame
      # (5 mod 4) and event redraws step it too. Idle: one frame every 2s.
      {s: (if $frames == null then "" else
             col(if $cc == "31" then "31" else "33" end; $frames[(now * (if $t.busy == 1 then 5 else 0.5 end) | floor) % 4])
           end),
       b: true}
    ]
  | map(select(.s != ""))
  # everything hidden: no status line at all
  | if . == [] then empty else .[0].b = false
  # usable width; null = unknown, leave as one unpadded line
  | (if $cols | test("^[1-9][0-9]*$") then ($cols | tonumber) - 4 else null end) as $max
  | if $max == null then plain
    elif (plain | vis) <= $max then justify($max)
    # a full row can pin columns the rest cannot use, so try every row size and keep
    # the fewest rows, then the fullest (not always the fewest possible)
    else map(.w = (.s | vis)) | . as $segs | [range(length; 0; -1) as $cap | $segs | wrap($max; $cap)] | min_by(length)
         | pipes($max) as $p | map(align($p; $max)) | join("\n")
    end
    end
      ),
      # marks the end: $(...) would eat the empty lines before an empty status
      "." end
'

# $1 = byte offset the lines on stdin start at. Only call it in a subshell.
render() {
  exec jq -nrR --arg items "$items" --arg anim "$anim" --argjson j "$input" --arg home "$HOME" --arg branch "$branch" --arg wtname "$wtname" --arg cols "${COLUMNS:-}" \
    --arg sid "$sid" --arg has_state "$has_state" --arg prev_pct "$prev_pct" \
    --arg out_base "$out_base" --arg cost_base "$cost_base" \
    --arg start "$1" --arg resume "$resume" \
    --arg in "$s_in" --arg out "$s_out" --arg cost "$s_cost" --arg busy "$busy" \
    --arg lout "$lout" --arg lcost "$lcost" --arg lid "$lid" \
    --arg migrate "$migrate" --arg old_out "$old_out" --arg old_cost "$old_cost" "$prog" 2>/dev/null
}

# The transcript's complete lines from byte $1 on, then their size in bytes; a
# half-written last line is dropped. Counted here because jq -R mangles
# multi-byte text at its buffer edges, which would skew the offset.
complete() {
  # (BSD tail streams byte by byte, so a whole file goes through cat)
  { if [ "$1" -gt 1 ]; then tail -c "+$1" "$file"; else cat "$file"; fi; echo; } 2>/dev/null |
    LC_ALL=C awk 'NR > 1 { print p; n += length(p) + 1 } { p = $0 } END { printf "%d\n", n }'
}

# ponytail: the first pass over a transcript is one read; if one ever outlasts
# the refresh interval it is killed and retried, so chunk it then.
resume=""
if [ -z "$read_new" ]; then
  res=$(render "${off:-0}" </dev/null)
else
  if [ "$off" -gt 0 ]; then
    # start one byte early: it must be the newline that ended our last line.
    # ponytail: that is how an in-place rewrite is noticed (Claude Code only
    # appends); one that keeps a newline exactly there goes unseen.
    resume=1
    res=$(complete "$off" | render "$((off - 1))")
  fi
  if [ "$off" -eq 0 ] || [ "$res" = "!" ]; then
    resume="" s_in="" s_out="" s_cost="" busy="" lout="" lcost="" lid=""
    res=$(complete 1 | render 0)
  fi
fi
[ -n "$res" ] || exit 0

new1=${res%%"$nl"*}; res=${res#*"$nl"}
new2=${res%%"$nl"*}; res=${res#*"$nl"}
new4=${res%%"$nl"*}; res=${res#*"$nl"}
res=${res%.}; res=${res%"$nl"}
[ -z "$res" ] || printf '%s\n' "$res"

# --- save state: only when it changed, via temp file + mv ---
if [ -n "$state" ]; then
  if [ -n "$ino" ]; then
    # jq prints null for "nothing yet"; store it empty
    new2="$ino|$size|$new2"
    while :; do case $new2 in *null*) new2=${new2%%null*}${new2#*null} ;; *) break ;; esac; done
  else
    # keep what we had: its format says whether it still needs migrating
    new2=$line2 new4=$lid transcript=$spath
  fi
  case $new1 in null\|*) new1=${new1#null} ;; esac
  if [ "$new1" != "$line1" ] || [ "$new2" != "$line2" ] || [ "$new4" != "$lid" ] || [ "$transcript" != "$spath" ]; then
    { printf '%s\n%s\n%s\n%s\n' "$new1" "$new2" "$transcript" "$new4" > "$state.$$" && mv -f "$state.$$" "$state"; } 2>/dev/null || rm -f "$state.$$" 2>/dev/null
  fi
fi

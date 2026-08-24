#!/bin/sh
# Claude Code status line — mirrors Powerlevel10k lean prompt style
# Shows: branch  |  model  ctx%  input  output  $cost  |  repo
#
# Install: drop this anywhere, chmod +x, then in ~/.claude/settings.json:
#   "statusLine": { "type": "command", "command": "sh /path/to/statusline.sh" }
# Requires: jq, awk (POSIX sh otherwise).
#
# /clear keeps the SAME session_id + transcript file and does NOT reset
# cost.total_cost_usd, and the transcript retains every prior usage row. So a
# naive output-sum and the piped cost both carry across /clear. We snapshot a
# per-session baseline and subtract it, resetting output+cost whenever the
# context window frees up — i.e. on /clear or /compact, the only times
# remaining_percentage rises (normal turns only ever consume context).

input=$(cat)

sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
pct=$(printf '%s' "$input" | jq -r '.context_window.remaining_percentage // empty')
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty')

# Raw token counts + cost from the transcript JSONL. Cost is computed here
# because Claude Code's piped total_cost_usd misprices claude-fable-5
# (bills it at Opus rates). Rates are $/MTok input,output; cache read 0.1x
# input, cache write 1.25x (5m TTL) / 2x (1h TTL).
in_raw=""
out_raw=""
cost_raw=""
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  in_raw=$(jq -rs '[.[] | select(.message.usage)] | last | .message.usage
            | (.input_tokens + .cache_read_input_tokens + .cache_creation_input_tokens) // empty' "$transcript" 2>/dev/null)
  out_raw=$(jq -rs '[.[] | select(.message.usage) | .message.usage.output_tokens] | add // empty' "$transcript" 2>/dev/null)
  cost_raw=$(jq -rs '
    def rates(m):
      if   (m | test("fable|mythos")) then [10, 50]
      elif (m | test("opus"))         then [5, 25]
      elif (m | test("sonnet"))       then [3, 15]
      elif (m | test("haiku"))        then [1, 5]
      else [10, 50] end;
    [ .[] | select(.message.usage) | .message
      | rates(.model // "") as [$in, $out]
      | .usage
      | ((.input_tokens // 0) * $in
         + (.output_tokens // 0) * $out
         + (.cache_read_input_tokens // 0) * $in * 0.1
         + (if .cache_creation then
              (.cache_creation.ephemeral_5m_input_tokens // 0) * $in * 1.25
              + (.cache_creation.ephemeral_1h_input_tokens // 0) * $in * 2
            else (.cache_creation_input_tokens // 0) * $in * 1.25 end)
        ) / 1e6
    ] | add // empty' "$transcript" 2>/dev/null)
fi

# --- per-session baseline so output + cost reset on /clear (and /compact) ---
out_base=0
cost_base=0
if [ -n "$sid" ]; then
  state_dir="${TMPDIR:-/tmp}/cc-statusline"
  mkdir -p "$state_dir" 2>/dev/null
  state="$state_dir/$sid"
  prev_pct=""
  if [ -f "$state" ]; then
    IFS='|' read -r prev_pct out_base cost_base < "$state"
  fi
  : "${out_base:=0}"
  : "${cost_base:=0}"
  # remaining_percentage only RISES on /clear or /compact -> treat as a reset.
  cleared=0
  if [ ! -f "$state" ]; then
    cleared=1
  elif [ -n "$pct" ] && [ -n "$prev_pct" ]; then
    cleared=$(awk -v c="$pct" -v p="$prev_pct" 'BEGIN{print (c - p > 2) ? 1 : 0}')
  fi
  if [ "$cleared" = "1" ]; then
    out_base=${out_raw:-0}
    cost_base=${cost_raw:-0}
  fi
  printf '%s|%s|%s\n' "${pct:-$prev_pct}" "$out_base" "$cost_base" > "$state"
fi

# --- git branch of the current dir ---
cwd=$(printf '%s' "$input" | jq -r '.workspace.current_dir // .cwd // empty')
branch=""
[ -n "$cwd" ] && branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)

# --- apply baselines + format ---
fmtk() { awk -v v="$1" 'BEGIN{ if (v=="") exit 1; printf "%.1fk", v/1000 }'; }

tok=""
out=""
cost=""
[ -n "$in_raw" ] && tok=$(fmtk "$in_raw")
if [ -n "$out_raw" ]; then
  out_net=$(awk -v r="$out_raw" -v b="$out_base" 'BEGIN{n=r-b; if(n<0)n=0; print n}')
  out=$(fmtk "$out_net")
fi
if [ -n "$cost_raw" ]; then
  cost=$(awk -v r="$cost_raw" -v b="$cost_base" 'BEGIN{n=r-b; if(n<0)n=0; printf "%.2f", n}')
fi

# Render: dir/repo/model/ctx from the piped JSON, tokens + cost pre-computed.
printf '%s' "$input" | jq -r --arg home "$HOME" --arg tok "$tok" --arg out "$out" --arg cost "$cost" --arg branch "$branch" '
  # ANSI helpers
  def c(n): "[" + n + "m";       # ESC[ … m
  def R: c("0");                       # reset
  def col(n; s): c(n) + s + R;
  # truncate to ~20 chars: tclip keeps the tail (…leaf), hclip keeps the head (head…)
  def tclip($s): if ($s | length) > 20 then "…" + $s[($s | length) - 19:] else $s end;
  def hclip($s): if ($s | length) > 20 then $s[0:19] + "…" else $s end;
  ((.workspace.current_dir // .cwd // "") | sub("^" + $home; "~")) as $dir
  | (.workspace.repo | if . then .owner + "/" + .name else $dir end) as $repo
  | (.model.display_name // "") as $model
  | (.context_window.remaining_percentage // null) as $ctx
  # ctx color: green >50, yellow 20-50, red <20
  | (if $ctx == null then "" else
       (if $ctx > 50 then "32" elif $ctx > 20 then "33" else "31" end) as $cc
       | col($cc; "ctx:" + (($ctx | floor) | tostring) + "%") end) as $ctxs
  | [ (if $branch == "" then "" else col("35;1"; hclip($branch)) end),
      (if $model == "" then "" else (if $branch == "" then "" else col("90"; "| ") end) + col("36;1"; $model) end),
      $ctxs,
      (if $tok == "" then "" else col("33"; "input:" + $tok) end),
      (if $out == "" then "" else col("33"; "output:" + $out) end),
      (if $cost == "" then "" else col("32;1"; "$" + $cost) end),
      col("90"; "| ") + col("34;1"; tclip($repo))
    ]
  | map(select(. != "")) | join("  ")
'

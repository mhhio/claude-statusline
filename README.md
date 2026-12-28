# claude-statusline

A single-file status line for [Claude Code](https://claude.com/claude-code), styled after the Powerlevel10k lean prompt.

![json-flag, worktree export-cli  | Opus 5 high  | 73% ↑53.1k ↓12.4k $1.87  | …o/claude-statusline  | >(o )___](statusline-icons.svg)

```
⌥ main  ❐ fix-quotes  | ◆ Opus 5 high  | ◔ 73% ↑53.1k ↓12.4k $1.87  | ⌂ …o/claude-statusline  | >(o )___
```

Each section has a small hint icon. The branch, worktree, folder and model icons need a [Nerd Font](https://www.nerdfonts.com) (U+E0A0, U+F1BB tree, U+F07B, and the model icons below); GitHub has no such font, so `⌥`, `❐`, `⌂` and `◆` (Opus) stand in for them in the sample above. To change them, edit the `$icon` table in `statusline.sh`.

The model icon follows the family, matched on the model id and name in any case:

| model          | icon                      |
|----------------|---------------------------|
| Opus           | U+F219 gem                |
| Sonnet         | U+F001 music note         |
| Haiku          | U+F0E7 lightning bolt     |
| Fable / Mythos | U+F0D0 magic wand         |
| any other      | `✦` (no Nerd Font needed) |

- **branch** — git branch of the current dir (magenta)
- **worktree** — linked git worktree folder name, or only the icon when the branch or dir already shows that name; hidden in the main checkout and in submodules. It follows Claude Code's current directory: `cd`-ing into a worktree inside one command does not move the session there
- **model** — active model display name (cyan)
- **effort** — reasoning effort, next to the model; hidden if the model has none
- **ctx%** — remaining context window, green >50 / yellow 20–50 / red <20
- **↑input** — tokens in the last request (prompt + cache read + cache write), bright blue
- **↓output** — output tokens generated *this* session segment, each API message counted once, yellow
- **$cost** — cost of this segment, computed from the transcript
- **repo** — `owner/name`, or the path when not in a repo
- **duck** — a small `>(o )___` that paddles, blinks and quacks (yellow), faster while Claude is working; sleepy `>(- )___` when ctx is 20–50, panicking red `<(O )__!` at 20 or below

A `|` separates model + effort, the usage block, the repo and the duck.

The line fills the terminal width (`$COLUMNS` minus a 4-column margin), spreading the segments evenly. When the terminal is too narrow it wraps onto more lines between segments, never inside one.

## Install

Requires `jq`, `awk`, `ls` and `tail`, plus a Nerd Font in your terminal for most of the icons. POSIX `sh` otherwise — no bash, no node.

```sh
curl -o ~/.claude/statusline.sh https://raw.githubusercontent.com/mhhio/claude-statusline/main/statusline.sh
chmod +x ~/.claude/statusline.sh
```

Then add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "sh ~/.claude/statusline.sh",
    "refreshInterval": 1
  }
}
```

`refreshInterval` is in seconds (minimum 1). Without it the duck only moves when Claude Code redraws the line on an event.

**Duck speed.** Idle: one frame every 2 seconds. Working: the frame follows the clock at 5 per second, but you only see it when the line is redrawn: once per refresh tick, plus on Claude Code's own events. Claude Code's input has no busy field, so "working" is read from the latest transcript messages; a session killed mid-turn looks busy until the next prompt.

## CPU use

The line redraws every second in every open session, so a run is kept cheap: usually one `ls` and one `jq`. The transcript is read incrementally, so the cost per run does not grow with its size. Running totals and the read position live in the per-session state file under `$TMPDIR/cc-statusline/`; delete it to force a recount (this also restarts ↓output and $cost from zero).

`sh test.sh` runs the self-check.

## Why the numbers differ from `/cost`

Two deliberate deviations:

**Output and cost reset on `/clear`.** `/clear` keeps the same `session_id` and transcript file, so Claude Code's piped `total_cost_usd` and any naive sum over the transcript both carry across it. This script snapshots a per-session baseline (under `$TMPDIR/cc-statusline/`) and subtracts it, re-baselining whenever the remaining context *rises* — which only happens on `/clear` or `/compact`, since normal turns only consume context.

**Cost is computed locally**, from the usage rows in the transcript. One API message is written as several rows that repeat its usage, so each message is counted once (by its last row). Claude Code's `total_cost_usd` misprices `claude-fable-5` (bills it at Opus rates). Rates live in the `rates()` jq function inside the script — edit them there if pricing moves:

| model  | input $/MTok | output $/MTok |
|--------|--------------|---------------|
| fable  | 10           | 50            |
| opus   | 5            | 25            |
| sonnet | 3            | 15            |
| haiku  | 1            | 5             |

Cache reads bill at 0.1× input; cache writes at 1.25× (5m TTL) or 2× (1h TTL).

Cost is therefore an estimate, not a bill. Trust `/cost` for the real number.

## License

MIT

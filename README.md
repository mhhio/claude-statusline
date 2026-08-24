# claude-statusline

A single-file status line for [Claude Code](https://claude.com/claude-code), styled after the Powerlevel10k lean prompt.

![main | Opus 5  ctx:73%  input:53.1k  output:12.4k  $1.87  | mhhio/claude-statusline](screenshot.svg)

- **branch** — git branch of the current dir (magenta)
- **model** — active model display name (cyan)
- **ctx%** — remaining context window, green >50 / yellow 20–50 / red <20
- **input** — tokens in the last request (prompt + cache read + cache write)
- **output** — output tokens generated *this* session segment
- **$cost** — cost of this segment, computed from the transcript
- **repo** — `owner/name`, or the path when not in a repo

## Install

Requires `jq` and `awk`. POSIX `sh` otherwise — no bash, no node.

```sh
curl -o ~/.claude/statusline.sh https://raw.githubusercontent.com/mhhio/claude-statusline/main/statusline.sh
chmod +x ~/.claude/statusline.sh
```

Then add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "sh ~/.claude/statusline.sh"
  }
}
```

## Why the numbers differ from `/cost`

Two deliberate deviations:

**Output and cost reset on `/clear`.** `/clear` keeps the same `session_id` and transcript file, so Claude Code's piped `total_cost_usd` and any naive sum over the transcript both carry across it. This script snapshots a per-session baseline (under `$TMPDIR/cc-statusline/`) and subtracts it, re-baselining whenever the remaining context *rises* — which only happens on `/clear` or `/compact`, since normal turns only consume context.

**Cost is computed locally.** Claude Code's `total_cost_usd` misprices `claude-fable-5` (bills it at Opus rates). Rates live in the `rates()` jq function near the top — edit them there if pricing moves:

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

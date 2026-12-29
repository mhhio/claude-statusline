<h1 align="center"><img src="duck-logo.svg" alt="duck-statusline" width="600"></h1>

<p align="center">A duck-powered status line for <a href="https://claude.com/claude-code">Claude Code</a>, styled after the Powerlevel10k lean prompt.</p>

![json-flag, worktree export-cli  | Opus 5 high  | 73% ↑53.1k ↓12.4k $1.87  | 5h 82% 7d 64%  | …hio/duck-statusline  | >(o )___](statusline-quota-preview.svg)

```
⌥ main  ❐ fix | ◆ Opus 5 high | ◔ 73% ↑53.1k ↓12.4k $1.87 | ⊙ 5h 82% 7d 64% | ⌂ me/app | >(o )___
```

Each section has a small hint icon. The branch, worktree, folder, gauge and model icons need a [Nerd Font](https://www.nerdfonts.com) (U+E0A0, U+F1BB tree, U+F07B, U+F0E4 gauge, and the model icons below); GitHub has no such font, so `⌥`, `❐`, `⊙`, `⌂` and `◆` (Opus) stand in for them in the sample above. To change them, edit the `$icon` table in `statusline.sh` (with the plugin, `setup` overwrites edits to the installed copy).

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
- **ctx%** — remaining context window, green >50 / yellow 20–50 / red at 20 or less
- **↑input** — tokens in the last request (prompt + cache read + cache write), bright blue
- **↓output** — output tokens generated *this* session segment, each API message counted once, yellow
- **$cost** — cost of this segment, computed from the transcript
- **5h / 7d** — how much of your 5-hour and weekly usage limit is *left*, in percent, rounded down, in the same green / yellow / red as ctx%. Only on Claude subscription plans (Pro, Max and similar), and only after Claude's first answer in a session; each one is hidden when Claude Code does not send it or its window has reset
- **repo** — `owner/name`, or the path when not in a repo
- **duck** — a small `>(o )___` that paddles, blinks and quacks (yellow), faster while Claude is working (one of [several animations](#choose-what-it-shows)); sleepy `>(- )___` when ctx is 20–50, panicking red `<(O )__!` at 20 or below

A `|` separates model + effort, the usage block, the plan limits, the repo and the duck.

The line fills the terminal width (`$COLUMNS` minus a 4-column margin), spreading the segments evenly. When the terminal is too narrow it wraps onto more lines between segments, never inside one.

## Choose what it shows

`/duck-statusline:setup` asks what you want: everything with the duck in one click, or pick items and an animation yourself, with a short explanation of each. Run it again at any time to change your mind; it first says what is on now. Changing choices does not touch `settings.json`, and they survive plugin updates.

| item       | shows |
|------------|-------|
| `branch`   | the git branch |
| `worktree` | the linked git worktree, if you are in one |
| `model`    | which Claude is answering |
| `effort`   | how hard it thinks |
| `context`  | how much Claude can still remember in this chat |
| `input`    | tokens read for the latest reply |
| `output`   | tokens written since the last `/clear` or `/compact` |
| `cost`     | estimated price of this chat at API rates (not what a subscription is charged) |
| `quota5h`  | 5-hour usage limit left (subscription plans only) |
| `quota7d`  | weekly usage limit left (subscription plans only) |
| `repo`     | repository or folder |

| animation | frames |
|-----------|--------|
| `duck`    | `>(o )___` `>(o )__~` `>(- )___` `<(o )___` |
| `cat`     | `=^.^=~` `=^.^=-` `=^-^=~` `=^o^=-` |
| `crab`    | `V(o.o)V` `v(o.o)V` `V(o.o)v` `V(-.-)V` |
| `bat`     | `/\o.o/\` `--o.o--` `\/o.o\/` `--o.o--` |
| `owl`     | `{o,o}` `{o,o}` `{-,-}` `{O,O}` |
| `bunny`   | `(='.'=)` `(=^.^=)` `(='.'=)` `(=-.-=)` |
| `fish`    | `><>~~~~~` `~~><>~~~` `~~~~><>~` `~~~~~><>` |
| `pacman`  | `C . . .` `-c. . .` `--C . .` `---c. .` |
| `none`    | no animation |

Every animation turns red when context is at 20% or less and moves faster while Claude works; only the duck also changes its face.

### By hand

The choices are in `duck-statusline.conf`, in the same folder as the `statusline.sh` that runs: `~/.claude/duck-statusline/` with the plugin, next to your copy if you installed manually. No file means everything with the duck.

```
items=branch model context cost
animation=cat
```

- Lower case, no spaces around `=`, names separated by spaces (not commas).
- No `items=` line shows every item, including ones added by later versions. An empty `items=` shows only the animation.
- Unknown words are ignored; a line with nothing usable counts as missing. Only the first 20 lines are read, and lines of 500 characters or more are skipped.

With the plugin, the same choices can be saved by its script, `scripts/setup.sh --items "model cost" --animation cat` (`--items all` for everything); `--show` lists the choices and `--preview` prints a sample of each animation.

## Install

duck-statusline needs [`jq`](https://jqlang.org/) (macOS: `brew install jq`) and a [Nerd Font](https://www.nerdfonts.com) in your terminal for most of the icons, plus `awk`, `ls` and `tail`. POSIX `sh` otherwise — no bash, no node.

### As a plugin

Inside Claude Code:

```
/plugin marketplace add mhhio/duck-statusline
/plugin install duck-statusline@mhhio
/duck-statusline:setup
```

If `/duck-statusline:setup` is not found yet, run `/reload-plugins` first. (On Claude Code 2.1.275 or later, `/plugin install duck-statusline --marketplace mhhio/duck-statusline` does the first two steps in one.)

Installing alone changes nothing: a plugin cannot set the status line, so `setup` does it when you run it. It copies `statusline.sh` to `~/.claude/duck-statusline/`, backs up `settings.json`, saves your choices next to that copy, and sets `statusLine` with a 1-second refresh; no other setting changes. If you already have a different status line, it shows it and asks before replacing it. `CLAUDE_CONFIG_DIR` is respected.

**After a plugin update, run `/duck-statusline:setup` again** to refresh the copy:

```
/plugin marketplace update mhhio
/plugin update duck-statusline@mhhio
/reload-plugins
/duck-statusline:setup
```

**Run `/duck-statusline:uninstall` before you remove the plugin.** It restores your previous status line and deletes the copy and your choices. Removing the plugin first leaves both in place.

```
/duck-statusline:uninstall
/plugin uninstall duck-statusline@mhhio
```

### Manually

```sh
curl -o ~/.claude/statusline.sh https://raw.githubusercontent.com/mhhio/duck-statusline/main/statusline.sh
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

`sh test.sh` runs the status line self-check, `sh test-setup.sh` the setup and uninstall one.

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

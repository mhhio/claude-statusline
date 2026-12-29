<h1 align="center"><img src="duck-logo.svg" alt="duck-statusline" width="600"></h1>

<p align="center">An animated duck status line for <a href="https://claude.com/claude-code">Claude Code</a>. The status line sits under the input box.</p>

![json-flag, worktree export-cli  | Opus 5 high  | 73% ↑53.1k ↓12.4k $1.87  | 5h 82% 7d 64%  | …hio/duck-statusline  | >(o )___](statusline-quota-preview.svg)

## Install

You need:

- [`jq`](https://jqlang.org/), a small tool that reads JSON. On macOS, run `brew install jq`.
- A [Nerd Font](https://www.nerdfonts.com), a font with extra icons, set in your terminal. Without it most icons show as empty boxes.

Then, inside Claude Code:

```
/plugin marketplace add mhhio/duck-statusline
/plugin install duck-statusline@mhhio
/duck-statusline:setup
```

If the last command is not found, run `/reload-plugins` and try again.

**You must run `setup`.** Installing alone changes nothing. Setup asks what to show. Then it backs up your settings and turns the status line on. In your settings, it changes only the `statusLine` setting. If you already have another status line, it asks before replacing it.

To update, run these commands.

```
/plugin marketplace update mhhio
/plugin update duck-statusline@mhhio
/reload-plugins
/duck-statusline:setup
```

To remove it, run `uninstall` first. This brings back your old status line and deletes your saved choices. If you remove the plugin first, the duck stays.

```
/duck-statusline:uninstall
/plugin uninstall duck-statusline@mhhio
```

<details>
<summary>Install by hand, without the plugin</summary>

```sh
curl -fsSL -o ~/.claude/statusline.sh https://raw.githubusercontent.com/mhhio/duck-statusline/main/statusline.sh
```

Put the `statusLine` part in `~/.claude/settings.json`. If the file does not exist, create it with exactly this text. It replaces any status line you have there.

```json
{
  "statusLine": {
    "type": "command",
    "command": "sh ~/.claude/statusline.sh",
    "refreshInterval": 1
  }
}
```

`refreshInterval` redraws the line every second, so the duck keeps moving.

</details>

## CPU use

Every open session redraws the line once a second. On an Apple M1 Pro, one redraw takes about 20 ms of processor time when idle and 30 ms while the chat grows (median of 200 runs). That is 2% to 3% of one core per session, so ten sessions use 20% to 30%.

A long chat does not make later runs slower, because they read only new text. The first run in a long chat takes longer, once.

## What it shows

| name | what you see |
|------|--------------|
| `branch` | your git branch |
| `worktree` | your git worktree, if you are in one. A worktree is a second copy of your project. If the branch or project already has the same name, only the icon shows |
| `model` | which Claude is answering |
| `effort` | how hard it thinks, if the model has this setting |
| `context` | how much of Claude's memory for this chat is left. It is green above 50%, yellow at 50% or less and red at 20% or less |
| `input` | ↑ text Claude read for its latest reply. It counts tokens, which are pieces of words |
| `output` | ↓ tokens Claude wrote. Starts again after `/clear` or `/compact` |
| `cost` | $ estimated price of the chat. Starts again after `/clear` or `/compact` |
| `quota5h` | how much of your 5-hour usage limit is left |
| `quota7d` | how much of your weekly usage limit is left |
| `repo` | the project name, or the folder |

Only subscription plans such as Pro and Max show the two limits. They appear after Claude's first answer. A limit hides once its time window has reset.

The duck at the end gets sleepy `>(- )___` when memory is at 50% or less, and panics `<(O )__!` in red at 20% or less. It moves faster while Claude works. On a narrow terminal the line wraps.

## Choose items and animation

Run `/duck-statusline:setup` again any time. Your choices stay after updates.

| animation | looks like |
|-----------|------------|
| `duck` | `>(o )___` |
| `cat` | `=^.^=~` |
| `crab` | `V(o.o)V` |
| `bat` | `/\o.o/\` |
| `owl` | `{o,o}` |
| `bunny` | `(='.'=)` |
| `fish` | `><>~~~~~` |
| `pacman` | `C . . .` |
| `none` | nothing |

All turn red and speed up like the duck, but only the duck changes its face.

### Edit the file yourself

Make a file named `duck-statusline.conf` next to `statusline.sh`. With the plugin, that folder is `~/.claude/duck-statusline/`. If you installed by hand, it is `~/.claude/`.

```
items=branch model context cost
animation=cat
```

- Use the names from the tables, in lower case, separated by spaces, not commas. No spaces around `=`.
- No file means everything, with the duck.
- No `items=` line means all items. An empty `items=` shows only the animation.
- Unknown words are ignored. If a line has only unknown words, it counts as missing.

## About the cost

The cost is an estimate, not a bill. It uses pay-as-you-go API prices. On a subscription plan you are not charged this amount. It can differ from `/cost` because the script has its own price list.

## For people who edit the script

- The `$icon` table in `statusline.sh` holds the icons. `setup` overwrites edits to the installed copy.
- The `rates()` function in the same file holds the prices. A model it does not know is priced like Fable, the most expensive one.
- The script saves its totals in `$TMPDIR/cc-statusline/`. Delete that folder to restart the output and cost totals from zero.
- Run `sh test.sh` and `sh test-setup.sh` to test.

## License

MIT

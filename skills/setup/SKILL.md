---
name: setup
description: Set up duck-statusline and choose what it shows and which animation it has (run it again after a plugin update)
disable-model-invocation: true
---

Guide the user in simple words. Below, `SETUP` means `sh "${CLAUDE_PLUGIN_ROOT}/scripts/setup.sh"`; run it with the Bash tool. Never edit `settings.json` or the conf file yourself; only the script changes them. If the script fails, show its message and stop, except where a step below says what to do.

Ask with the AskUserQuestion dialog. If it is not available, ask the same questions as plain text with numbered options, one step at a time, and wait for each answer.

## 1. Start

Run `test -f "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/duck-statusline/statusline.sh" && echo earlier || echo first` to see whether this was set up before.

Run `SETUP --show`. It prints what is on now, then one line per choice: `item|animation NAME on|off HINT`. Take names and hints only from this output. First tell the user in one or two lines what is on now.

Ask "How do you want to set up your status line?" (header "Setup") with these options. On a first setup, leave out "Keep" and "Change only the animation".

- **Everything with the duck (recommended)**: "Shows every item and the duck. One click and you are done."
- **Keep what is on now**: "Keeps your choices and only refreshes the status line after an update." Leave this option out when everything and the duck are already on.
- **Change only the animation**: "Keeps your items, picks another animation."
- **Choose myself**: "Pick the items and the animation step by step."

For everything: run `SETUP --items all --animation duck`. For keep: run `SETUP` with no options. Then go to step 5. For only the animation: skip step 2, and in step 4 leave out `--items` from both commands.

## 2. Items

Ask these four multi-select questions in one dialog. Each option is an item: label = its name (add " (on now)" if on), description = its hint. End each question with "Nothing is ticked yet: tick all you want to see, also what you want to keep. Unticked ones are hidden. For none of them, choose Other and type none." If anything else is typed, ask that question again.

| header | question | items |
|---|---|---|
| Where | Where you are: which code and folder should it name? | branch, worktree, repo |
| Claude | Which Claude: what about the one answering you? | model, effort, context |
| Usage | Usage: how much has been read, written and spent? | input, output, cost |
| Plan limits | Plan limits: how much of your subscription is left? | quota5h, quota7d |

## 3. Animation

Run `SETUP --preview`. Show only its "Animations:" part, in a code block, and say it is a made-up example.

Also say, once: every animation turns red when Claude's memory is low and moves faster while Claude works; plan limits appear only on subscription plans, after Claude's first answer; the small icons need a special font called a Nerd Font (nerdfonts.com); without it they look like empty boxes.

Ask "Which little animation should sit at the end of the line? To get one that is not listed, choose Other and type its name: ALL NAMES." (header "Animation"). Offer 4 options: the current one marked "(on now)", then `duck`, `cat` and `none`, skipping repeats and filling up from the list. Description = the hint. Take a typed name in lower case without spaces; if it is not in the list, say so and ask this question again.

## 4. Check and save

If no item is ticked (or, for only the animation, none is on) and the animation is `none`, say that nothing would be shown and ask again.

Run `SETUP --preview --items "TICKED NAMES" --animation NAME`, show the "Your status line" part as a made-up example, and ask "Save this?" (header "Save"):

- **Save (recommended)**: "Use this status line."
- **Change something**: "Go back and pick again."
- **Cancel**: "Leave everything as it is." Then run nothing more; on a first setup, say the status line was not installed.

On save run `SETUP --items "TICKED NAMES" --animation NAME`. If every item was ticked, use `--items all`; if none, `--items ""`.

## 5. Finish

Exit code 3 means another `statusLine` is already configured and nothing was saved. Show it and ask "You already have a different status line. Replace it with duck-statusline? Uninstalling duck-statusline later brings the old one back." (header "Replace"; options **Replace it**: "Use duck-statusline." and **Keep mine**: "Change nothing."). If the shown command already runs `duck-statusline/statusline.sh` with extra parts, say that replacing drops those parts. Only after "Replace it", run the same command again with `--replace` added.

After a successful run, show the "Your status line" part of `SETUP --preview` as a made-up example, and say that `/duck-statusline:setup` changes the choices at any time. If step 3 was skipped, add the three facts from it now.

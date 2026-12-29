---
name: setup
description: Set up duck-statusline as your status line (run it again after a plugin update)
disable-model-invocation: true
---

Run this with the Bash tool and show the user its output:

```sh
sh "${CLAUDE_PLUGIN_ROOT}/scripts/setup.sh"
```

Exit code 3 means a different `statusLine` is already configured and nothing was changed. Show it to the user and ask whether to replace it. Only if they say yes, run the same command with `--replace` added.

Never edit `settings.json` yourself; only the script changes it.

---
name: uninstall
description: Remove duck-statusline from your status line and restore the previous one (run before removing the plugin)
disable-model-invocation: true
---

Run this with the Bash tool and show the user its output:

```sh
sh "${CLAUDE_PLUGIN_ROOT}/scripts/uninstall.sh"
```

Never edit `settings.json` yourself; only the script changes it.

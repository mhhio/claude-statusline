#!/bin/sh
# duck-statusline uninstall: restore the previous statusLine (or remove ours) and delete the copy.
. "$(dirname "$0")/lib.sh"

if ours; then
  if [ -f "$saved" ]; then
    save_settings '.statusLine = $p[0]' --slurpfile p "$saved"
    echo "Restored your previous status line."
  else
    save_settings 'del(.statusLine)'
    echo "Removed the duck-statusline status line."
  fi
  rm -f "$script" "$saved"
else
  echo "The configured statusLine is not duck-statusline's, so settings.json was left unchanged."
  case $current in
    *duck-statusline/statusline.sh*) echo "It still uses $script, so that file was kept."; exit 0 ;;
  esac
  rm -f "$script"
fi
rmdir "$dir" 2>/dev/null || true

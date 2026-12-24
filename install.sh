#!/bin/zsh
# Builds Inkwell, puts it in your Applications folder and opens it. Run it again after
# changing the code to update your copy. Your study log is kept elsewhere and isn't touched.
set -euo pipefail
cd "${0:a:h}"

folder=/Applications
[[ -w $folder ]] || { folder="$HOME/Applications"; mkdir -p "$folder"; }
installed="$folder/Inkwell.app"

if [[ -e $installed ]]; then
  id=$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
  if [[ $id != local.inkwell.study-timer ]]; then
    echo "There's already a different app called Inkwell in $folder, so nothing was changed."
    exit 1
  fi
fi

./build.sh

# A running copy saves what you've studied so far, then quits.
running() { pgrep -U $UID -f "Inkwell.app/Contents/MacOS/Inkwell" }
if running >/dev/null; then
  running | xargs kill
  for _ in {1..50}; do running >/dev/null || break; sleep 0.1; done
  if running >/dev/null; then
    echo "Inkwell is still running. Quit it from its icon in the menu bar, then run this again."
    exit 1
  fi
fi

rm -rf "$installed"
ditto Inkwell.app "$installed"
open "$installed"
echo "Installed in $folder. Inkwell is open now, and its icon is in the menu bar."

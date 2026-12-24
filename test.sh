#!/bin/zsh
# Checks the timer, the log, the totals and the mini timer. Works with Apple's Command Line Tools alone.
cd "${0:a:h}" || exit 1
flags=()
developer=$(xcode-select -p)
if [[ $developer == */CommandLineTools ]]; then
  # Without Xcode, Swift needs to be told where the test library lives.
  frameworks=$developer/Library/Developer/Frameworks
  libraries=$developer/Library/Developer/usr/lib
  flags=(-Xswiftc -F -Xswiftc $frameworks
         -Xlinker -F -Xlinker $frameworks
         -Xlinker -rpath -Xlinker $frameworks
         -Xlinker -rpath -Xlinker $libraries)
fi
swift test $flags "$@"

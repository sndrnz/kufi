#!/usr/bin/env bash
# Checks a rendered cask with `brew style`. brew only applies the cask rules to casks
# inside a tap, so this copies it into a temporary local tap and removes that again.
#   packaging/check-cask.sh build/kufi.rb
set -euo pipefail

if [[ $# -ne 1 || ! -f $1 ]]; then
    echo "usage: $0 <rendered cask file>" >&2
    exit 64
fi

export HOMEBREW_NO_AUTO_UPDATE=1
TAP=kufi/cask-check

cleanup() {
    brew untrust --cask "$TAP/kufi" >/dev/null 2>&1 || true
    brew untap "$TAP" >/dev/null 2>&1 || true
}
cleanup
trap cleanup EXIT

brew tap-new --no-git "$TAP" >/dev/null
mkdir -p "$(brew --repo "$TAP")/Casks"
cp "$1" "$(brew --repo "$TAP")/Casks/kufi.rb"
brew trust --cask "$TAP/kufi" >/dev/null
brew style --cask "$TAP/kufi"

#!/usr/bin/env bash
# Renders the Homebrew cask from packaging/kufi.rb, for Casks/kufi.rb in sndrnz/homebrew-tap.
#   packaging/render-cask.sh <version> <sha256> > kufi.rb
set -euo pipefail
cd "$(dirname "$0")"

if [[ $# -ne 2 || ! $1 =~ ^[0-9]+(\.[0-9]+)*$ || ! $2 =~ ^[0-9a-f]{64}$ ]]; then
    echo "usage: $0 <version, e.g. 0.2.0> <sha256 of Kufi-<version>.zip>" >&2
    exit 64
fi

cat <<'EOF'
# Generated from https://github.com/sndrnz/kufi/blob/main/packaging/kufi.rb by the
# Kufi release workflow. Don't edit it here: the next release overwrites it.

EOF
# Drop the template's own header comment (top-level lines starting with "#").
sed -e '/^#/d' -e "s/@VERSION@/$1/" -e "s/@SHA256@/$2/" kufi.rb

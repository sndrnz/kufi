#!/usr/bin/env bash
# Prints the CHANGELOG.md section for one version, for the GitHub release notes:
#   ./scripts/release-notes.sh 0.2.0
# Fails if CHANGELOG.md has no "## 0.2.0" section or it has no list items. Uses the same
# format as the app (ReleaseNotes.parse in Sources/KufiCore/ReleaseNotes.swift).
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 1 ]]; then
    echo "usage: $0 VERSION" >&2
    exit 64
fi
version="${1#v}"

# Lines after "## <version>" up to the next "## " or "# " heading, without leading blank
# lines (the command substitution drops trailing ones).
notes="$(awk -v version="$version" '
    /^## / { heading = substr($0, 4); sub(/[ \t]+$/, "", heading); inside = (heading == version); next }
    /^# / { inside = 0; next }
    inside { print }
' CHANGELOG.md | sed -e '/./,$!d')"

if ! grep -qE '^[-*] ' <<< "$notes"; then
    echo "error: CHANGELOG.md has no notes for $version. Add a \"## $version\" section with at least one \"- \" item (rename \"## Unreleased\" before tagging)." >&2
    exit 1
fi

echo "## What's New"
echo
echo "$notes"

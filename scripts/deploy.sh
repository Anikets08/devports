#!/usr/bin/env bash
# Publishes site/ to https://devports.anikt.com
set -euo pipefail
cd "$(dirname "$0")/.."

# The .dmg isn't in git, so a fresh clone could otherwise publish broken downloads
DMG="$(awk '{print $2}' site/_redirects)"
[[ -f "site$DMG" ]] || { echo "Error: site$DMG is missing. Run scripts/release.sh first." >&2; exit 1; }
grep -q "$(basename "$DMG")" site/appcast.xml || { echo "Error: site/appcast.xml doesn't list $(basename "$DMG")." >&2; exit 1; }

npx -y wrangler deploy

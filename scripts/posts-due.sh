#!/usr/bin/env bash
# List the blog posts due to publish on a given day: front-matter `date` equal
# to that day and not a draft. Exits 0 if any are due, 1 if none.
#
# The scheduled-publish workflow runs this daily and triggers a Netlify
# production build only when it finds a post, so the site rebuilds on publish
# days and not otherwise.
#
# Post dates are date-only (the archetype writes "YYYY-MM-DD"), which Hugo
# reads as midnight UTC, so a post dated today is already past by the time the
# workflow runs. A date with a time-of-day is compared on its date part only.
#
# Usage: scripts/posts-due.sh [YYYY-MM-DD]   (default: today, UTC)
set -euo pipefail

day="${1:-$(date -u +%F)}"
if [[ ! "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "posts-due: expected a date as YYYY-MM-DD, got '$day'" >&2
  exit 2
fi

cd "$(dirname "$0")/.."

found=1
for post in content/blog/*.md; do
  [[ "$(basename "$post")" == _index.md ]] && continue
  # Read the first front-matter block only, so a "date:" in the body can't match.
  front=$(awk 'NR==1 && $0!="---" {exit} NR>1 && $0=="---" {exit} NR>1 {print}' "$post")
  date=$(sed -n 's/^date:[[:space:]]*["'\'']\{0,1\}\([0-9]\{4\}-[0-9][0-9]-[0-9][0-9]\).*/\1/p' <<<"$front" | head -1)
  [[ "$date" == "$day" ]] || continue
  grep -qE '^draft:[[:space:]]*true' <<<"$front" && continue
  echo "$post"
  found=0
done

exit "$found"

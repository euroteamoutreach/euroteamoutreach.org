#!/usr/bin/env bash
# List the blog posts that are due but not yet live: not a draft, front-matter
# `date` on or before today (UTC), and permalink missing from the production
# sitemap. Exits 0 if any are found, 1 if none, 2 on error (including a failed
# sitemap fetch, so a network problem fails the run instead of guessing).
#
# With --scheduled it lists instead the non-draft posts dated after today
# (exit 0 if any, 1 if none) and doesn't fetch the sitemap. The workflows use
# it to switch the Scheduled Publish schedule on and off.
#
# The scheduled-publish workflow runs this every few hours and triggers a
# Netlify production build only when it finds a post. Checking the live site,
# not the calendar, means each post builds once (later runs find it in the
# sitemap) and a late or dropped run is caught up by the next one.
#
# The sitemap, not the feed: the feed holds only the latest posts
# ([services.rss] limit in hugo.toml), so an older or backdated post would
# look missing from it forever. The sitemap lists every published page.
#
# Post dates are date-only (the archetype writes "YYYY-MM-DD"), which Hugo
# reads as midnight UTC. A date with a time-of-day is compared on its date
# part only. The permalink is /blog/<slug>/, the slug from front matter (the
# archetype always sets it), else the file name.
#
# Usage: scripts/posts-due.sh [--scheduled]
# Env:   SITEMAP_URL (default: production sitemap; file:// works for tests)
#        TODAY       (YYYY-MM-DD, default: today UTC; for tests)
set -euo pipefail

mode=due
case "${1:-}" in
  "") ;;
  --scheduled) mode=scheduled ;;
  *) echo "posts-due: unknown argument '$1'" >&2; exit 2 ;;
esac

base="https://euroteamoutreach.org"
sitemap_url="${SITEMAP_URL:-$base/sitemap.xml}"
today="${TODAY:-$(date -u +%F)}"
if [[ ! "$today" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "posts-due: expected TODAY as YYYY-MM-DD, got '$today'" >&2
  exit 2
fi

cd "$(dirname "$0")/.."

if [[ "$mode" == due ]]; then
  if ! sitemap=$(curl --fail --silent --show-error --location --max-time 30 "$sitemap_url"); then
    echo "posts-due: could not fetch $sitemap_url" >&2
    exit 2
  fi
  if ! grep -q '<loc>' <<<"$sitemap"; then
    echo "posts-due: $sitemap_url has no <loc> entries" >&2
    exit 2
  fi
fi

found=1
for post in content/blog/*.md; do
  [[ "$(basename "$post")" == _index.md ]] && continue
  # Read the first front-matter block only, so a "date:" in the body can't match.
  front=$(awk 'NR==1 && $0!="---" {exit} NR>1 && $0=="---" {exit} NR>1 {print}' "$post")
  grep -qE '^draft:[[:space:]]*true' <<<"$front" && continue
  date=$(sed -n 's/^date:[[:space:]]*["'\'']\{0,1\}\([0-9]\{4\}-[0-9][0-9]-[0-9][0-9]\).*/\1/p' <<<"$front" | head -1)
  [[ -n "$date" ]] || continue
  if [[ "$mode" == scheduled ]]; then
    [[ "$date" > "$today" ]] || continue
    echo "$post"
    found=0
    continue
  fi
  [[ ! "$date" > "$today" ]] || continue
  slug=$(sed -n 's/^slug:[[:space:]]*["'\'']\{0,1\}\([^"'\'']*\)["'\'']\{0,1\}[[:space:]]*$/\1/p' <<<"$front" | head -1)
  slug="${slug:-$(basename "$post" .md)}"
  grep -qF "<loc>$base/blog/$slug/</loc>" <<<"$sitemap" && continue
  echo "$post"
  found=0
done

exit "$found"

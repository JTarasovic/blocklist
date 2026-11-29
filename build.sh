#!/usr/bin/env bash
# Build an unbound include from every list in ./sources, minus ./allowlist.
#   ./build.sh OUTPUT
set -euo pipefail
export LC_ALL=C

out=$1
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

# don't publish a list that's empty, or much smaller than the last one
min_domains=100000
max_shrink_percent=20

grep -Ev '^\s*(#|$)' sources | while read -r url; do
  curl -fsSL --retry 3 "$url"
  echo
done |
  tr '[:upper:]' '[:lower:]' |
  sed 's/#.*//' |
  # hosts files: only the blocking entries, not localhost and friends
  awk 'NF == 1 { print $1 } NF == 2 && $1 == "0.0.0.0" { print $2 }' |
  grep -E '^([a-z0-9_-]+\.)+[a-z0-9-]+$' |
  grep -Ev '^[0-9.]+$' |
  # a blocked domain covers its subdomains: drop the ones already covered
  awk -F. '{ r = $NF; for (i = NF - 1; i > 0; i--) r = r "." $i; print r }' |
  sort -u |
  awk 'kept == "" || index($0, kept ".") != 1 { print; kept = $0 }' |
  awk -F. '{ r = $NF; for (i = NF - 1; i > 0; i--) r = r "." $i; print r }' |
  sort |
  sed 's/.*/local-zone: "&" always_nxdomain/' |
  grep --invert-match --file=allowlist >"$tmp"

new=$(wc -l <"$tmp")
if ((new < min_domains)); then
  echo "refusing to publish: only $new domains (minimum $min_domains)" >&2
  exit 1
fi
if [[ -s "$out" ]]; then
  old=$(wc -l <"$out")
  if ((new * 100 < old * (100 - max_shrink_percent))); then
    echo "refusing to publish: $old -> $new domains (more than ${max_shrink_percent}% smaller)" >&2
    exit 1
  fi
fi

mv "$tmp" "$out"
echo "$out: $new domains"

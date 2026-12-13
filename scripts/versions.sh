#!/usr/bin/env bash
# Prints the service versions pinned in compose.yaml, one per line: "<service> <tag> <image>".
#   --strict  fail unless every tag is an immutable release version X.Y.Z
#             (used before a product release and before every deploy)
set -euo pipefail
cd "$(dirname "$0")/.."

strict=false
if [ "${1:-}" = "--strict" ]; then
  strict=true
fi

found=0
bad=0
while read -r ref; do
  image="${ref%:*}"
  tag="${ref##*:}"
  service="${image##*/dem-}"
  echo "$service $tag $image"
  found=$((found + 1))
  if ! [[ "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    bad=$((bad + 1))
    if $strict; then
      echo "::error file=compose.yaml::$service is pinned to '$tag', not to a release version X.Y.Z" >&2
    fi
  fi
done < <(sed -nE 's/^[[:space:]]*image:[[:space:]]*(ghcr\.io\/[^[:space:]]+\/dem-[a-z]+:[^[:space:]]+).*/\1/p' compose.yaml)

if [ "$found" -eq 0 ]; then
  echo "No dem-* images found in compose.yaml" >&2
  exit 1
fi
if $strict && [ "$bad" -gt 0 ]; then
  exit 1
fi

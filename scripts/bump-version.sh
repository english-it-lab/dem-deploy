#!/usr/bin/env bash
# Pins a service to a released version in compose.yaml.
#   scripts/bump-version.sh <backend|frontend> <X.Y.Z>
set -euo pipefail
cd "$(dirname "$0")/.."

service="${1:-}"
version="${2:-}"

case "$service" in
  backend | frontend) ;;
  *)
    echo "Unknown service '$service', expected backend or frontend" >&2
    exit 2
    ;;
esac
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Version must look like X.Y.Z, got '$version'" >&2
  exit 2
fi

pattern="^([[:space:]]*image:[[:space:]]*ghcr\.io/[^/[:space:]]+/dem-${service}):[^[:space:]]+"
count=$(grep -cE "$pattern" compose.yaml || true)
if [ "$count" != 1 ]; then
  echo "Expected exactly one dem-$service image in compose.yaml, found $count" >&2
  exit 1
fi

sed -i -E "s#${pattern}#\1:${version}#" compose.yaml
grep -E "dem-${service}:" compose.yaml

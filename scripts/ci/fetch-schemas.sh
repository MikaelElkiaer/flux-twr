#!/bin/sh
# Fetches Kubernetes' OpenAPI schemas in the layout kubectl-validate --local-schemas expects.
# Via git, because kubectl-validate's own download uses the rate-limited GitHub API.
# Usage: fetch-schemas.sh <k8s-version> <out-dir>
set -eu

repo=$(mktemp -d)
git -c advice.detachedHead=false clone --quiet --depth 1 --filter=blob:none --sparse \
	--branch "v$1" https://github.com/kubernetes/kubernetes "$repo"
git -C "$repo" sparse-checkout set --no-cone /api/openapi-spec/v3/

# api__v1_openapi.json -> api/v1.json, apis__apps__v1_openapi.json -> apis/apps/v1.json
# Group indexes (apis__apps_openapi.json) have no version and must be left out.
for file in "$repo"/api/openapi-spec/v3/api__*_openapi.json "$repo"/api/openapi-spec/v3/apis__*__*_openapi.json; do
	path=$2/$(basename "$file" _openapi.json | sed 's|__|/|g').json
	mkdir -p "$(dirname "$path")"
	cp "$file" "$path"
done

#!/bin/sh
# Splits a render into CRDs (the schemas) and everything else (what gets validated).
# Usage: split-crds.sh <rendered.yaml> <out-dir>
set -eu

mkdir -p "$2/crds"
yq 'select(.kind == "CustomResourceDefinition")' "$1" >"$2/crds/crds.yaml"
yq 'select(.kind != "CustomResourceDefinition")' "$1" >"$2/resources.yaml"

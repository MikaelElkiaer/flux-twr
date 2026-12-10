#!/usr/bin/env bash
# Offline checks (no cluster access). Used by CI and the pre-push hook.
# Usage: scripts/validate.sh [render|schema|bridge|all]
set -Eeuo pipefail

cd "$(dirname "$0")/.."
OUT=build
mkdir -p "$OUT"

need() {
  local missing=0
  for tool in "$@"; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; missing=1; }
  done
  return "$missing"
}

# k3s version the cluster runs, e.g. 1.37.3
kube_version() {
  yq 'select(.kind == "Plan") | .spec.version' system-upgrade/k3s/server.Plan.yaml | sed -E 's/^v([0-9.]+).*/\1/'
}

render() {
  need flate yq
  echo "==> render (flate, kube $(kube_version))"
  # Keep CRDs in the output: they are the schemas for the schema check.
  # monitoring.coreos.com/v1: charts (e.g. traefik) refuse to render ServiceMonitors without it.
  flate build all --no-progress \
    --kube-version "$(kube_version)" \
    --api-versions monitoring.coreos.com/v1 \
    --skip-kinds Secret \
    >"$OUT/rendered.yaml"
  echo "rendered $(yq -N '.kind' "$OUT/rendered.yaml" | wc -l | tr -d ' ') objects"
}

schema() {
  need kubectl-validate yq
  render
  echo "==> schema (kubectl-validate)"
  rm -rf "$OUT/crds" "$OUT/resources"
  mkdir -p "$OUT/crds" "$OUT/resources"
  yq 'select(.kind == "CustomResourceDefinition")' "$OUT/rendered.yaml" >"$OUT/crds/crds.yaml"
  yq 'select(.kind != "CustomResourceDefinition")' "$OUT/rendered.yaml" >"$OUT/resources/resources.yaml"

  local result errors
  # Exits non-zero on any error; we judge from the JSON instead.
  result=$(kubectl-validate "$OUT/resources/resources.yaml" \
    --local-crds "$OUT/crds" \
    --version "$(kube_version | cut -d. -f1,2)" \
    -o json 2>/dev/null) || true
  [ -n "$result" ] || { echo "kubectl-validate produced no output" >&2; return 1; }

  # shortcut: kubectl-validate 0.0.4 wrongly rejects ':' in RBAC names (valid in k8s, used by cert-manager); drop that one error, revisit on upgrade.
  errors=$(yq -p json '.[][] | select(.status != "Success") | .message
    | select(test("^(Cluster)?Role(Binding)?\.rbac\.authorization\.k8s\.io \"[^\"]*:[^\"]*\" is invalid: metadata\.name: [^,]*RFC 1123 subdomain") | not)' <<<"$result")
  if [ -n "$errors" ]; then
    echo "$errors" >&2
    return 1
  fi
  echo "all objects valid"
}

bridge() {
  need podman yq
  local image
  image=$(yq 'select(.kind == "Deployment") | .spec.template.spec.containers[0].image' \
    alertmanager-talk-bridge/alertmanager-talk-bridge.Deployment.yaml)
  echo "==> bridge tests ($image)"
  podman run --rm \
    -v "$PWD/alertmanager-talk-bridge:/app:ro" -w /app \
    -e DB_PATH=:memory: -e PYTHONDONTWRITEBYTECODE=1 \
    "$image" python3 -m unittest test_bridge
}

case "${1:-all}" in
  render) render ;;
  schema) schema ;;
  bridge) bridge ;;
  all) schema && bridge ;;
  *) echo "usage: $0 [render|schema|bridge|all]" >&2; exit 2 ;;
esac

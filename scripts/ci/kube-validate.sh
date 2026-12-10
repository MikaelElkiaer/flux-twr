#!/bin/sh
# Validates manifests against built-in schemas and local CRDs; prints only real errors.
# Usage: kube-validate.sh <resources.yaml> <crds-dir> <k8s-minor-version>
set -eu

result=$(kubectl-validate "$1" --local-crds "$2" --version "$3" -o json 2>/dev/null) || true
[ -n "$result" ] || { echo "kubectl-validate produced no output" >&2 && exit 1; }

# shortcut: kubectl-validate 0.0.4 wrongly rejects ':' in RBAC names (valid in k8s, used by cert-manager); drop that one error, revisit on upgrade.
errors=$(printf %s "$result" | yq -p json '.[][] | select(.status != "Success") | .message
  | select(test("^(Cluster)?Role(Binding)?\.rbac\.authorization\.k8s\.io \"[^\"]*:[^\"]*\" is invalid: metadata\.name: [^,]*RFC 1123 subdomain") | not)')

if [ -n "$errors" ]; then
	echo "$errors" >&2
	exit 1
fi
echo "all objects valid"

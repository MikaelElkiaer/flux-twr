#!/bin/sh
# Validates manifests against local Kubernetes schemas and CRDs; prints only real errors.
# Usage: kube-validate.sh <resources.yaml> <crds-dir> <schemas-dir>
set -eu

# Empty --version turns off the built-in schemas and the GitHub API download.
stderr=$(mktemp)
result=$(kubectl-validate "$1" --local-crds "$2" --local-schemas "$3" --version "" -o json 2>"$stderr") || true
if [ -z "$result" ]; then
	echo "kubectl-validate produced no output:" >&2
	cat "$stderr" >&2
	exit 1
fi

# shortcut: kubectl-validate 0.0.4 wrongly rejects ':' in RBAC names (valid in k8s, used by cert-manager); drop that one error, revisit on upgrade.
errors=$(printf %s "$result" | yq -p json '.[][] | select(.status != "Success") | .message
  | select(test("^(Cluster)?Role(Binding)?\.rbac\.authorization\.k8s\.io \"[^\"]*:[^\"]*\" is invalid: metadata\.name: [^,]*RFC 1123 subdomain") | not)')

if [ -n "$errors" ]; then
	echo "$errors" >&2
	exit 1
fi
echo "all objects valid"

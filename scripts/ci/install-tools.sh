#!/bin/sh
# Installs flate and kubectl-validate into /usr/local/bin for the container's arch.
set -eu

case "$(uname -m)" in
x86_64) arch=amd64 ;;
aarch64) arch=arm64 ;;
*) echo "unsupported arch: $(uname -m)" >&2 && exit 1 ;;
esac

curl -fsSL "https://github.com/home-operations/flate/releases/download/v${FLATE_VERSION}/flate_${FLATE_VERSION}_linux_${arch}.tar.gz" |
	tar -xz -C /usr/local/bin flate
curl -fsSL "https://github.com/kubernetes-sigs/kubectl-validate/releases/download/v${KUBECTL_VALIDATE_VERSION}/kubectl-validate_linux_${arch}.tar.gz" |
	tar -xz -C /usr/local/bin kubectl-validate

#!/bin/sh
# Renders all Flux objects into a file. Redirecting here instead of with Dagger's
# --redirect-stdout keeps the ~200k rendered lines out of the progress log.
# Usage: render.sh <out-file> <flate build flags...>
set -eu

out=$1
shift
flate build all --no-progress "$@" >"$out"

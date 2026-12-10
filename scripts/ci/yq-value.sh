#!/bin/sh
# Prints a single yq value without trailing newline, for use as a Dagger Shell argument
# (Dagger Shell variables are lazy references, so ${x%...} trimming does not work on them).
# Usage: yq-value.sh <expression> <file>
set -eu

printf %s "$(yq "$1" "$2")"

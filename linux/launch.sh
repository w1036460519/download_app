#!/bin/sh
set -eu
case "$(uname -m)" in
  x86_64|amd64) arch=x64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) echo "Unsupported CPU: $(uname -m)" >&2; exit 1 ;;
esac
root=$(dirname "$(readlink -f "$0")")
exec "$root/$arch/download_app" "$@"

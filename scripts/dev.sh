#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cmd=${1:-help}
if [[ $# -gt 0 ]]; then shift; fi
case $cmd in
  run) exec cargo run --locked --release -- "$@" ;;
  build) exec cargo build --release --locked ;;
  test)
    cargo fmt --all --check
    cargo clippy --all-targets --locked -- -D warnings
    cargo test --locked ;;
  package)
    target=aarch64-unknown-linux-gnu
    if [[ $# -gt 1 || ${1:-$target} != "$target" ]]; then echo "Expected $target" >&2; exit 2; fi
    # shellcheck source=scripts/sdk.sh
    source scripts/sdk.sh
    if [[ $(uname -sm) == 'Linux aarch64' ]]; then
      cargo build --target "$target" --features gizlet-os --release --locked
    else
      cargo zigbuild --target "$target.2.39" --features gizlet-os --release --locked
    fi
    "${PYTHON:-python3}" scripts/pack.py "target/$target/release/xmly" ;;
  *) echo 'Usage: ./scripts/dev.sh run|test|build|package' >&2; exit 2 ;;
esac

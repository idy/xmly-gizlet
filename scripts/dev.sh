#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ $# != 1 ]]; then
  printf 'Usage: ./scripts/dev.sh {run|build|test|package}\n' >&2
  exit 2
fi

flutter=flutter
if [[ -n ${FLUTTER_SDK:-} ]]; then
  flutter="$FLUTTER_SDK/bin/flutter"
fi

case "$1" in
  run)
    "$flutter" pub get --enforce-lockfile
    if [[ $(uname -s) == Darwin ]]; then
      exec "$flutter" run --no-pub -d macos
    elif [[ $(uname -s) == Linux ]]; then
      exec "$flutter" run --no-pub -d linux
    else
      printf 'Run on macOS or Linux desktop, or package on ARM64 Linux for Gizlet OS.\n' >&2
      exit 2
    fi
    ;;
  build)
    "$flutter" pub get --enforce-lockfile
    if [[ $(uname -s) == Darwin ]]; then
      exec "$flutter" build macos --no-pub
    elif [[ $(uname -s) == Linux ]]; then
      exec "$flutter" build linux --no-pub
    else
      printf 'Build on macOS or Linux desktop, or package on ARM64 Linux for Gizlet OS.\n' >&2
      exit 2
    fi
    ;;
  test)
    exec bash tool/ci.sh test
    ;;
  package)
    if [[ $(uname -s) != Linux || $(uname -m) != aarch64 ]]; then
      printf 'Use an ARM64 Linux host or the Store release workflow to build the handheld package.\n' >&2
      exit 2
    fi
    exec bash tool/ci.sh package
    ;;
  *)
    printf 'Usage: ./scripts/dev.sh {run|build|test|package}\n' >&2
    exit 2
    ;;
esac

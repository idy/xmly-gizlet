#!/usr/bin/env bash
# Sourced by the package command. Link to the public Runtime 1 shared objects.
# The device supplies these at launch. None are embedded in the app package.
version=v0.28.0
digest=c2c14b58983a50df596b077407ddfe7a893f1b019d4c6c12a92b32669e9d9973
sdk="$PWD/target/runtime-$version"
mkdir -p "$sdk"
image=${GIZLET_RUNTIME_IMAGE:-"$sdk/runtime.sqfs"}
if [[ ! -f "$image" ]]; then
  if [[ -n ${GIZLET_RUNTIME_IMAGE:-} ]]; then echo 'Missing GIZLET_RUNTIME_IMAGE' >&2; exit 1; fi
  curl --fail --silent --show-error --location --retry 2 --max-time 240 \
    "https://gizlet.io/assets/releases/$version/runtime/gizlet-runtime-1.sqfs" -o "$image.part"
  mv "$image.part" "$image"
fi
"${PYTHON:-python3}" - "$image" "$digest" <<'PY'
import hashlib, sys
with open(sys.argv[1], 'rb') as f:
    actual = hashlib.file_digest(f, 'sha256').hexdigest()
if actual != sys.argv[2]:
    sys.exit('Unexpected Gizlet Runtime 1 image digest')
PY
# Keep this search path separate even if the same tree has a previous cross build.
mkdir -p "$sdk/raylib"
unsquashfs -cat "$image" lib/libraylib.so.600 > "$sdk/raylib/libraylib.so"
export GIZLET_RAYLIB_LIB="$sdk/raylib"
if [[ $(uname -sm) == 'Linux aarch64' ]]; then
  # The native linker must use one matching GLib, GStreamer and libc set.
  # Their stable SONAMEs resolve to Runtime 1's newer libraries on the device.
  pkg-config --exists gstreamer-1.0 gio-2.0 glib-2.0 gobject-2.0
  return 0
fi
mkdir -p "$sdk/lib" "$sdk/pkgconfig"
# The Rust bindings need only the ABI, so supply linker metadata for exactly
# the versioned GStreamer and GLib binaries extracted from the pinned image.
for dep in glib-2.0 gobject-2.0 gio-2.0 gstreamer-1.0; do
  case "$dep" in
    gstreamer-1.0) suffix=0.2809.0; abi=1.28.9 ;;
    *) suffix=0.9000.1; abi=2.90.1 ;;
  esac
  unsquashfs -cat "$image" "lib/lib$dep.so.$suffix" > "$sdk/lib/lib$dep.so"
  cat > "$sdk/pkgconfig/$dep.pc" <<PC
Name: $dep
Description: Gizlet Runtime 1 $version arm64
Version: $abi
Libs: -L"$sdk/lib" -l$dep
PC
done
export PKG_CONFIG_LIBDIR_aarch64_unknown_linux_gnu="$sdk/pkgconfig"
export PKG_CONFIG_PATH_aarch64_unknown_linux_gnu="$sdk/pkgconfig"
export PKG_CONFIG_ALLOW_CROSS_aarch64_unknown_linux_gnu=1

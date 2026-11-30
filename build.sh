#!/bin/bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
build_dir="$source_dir/build"
helper="$source_dir/helper"
monocode_commit=09d04436babb39ad72198cdf22f735067027fc04
archive_sha256=0ecd6bd9fd2bb02fb2ae445d68e054a95032a896610bb812d7841158c376e142
archive="$build_dir/monocode-$monocode_commit.tar.gz"
fingerprint="$(cat "$helper/"{monocode.patch,provider_limits.rs,antigravity.rs,companion.rs} | shasum -a 256 | cut -c1-16)"
monocode_dir="$build_dir/monocode-$fingerprint"
target="$build_dir/rust-target"
app="$build_dir/Notch Limits.app"
macos="$app/Contents/MacOS"
resources="$app/Contents/Resources"

mkdir -p "$build_dir"
if [ ! -d "$monocode_dir" ]; then
  if [ ! -f "$archive" ]; then
    curl --fail --silent --show-error --location --retry 2       "https://codeload.github.com/hardbeat920/monocode/tar.gz/$monocode_commit" -o "$archive.download"
    mv "$archive.download" "$archive"
  fi
  printf '%s  %s\n' "$archive_sha256" "$archive" | shasum -a 256 -c -
  unpacked="$(mktemp -d "$build_dir/monocode-source.XXXXXX")"
  trap 'rm -rf "$unpacked"' EXIT
  tar -xzf "$archive" --strip-components 1 -C "$unpacked"
  patch -s -d "$unpacked" -p1 < "$helper/monocode.patch"
  cp "$helper/provider_limits.rs" "$unpacked/crates/monocode-core/examples/"
  cp "$helper/"{antigravity,companion}.rs "$unpacked/crates/monocode-core/src/usage/"
  mv "$unpacked" "$monocode_dir"
  trap - EXIT
fi

manifest="$monocode_dir/crates/monocode-gpui/Cargo.toml"
export CARGO_ENCODED_RUSTFLAGS="$(printf '%s\037%s'   "--remap-path-prefix=$source_dir=/notch-limits"   "--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo")"
if [ "${1:-}" = --test ]; then
  cargo test --release --locked --manifest-path "$manifest" --target-dir "$target" -p monocode-core --lib 'usage::'
  exit 0
fi

cargo build --release --locked --manifest-path "$manifest"   --target-dir "$target" -p monocode-core --example provider_limits
mkdir -p "$macos" "$resources"
clang -fobjc-arc -O2 -mmacosx-version-min=12.0 -framework AppKit -framework QuartzCore   -o "$macos/NotchLimits" "$source_dir/main.m"
install -m 755 "$target/release/examples/provider_limits" "$macos/provider-limits"
for provider in antigravity claude codex opencode devin pi omp cursor grok fx hermes; do
  rsvg-convert -w 42 -h 42 "$monocode_dir/src/assets/providers/$provider.svg" -o "$resources/$provider.png"
done
cp "$source_dir/LICENSE" "$helper/MONOCODE-LICENSE" "$helper/ORCA-LICENSE" "$resources/"
cp "$source_dir/assets/NotchLimits.icns" "$resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Notch Limits</string>
  <key>CFBundleExecutable</key><string>NotchLimits</string>
  <key>CFBundleIdentifier</key><string>local.oskar.notchlimits</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.1</string>
  <key>CFBundleIconFile</key><string>NotchLimits.icns</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

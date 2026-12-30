#!/bin/sh
# Builds the TinyASR speech library (Apache 2.0) that hears Arabic, from a pinned commit,
# into .tinyasr/lib. Needs Rust 1.85 or later. Change the commit and the vendored header
# (Sources/CTinyASR/tinyasr.h) together.
set -eu

COMMIT=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
REPO=https://github.com/dkaraush/tinyasr

root=$(cd "$(dirname "$0")/.." && pwd)
src="$HOME/Library/Caches/ShushBuild/tinyasr-$COMMIT"
out="$root/.tinyasr/lib"

if [ -f "$out/libtinyasr.a" ] && [ "$(cat "$out/commit" 2>/dev/null)" = "$COMMIT" ]; then
    exit 0
fi

command -v cargo >/dev/null 2>&1 || PATH="$HOME/.cargo/bin:$PATH"
command -v cargo >/dev/null 2>&1 || { echo "Rust is needed to build TinyASR: https://rustup.rs" >&2; exit 1; }

if [ ! -d "$src/.git" ]; then
    git init -q "$src"
fi
# Git checks the content against the commit hash, which is the checksum here.
git -C "$src" cat-file -e "$COMMIT^{commit}" 2>/dev/null || git -C "$src" fetch -q --depth 1 "$REPO" "$COMMIT"
git -C "$src" checkout -q --force "$COMMIT"

cmp "$src/include/tinyasr.h" "$root/Sources/CTinyASR/tinyasr.h" ||
    { echo "Sources/CTinyASR/tinyasr.h does not match TinyASR $COMMIT" >&2; exit 1; }

(cd "$src" && MACOSX_DEPLOYMENT_TARGET=26.0 cargo build --release --features c-api --target-dir "$src/target")

mkdir -p "$out"
cp "$src/target/release/libtinyasr.a" "$out/"
echo "$COMMIT" > "$out/commit"

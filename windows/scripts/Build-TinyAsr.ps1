# Builds tinyasr.dll (Apache 2.0), which hears Arabic, into windows\tinyasr-build.
# Needs Rust 1.85 or later. The same pinned commit as the Mac's Scripts/build-tinyasr.sh.
$ErrorActionPreference = 'Stop'
$commit = 'c2e03f26442ab2e4b9e14c3919a85eede2f86d84'
$root = Split-Path $PSScriptRoot -Parent
$source = Join-Path ([IO.Path]::GetTempPath()) "tinyasr-$commit"
if (-not (Test-Path "$source\.git")) { git init -q $source }
git -C $source fetch -q --depth 1 https://github.com/dkaraush/tinyasr $commit
git -C $source checkout -q --force $commit
$env:RUSTFLAGS = '-C target-feature=+crt-static'
cargo rustc --release --manifest-path "$source\Cargo.toml" --features c-api --lib --crate-type cdylib
if ($LASTEXITCODE -ne 0) { throw 'tinyasr did not build' }
New-Item -ItemType Directory -Force "$root\tinyasr-build" | Out-Null
Copy-Item "$source\target\release\tinyasr.dll" "$root\tinyasr-build\"

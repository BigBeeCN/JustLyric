# Third-party notices

## mediaremote-adapter — BSD-3-Clause

- Repo: https://github.com/ungive/mediaremote-adapter
- Version used: **v0.8.0** (commit `65714990277cb4d0415ebaf7fff6be3229362b28`)
- Vendored (uncommitted) into `Vendor/mediaremote-adapter/` by
  `scripts/bootstrap-adapter.sh`; shipped inside
  `JustLyric.app/Contents/Resources/MediaRemoteAdapter/` and invoked via
  `/usr/bin/perl bin/mediaremote-adapter.pl <framework> <testclient> stream --micros --no-artwork`.
- License: BSD-3-Clause (`Vendor/mediaremote-adapter/src/LICENSE`).

## QQ Music QRC protocol code — ported from attempt 2

`Sources/LyricsSources/QQDes.swift`, `QQProvider.swift` and the QRC parser are
ported from `/Users/bigbee/Projects/Test/2` (LyricifyCore), which itself ports
`Lyricify-Lyrics-Helper` (Apache-2.0). The QQ lyric decrypter is a custom 3DES
variant (0xfffffff0 rotation mask) — CommonCrypto 3DES does not work.

# tar

[tar](https://www.libarchive.org/) — specifically `bsdtar` from libarchive, not GNU tar. A single self-contained binary, built natively for Linux, macOS, and Windows.

[![CI](https://github.com/unpins/tar/actions/workflows/tar.yml/badge.svg)](https://github.com/unpins/tar/actions)
![Linux](https://img.shields.io/badge/Linux-✓-success?logo=linux&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-✓-success?logo=apple&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-✓-success?logo=windows&logoColor=white)

Part of the [unpins](https://unpins.org) catalog; install it with [`unpin`](https://github.com/unpins/unpin): `unpin install tar`.

## Why bsdtar instead of GNU tar?

GNU tar (`gnutar`) handles compressed archives by forking to external `gzip` / `xz` / `bzip2` / `zstd` binaries — that breaks the single-binary distribution model. `bsdtar` links zlib / liblzma / libbz2 / libzstd / liblz4 / liblzo2 directly and handles gzip, bzip2, xz, lzma, zstd, lz4 and lzop in-process.

The command line is compatible for everyday use (`-c`, `-x`, `-t`, `-z`, `-j`, `-J`, `--zstd`, …). Some GNU tar flags have no bsdtar equivalent (`--transform`, `--wildcards`, `--listed-incremental`); see `unpin man tar` for what bsdtar takes instead (e.g. `-s` for renaming).

## Usage

Run the `tar` program with [unpin](https://github.com/unpins/unpin):

```bash
unpin tar -czf archive.tar.gz dir/
```

libarchive's other programs ride along: `bsdcat` (decompress to stdout),
`bsdcpio` (cpio archives) and, on Linux and macOS, `bsdunzip` (zip
extraction; upstream hasn't ported it to Windows). Run one with
`unpin tar --unpin-program=bsdcpio …`.

To install it onto your PATH:

```bash
unpin install tar
```

Installing creates the `tar`, `bsdtar`, `bsdcat`, `bsdcpio` and `bsdunzip` commands (no `bsdunzip` on Windows).

## Man pages

`tar.1` (the bsdtar command manual), `bsdcat.1`, `bsdcpio.1`, `bsdunzip.1`, `tar.5` and `libarchive-formats.5` are embedded in the binary — read them with `unpin man tar`, e.g. `unpin man tar bsdcpio`. libarchive's C-library API pages (`archive_*.3`) are dropped.

## Build locally

```bash
nix build github:unpins/tar
./result/bin/tar --version
```

Or run directly:

```bash
nix run github:unpins/tar -- --version
```

The first invocation will offer to add the [unpins.cachix.org](https://unpins.cachix.org) substituter so most pulls come pre-built.

## Manual download

The [Releases](https://github.com/unpins/tar/releases) page has standalone binaries for manual download.

## Build notes

### Embedded resources

There are no runtime data files; the man pages above are embedded in the binary.

### Compression formats

No format runs an external program. lrzip (`--lrzip`, `.tar.lrz`) is built in on Linux and macOS; lrzip does not build on Windows, so there it reports "lrzip compression is not supported by this build". grzip (`--grzip`) is not included on any platform: it has no library and no package to build from. `--use-compress-program` still runs the program you name.

### Crypto backend per platform

libarchive uses crypto for hash verification (mtree/xar SHA digests) and for AES-encrypted ZIP/7z entries. Each platform picks the lightest source that supports those primitives:

- **Linux** — `mbedcrypto.a` (from mbedTLS). Replaces OpenSSL, which would otherwise drag the full provider stack (legacy + post-quantum ML-DSA/SLH-DSA) for a few SHA/AES symbols. Net effect: ~5.8 MB smaller binary, identical user-facing features.
- **macOS** — `LIBSYSTEM` (CommonCrypto / `<CommonCrypto/CommonDigest.h>`). System framework, no extra linkage.
- **Windows** — `WIN` backend (`bcrypt.dll`, the CNG API). System DLL, no extra linkage.

AES-256 encrypted ZIP extraction (`tar -xf foo.zip --passphrase=…`), encrypted 7z, and `--options=sha256digest` for mtree all work identically on every target.

### Excluded format

- **XAR** is disabled (`xarSupport = false`). XAR is Apple's legacy `.pkg` format; it requires `libxml2` (~1 MB statically), and almost no one creates XAR archives outside the macOS Installer toolchain. Reading or writing `.xar` files fails with "Unrecognized archive format". Everything else libarchive supports — POSIX/PAX/USTAR/GNU tar, gzip/xz/bzip2/zstd, ZIP, 7z, cpio, ISO9660, MTREE, RAR/RAR5 (read), LHA, AR, WARC — still works.

### Tests

- **Tests:** the bsdtar, bsdcpio, bsdcat and bsdunzip suites run on native builds (0 failures under static-musl) and are skipped on cross targets the build host can't execute. libarchive's library suite is left out: 60 of its 697 cases convert filenames through legacy charsets (KOI8-R, CP1251, CP932, eucJP), and musl has only C and UTF-8 locales.

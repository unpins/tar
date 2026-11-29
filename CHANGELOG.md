# Changelog

## [Unreleased]

### Added

- `bsdcat`, `bsdcpio` and `bsdunzip` (not on Windows, where upstream hasn't
  ported it), libarchive's other programs, with their man pages;
  `unpin install tar` creates their commands.

### Fixed

- lz4 and lzop compression (`--lz4`, `--lzop`, `.tar.lz4`, `.tar.lzo`) are
  built in. They needed an external `lz4` or `lzop` program before.
- lrzip compression (`--lrzip`, `.tar.lrz`) is built in on Linux and macOS.
  It needed an external `lrzip` program before.

### Removed

- grzip (`--grzip`, `.grz`), and lrzip on Windows: they ran an external
  program and now report "not supported by this build".

## [3.8.9-1] - 2026-09-26

### Changed

- Updated to libarchive 3.8.9.
- The Windows binary is now built by the same compiler as the Linux and macOS
  ones, and is 7% smaller (1.89 MB to 1.76 MB). Checked on Windows 10: it lists
  and extracts an archive to the same files as the previous binary, and
  archives it writes with gzip, xz, zstd and bzip2 compression all read back
  correctly in the previous binary.

  It now uses the Universal C Runtime, which is part of Windows 10 and later.
  On Windows 7 or 8.1 that runtime has to be installed first — it comes through
  Windows Update. The previous binary did not need it.

{
  description = "tar (bsdtar from libarchive) as a single self-contained binary";

  nixConfig = {
    extra-substituters = [ "https://unpins.cachix.org" ];
    extra-trusted-public-keys = [ "unpins.cachix.org-1:DDaShjbZ8VvcqxeTcAU3kV9vxZQBlyb7V/uLBHfTynI=" ];
  };

  inputs.unpins-lib.url = "github:unpins/nix-lib";

  # libarchive's bsdtar instead of GNU tar (gnutar): GNU tar forks to
  # external gzip/xz/bzip2/zstd binaries via compress.c, which breaks the
  # single-binary policy. bsdtar links zlib/liblzma/libbz2/libzstd/liblz4/liblzo2 and
  # handles every common format in-process. libarchive's other programs
  # (bsdcat/bsdcpio/bsdunzip) ride the same multicall; the catalog's canonical
  # `cpio` and `unzip` are other packages.
  #
  # Crypto backend: **mbedtls** instead of openssl — policy + the
  # platform-conditional dep are in docs/crypto-backend.md. tar-specific:
  # bsdtar.c never calls crypto directly, but
  # `archive_read_support_format_all()` (explicit calls, not ctors — so it IS
  # DCE-able) registers the xar/mtree/zip/7z handlers, each referencing the
  # digest/cryptor layer; bsdtar calls format_all, so the crypto members are
  # pulled in. Backed by static libcrypto.a that would mean all of OpenSSL 3.x;
  # `--with-mbedtls` keeps AES-ZIP read, mtree sha256digest, and encrypted 7z
  # working at ~500 KB instead. The details (shared libarchive, and how
  # e2fsprogs links the same crypto-enabled `.a` without pulling crypto by
  # registering only format_tar) are on the `build` fn below.
  #
  # `xarSupport=false` drops libxml2 (XAR is Apple .pkg legacy). Real
  # tar workflows don't touch XAR.
  outputs = { self, unpins-lib }:
    let
      # Curate libarchive's man to the bsdtar binary we ship as `tar`. Runs in
      # postInstall on EVERY target (native AND mingw — the cross installs the
      # same bsdtar.1/tar.5/libarchive-formats.5 pages), so each build harvests
      # its OWN curated man via withMan; no nixpkgs graft.
      #   * bsdtar.1 → tar.1  — the command manual, renamed to match our binary
      #     so `unpin man tar` resolves to it. (Without the rename, the lookup
      #     for "tar" finds the lower-numbered-section-wins `tar.5` archive
      #     *format* page instead of the command manual.) A `.so` stub goes back
      #     under the old name at the end: `bsdtar` is announced too — it is what
      #     macOS and Debian's libarchive-tools call this command — and the
      #     rename had left it as a name the user can run with nothing to read.
      #   * tar.5, libarchive-formats.5  — the two format pages bsdtar.1's
      #     SEE ALSO cites (and the only ones a tar user consults).
      #   * bsdcat.1, bsdcpio.1, bsdunzip.1 — the other three programs.
      # Drops libarchive's 34 archive_*.3 / libarchive*.3 C-library API pages.
      # man is uncompressed at postInstall (compression runs later in
      # fixupPhase), so rename + prune the raw pages here.
      manCurate = ''
        mv "$out/share/man/man1/bsdtar.1" "$out/share/man/man1/tar.1"
        find "$out/share/man" -type f \
          ! -path '*/man1/tar.1' \
          ! -path '*/man1/bsdcat.1' \
          ! -path '*/man1/bsdcpio.1' \
          ! -path '*/man1/bsdunzip.1' \
          ! -path '*/man5/tar.5' \
          ! -path '*/man5/libarchive-formats.5' \
          -delete
        find "$out/share/man" -type d -empty -delete
        printf '.so man1/tar.1\n' > "$out/share/man/man1/bsdtar.1"
      '';
    in
    unpins-lib.lib.mkStandaloneFlake {
      inherit self;
      name = "tar";
      # bsdtar (libarchive) is BSD-2-Clause; liblzo2 and lrzip
      # (GPL-2.0-or-later) make the binary GPL-2.0-or-later.
      license = "GPL-2.0-or-later";
      smoke = [ "--version" ];
      smokePattern = "^bsdtar [0-9]+\\.[0-9]+";

      # Build via the unpin-llvm engine + emit a bitcode multicall module.
      # The binary is linked as `bsdtar` (libarchive's frontend) and only
      # renamed to `tar` in postInstall, so the capture sidecar is keyed on
      # `bsdtar` — which is exactly what `linkName` is for. It used to be the
      # program's `name`, and `name` is also the applet name, so the entry
      # symbol and the dispatcher's first-listed name were the build-tree
      # spelling of a command we ship as `tar`. Same two announced names either
      # way; `bsdtar` is now the alias it always was in practice.
      engine = "unpin-llvm";
      multicall = {
        # The `.exe` on the engine too, not the nixpkgs mingw-gcc cross.
        windows = true;
        programs = [
          { name = "tar"; linkName = "bsdtar"; aliases = [ "bsdtar" ]; }
          { name = "bsdcat"; }
          { name = "bsdcpio"; }
          # libarchive's configure: "Bsdunzip has not yet been ported for Windows".
          { name = "bsdunzip"; supportedTarget = h: !(h.isWindows or false); }
        ];
        # lrzip has no library, so libarchive runs the program for --lrzip and
        # .lrz input. Folded here, its patched spawn calls this copy in the
        # child instead (nix-lib unpinLibarchive). Not on Windows: lrzip does
        # not build there. libzpaq inside it is C++.
        hiddenModules = pkgs: [{
          package = "lrzip";
          build = pkgs.pkgsStatic.lrzip;
          programs = [{ name = "lrzip"; }];
          requires.cxx = true;
        }];
      };
      # Upstream nixpkgs attr is `libarchive`: the Windows man fallback and the
      # gc/lto/LLD overlays (inactive under the engine) look the package up by it.
      pkgsAttr = "libarchive";
      # Crypto backend: **mbedtls on linux** (none on darwin/windows). tar shares
      # the catalog's one libarchive (lib.unpinLibarchive), built --with-mbedtls
      # on linux — so bsdtar keeps encrypted-ZIP/7z read + mtree digests at ~500 KB
      # rather than dragging OpenSSL 3.x's ~4 MB. bsdtar calls
      # `archive_read_support_format_all()`, which references the zip/7z/mtree
      # handlers → the digest/cryptor layer → mbedtls, so those crypto members are
      # pulled into tar. The SAME shared `.a` serves e2fsprogs without dragging
      # crypto there: format_all is explicit calls (not ctors), so a static `.a`
      # pulls a crypto member only if referenced, and e2fsprogs is patched to
      # register only format_tar — it links this exact crypto-enabled libarchive
      # yet references no crypto member. One shared libarchive, deduped by path in
      # the mega; tar keeps its crypto, the fs tools stay lean. darwin/windows
      # need no mbedtls: libarchive uses the platform's own crypto there
      # (CommonCrypto, CNG), with the same features.
      build = pkgs:
        let
          lib = pkgs.lib // unpins-lib.lib;
          # The catalog's ONE libarchive — the same store derivation e2fsprogs
          # links. bsdtar is linked against THIS store libarchive.a (below), not
          # the in-tree copy, so the capture records a STOREA external depArchive
          # and the mega folds a single shared libarchive rather than baking a
          # private copy into tar's module.bc.
          la = lib.unpinLibarchive pkgs;
        in
        la.overrideAttrs (old: {
          doCheck = la.stdenv.buildPlatform.canExecute la.stdenv.hostPlatform;
          # `make check` builds five suites. The four CLI ones pass whole; the
          # library one does not, and its 60 failures out of 697 are a single
          # family — filename charset conversion (KOI8-R, CP1251, CP932, eucJP,
          # latin1). musl ships no locale beyond C/UTF-8, so those setlocale
          # calls return NULL and the conversions cannot be exercised at all:
          # a property of the libc this package links, not of libarchive and
          # not of bsdtar. Run the suites for what we actually ship.
          # (An array, not `checkFlags`: a list entry is word-split, which would
          # turn one TESTS= assignment into four bogus make targets.)
          preCheck = (old.preCheck or "") + ''
            checkFlagsArray+=("TESTS=bsdtar_test bsdcpio_test bsdcat_test bsdunzip_test")
          '';
          # tar is now a CONSUMER of the shared libarchive (it links its store
          # `.a`), so name it as a buildInput. That puts `${la.lib}` in tar's
          # module manifest depInputDirs (multicallExternalDepDirs walks
          # buildInputs), so the mega resolves libarchive for tar's applet from
          # the shared copy independently — not only when e2fsprogs happens to be
          # in the same mega. Deduped by path against every other consumer.
          buildInputs = (old.buildInputs or [ ]) ++ [ la ];
          # Redirect the four programs' link from the in-tree `libarchive.la` (which libtool
          # resolves to .libs/libarchive.a → LOCALA → internalized per package) to
          # the shared store `.a`. autoreconfHook regenerates Makefile.in from the
          # patched Makefile.am, so patch the .am. libarchive_fe.a stays in-tree
          # (tiny frontend glue, tar-only — nothing to share); the store .la also
          # carries the transitive compression -l flags, so the link is otherwise
          # unchanged. (libarchive.a still builds in-tree via lib_LTLIBRARIES but
          # no program links it.) Inline, not a .patch: it names a store path.
          postPatch = (old.postPatch or "") + ''
            substituteInPlace Makefile.am \
              --replace-fail 'bsdtar_LDADD= libarchive.la' 'bsdtar_LDADD= ${la.lib}/lib/libarchive.la' \
              --replace-fail 'bsdcpio_LDADD= libarchive_fe.la libarchive.la' 'bsdcpio_LDADD= libarchive_fe.la ${la.lib}/lib/libarchive.la' \
              --replace-fail 'bsdcat_LDADD= libarchive_fe.la libarchive.la' 'bsdcat_LDADD= libarchive_fe.la ${la.lib}/lib/libarchive.la' \
              --replace-fail 'bsdunzip_LDADD= libarchive_fe.la libarchive.la' 'bsdunzip_LDADD= libarchive_fe.la ${la.lib}/lib/libarchive.la'
          '';
          postInstall = (old.postInstall or "") + ''
            mv "$out/bin/bsdtar" "$out/bin/tar"
          '' + manCurate;
        });
      windowsBuild = pkgs:
        let
          cross = unpins-lib.lib.mingwStaticCross pkgs;
          la = cross.libarchive.override { xarSupport = false; };
          # openssl is never linked under --without-openssl.
          unused = pkgs.lib.filter (d: !(pkgs.lib.any (n: pkgs.lib.hasInfix n (d.name or "")) [ "openssl" ]));
        in
        la.overrideAttrs (old: {
          # Drop openssl (otherwise dragged into the windows mega). No extra
          # crypto backend on windows either (--without-mbedtls) — same
          # nixpkgs-mbedtls portability story as darwin. lz4 and lzo linked, as
          # in lib.unpinLibarchive.
          buildInputs = unused (old.buildInputs or [ ]) ++ [ cross.lz4 ];
          # No filter runs an external program: lrzip and grzip report
          # "not supported by this build" (lrzip does not build on Windows,
          # grzip has no library anywhere).
          patches = (old.patches or [ ]) ++ [ unpins-lib.lib.unpinLibarchiveNoExternal ];
          propagatedBuildInputs = unused (old.propagatedBuildInputs or [ ]);
          configureFlags = (old.configureFlags or [ ]) ++ [
            "--without-openssl"
            "--without-mbedtls"
            "--with-lzo2"
          ];
          # nixpkgs' preFixup also names openssl, which is not linked here.
          preFixup = "";
          postInstall = (old.postInstall or "") + ''
            mv "$out/bin/bsdtar.exe" "$out/bin/tar.exe"
            rm -f "$out/share/man/man1/bsdunzip.1"
          '' + manCurate;
        });
    };
}

# Workarounds for trivial-cross (aarch64-linux build host targeting aarch64-linux-gnu),
# where config.sub canonicalizes build == host == target so gcc's build system takes
# native-compiler paths instead of cross paths.
final: prev: {
  gccWithoutTargetLibc = prev.gccWithoutTargetLibc.override (old: {
    cc = old.cc.overrideAttrs (oldCC: {
      configureFlags = (oldCC.configureFlags or [ ]) ++ [ "--disable-fixincludes" ];
      # Force inhibit_libc=true when --without-headers is set (gcc only checks host != target).
      postPatch = (oldCC.postPatch or "") + ''
        sed -i '/^: \''${inhibit_libc=false}$/a if test "x$with_headers" = xno; then inhibit_libc=true; fi' gcc/configure.ac
      '';
      # Move target libgcc_s from native $out/lib to cross $out/aarch64-linux-gnu/lib for nixpkgs' postInstall.
      postInstall = ''
        if [ -f "$out/lib/libgcc_s.so.1" ] && [ ! -e "$out/aarch64-linux-gnu/lib/libgcc_s.so.1" ]; then
          mkdir -p "$out/aarch64-linux-gnu/lib"
          mv "$out/lib/libgcc_s.so" "$out/lib/libgcc_s.so.1" "$out/aarch64-linux-gnu/lib/"
        fi
      '' + (oldCC.postInstall or "");
    });
  });

  gcc14 = prev.gcc14.override (old: {
    cc = old.cc.overrideAttrs (oldCC: {
      # Move target runtime libs from $out/lib to $out/aarch64-linux-gnu/lib and stub pkgconfig globs
      # (gated on triple-prefixed cross gcc so the native build-host gcc14 is untouched).
      postInstall = ''
        case "$(basename $out)" in *aarch64-linux-gnu-gcc-*)
          if [ -d "$out/lib" ] && [ ! -e "$out/aarch64-linux-gnu/lib/libstdc++.so" ]; then
            mkdir -p "$out/aarch64-linux-gnu/lib"
            shopt -s nullglob
            for f in "$out/lib/"libstdc++.so* "$out/lib/"libgcc_s.so* "$out/lib/"libstdc++*.a "$out/lib/"libsupc++.a; do
              mv "$f" "$out/aarch64-linux-gnu/lib/"
            done
            shopt -u nullglob
          fi
          for d in "$out/lib/pkgconfig" "$out/share/pkgconfig"; do
            mkdir -p "$d"
            : > "$d/gcc-trivial-cross-stub.pc"
          done
        ;; esac
      '' + (oldCC.postInstall or "");
      postPatch = (oldCC.postPatch or "") + ''
        # Allow --with-headers when canonical build == host == target.
        sed -i '/echo 1>&2.*--with-headers is only supported when cross compiling/{n;/^[[:space:]]*exit 1$/d}' configure configure.ac
        # Set CROSS=-DCROSS_DIRECTORY_STRUCTURE so gcc searches $tooldir/sys-include.
        sed -i '/^    SYSTEM_HEADER_DIR='"'"'\$(CROSS_SYSTEM_HEADER_DIR)'"'"'$/,/^  fi$/{
        /^  fi$/a\
          if test x"''${with_headers}" != x && test x"''${with_headers}" != xno && test -z "$CROSS"; then CROSS="-DCROSS_DIRECTORY_STRUCTURE"; fi
        }' gcc/configure.ac
      '';
    });
  });
}

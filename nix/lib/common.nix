{ lib, runCommand, gcc, zlib }:

{
  # Nixpkgs cc-wrapper hardenings not applied by Guix's toolchains.
  guixHardeningDisable = [
    "zerocallusedregs"
    "strictoverflow"
    "stackprotector"
    "stackclashprotection"
    "fortify"
    "fortify3"
    "strictflexarrays1"
    "libcxxhardeningfast"
  ];

  # Drop nixpkgs' reproducible-builds -frandom-seed=<out-hash> (recorded in DW_AT_producer).
  stripRandomSeed = ''
    export NIX_CFLAGS_COMPILE=$(echo "$NIX_CFLAGS_COMPILE" | sed 's/-frandom-seed=[^ ]*//')
  '';

  stripWrapperFlags = { flags, quiet ? false }: wrappedCc:
    let mode = if quiet then "--replace-quiet" else "--replace-fail"; in
    wrappedCc.overrideAttrs (old: {
      postFixup = (old.postFixup or "") + ''
        ${lib.optionalString quiet ''if [ -f $out/nix-support/cc-cflags-before ]; then''}
        substituteInPlace $out/nix-support/cc-cflags-before \
          ${lib.concatMapStringsSep " \\\n        " (f: ''${mode} "${f}" ""'') flags}
        ${lib.optionalString quiet "fi"}
      '';
    });

  # Minimal zlib level-6 gzip matching Guix's `git archive --output=*.tar.gz` / `gzip -n`.
  gzip6 = runCommand "gzip6" { nativeBuildInputs = [ gcc ]; } ''
    mkdir -p $out/bin
    $CC -O2 ${./gzip6.c} -I${zlib.dev}/include -L${zlib}/lib -lz -Wl,-rpath,${zlib}/lib -o $out/bin/gzip6
  '';

  # Emit an unshare+chroot helper script that bind-mounts the unpacked source at Guix's literal DISTSRC.
  mkChrootScript = { distsrc, srcBindExpr, extraSetup ? "", innerScript }: ''
    nr="$NIX_BUILD_TOP/nr"
    bash_bin="$(command -v bash)"
    mkdir -p "$nr/nix/store" "$nr/proc" "$nr/dev" "$nr/bin" "$nr/usr" \
      "$nr/etc" "$nr/tmp" "$nr$NIX_BUILD_TOP" "$nr${distsrc}"
    cat > "$NIX_BUILD_TOP/enter-chroot.sh" <<CHROOTEOF
    set -euo pipefail
    mount --rbind /nix/store "$nr/nix/store"
    mount --rbind /proc "$nr/proc"
    mount --rbind /dev "$nr/dev"
    mount --rbind /bin "$nr/bin"
    if [ -d /usr ]; then mount --rbind /usr "$nr/usr"; fi
    if [ -d /etc ]; then mount --rbind /etc "$nr/etc"; fi
    mount --rbind /tmp "$nr/tmp"
    mount --rbind "$NIX_BUILD_TOP" "$nr$NIX_BUILD_TOP"
    mount --bind ${srcBindExpr} "$nr${distsrc}"
    ${extraSetup}
    exec chroot "$nr" "$bash_bin" "${innerScript}"
    CHROOTEOF
  '';
}

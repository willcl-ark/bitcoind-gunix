# signapple — the pure-python Mach-O signature tool GUIX uses to apply
# Bitcoin Core's detached macOS code signatures (contrib/guix/libexec/
# codesign.sh). Versions pinned to GUIX's manifest.scm so the signed
# Mach-O output bytes match upstream: signapple @ 85bfcec, and its
# Mach-O parser elfesteem @ 2eb1e53 (GUIX overrides signapple's own
# pyproject pin with this commit, so we must too). asn1crypto, oscrypto
# (1.3.0) and certvalidator come from nixpkgs; certvalidator is only
# touched by signapple's verify path (imported, not used by `apply`).
{ lib
, python3Packages
, fetchFromGitHub
}:

let
  pins = import ../../pins.nix;

  # signapple `apply` calls certvalidator.ValidationContext(additional_critical_extensions=...),
  # which only exists in achow101's fork.
  certvalidator = python3Packages.buildPythonPackage {
    pname = "certvalidator";
    inherit (pins.certvalidator) version;
    pyproject = true;
    build-system = [ python3Packages.setuptools ];
    src = fetchFromGitHub { inherit (pins.certvalidator) owner repo rev hash; };
    propagatedBuildInputs = with python3Packages; [ asn1crypto oscrypto ];
    doCheck = false;
    pythonImportsCheck = [ "certvalidator" ];
  };

  elfesteem = python3Packages.buildPythonPackage {
    pname = "elfesteem";
    inherit (pins.elfesteem) version;
    src = fetchFromGitHub { inherit (pins.elfesteem) owner repo rev hash; };
    pyproject = true;
    build-system = [ python3Packages.setuptools ];
    doCheck = false;
    pythonImportsCheck = [ "elfesteem" ];
  };
in
python3Packages.buildPythonApplication {
  pname = "signapple";
  inherit (pins.signapple) version;
  pyproject = true;

  src = fetchFromGitHub { inherit (pins.signapple) owner repo rev hash; };

  build-system = [ python3Packages.poetry-core ];

  # signapple's pyproject pins git revs for these; the dependency *values*
  # don't affect `apply`'s output bytes, so use nixpkgs' packages (oscrypto
  # is 1.3.0, matching GUIX) + our elfesteem. Strip the git markers from
  # pyproject so poetry-core resolves against the installed packages.
  postPatch = ''
    substituteInPlace pyproject.toml \
      --replace-fail 'oscrypto = { git = "https://github.com/wbond/oscrypto.git", rev = "1547f535001ba568b239b8797465536759c742a3" }' 'oscrypto = "*"' \
      --replace-fail 'certvalidator = { git = "https://github.com/achow101/certvalidator.git", rev = "e5bdb4bfcaa09fa0af355eb8867d00dfeecba08c" }' 'certvalidator = "*"' \
      --replace-fail 'elf-esteem = { git = "https://github.com/LRGH/elfesteem.git", rev = "5800fcf150dec3ce524f14bc2f24dc037f4826e6" }' 'elf-esteem = "*"'
  '';

  dependencies = [
    python3Packages.asn1crypto
    python3Packages.oscrypto
    certvalidator # the achow101 fork (above), not nixpkgs' stock
    elfesteem
  ];

  pythonRelaxDeps = true;
  dontCheckRuntimeDeps = true;
  doCheck = false;

  meta = {
    description = "Mach-O binary signature tool (pinned to Bitcoin Core GUIX manifest)";
    homepage = "https://github.com/achow101/signapple";
    license = lib.licenses.mit;
    mainProgram = "signapple";
  };
}

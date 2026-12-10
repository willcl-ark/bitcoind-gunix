{ lib
, python3Packages
, fetchFromGitHub
}:

let
  pins = import ../../pins.nix;

  # signapple `apply` calls ValidationContext(additional_critical_extensions=...),
  # which only exists in achow101's certvalidator fork.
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

  postPatch = ''
    substituteInPlace pyproject.toml \
      --replace-fail 'oscrypto = { git = "https://github.com/wbond/oscrypto.git", rev = "1547f535001ba568b239b8797465536759c742a3" }' 'oscrypto = "*"' \
      --replace-fail 'certvalidator = { git = "https://github.com/achow101/certvalidator.git", rev = "e5bdb4bfcaa09fa0af355eb8867d00dfeecba08c" }' 'certvalidator = "*"' \
      --replace-fail 'elf-esteem = { git = "https://github.com/LRGH/elfesteem.git", rev = "5800fcf150dec3ce524f14bc2f24dc037f4826e6" }' 'elf-esteem = "*"'
  '';

  dependencies = [
    python3Packages.asn1crypto
    python3Packages.oscrypto
    certvalidator
    elfesteem
  ];

  pythonRelaxDeps = true;
  dontCheckRuntimeDeps = true;
  doCheck = false;

  meta = {
    description = "Mach-O binary signature tool (pinned to Bitcoin Core Guix manifest)";
    homepage = "https://github.com/achow101/signapple";
    license = lib.licenses.mit;
    mainProgram = "signapple";
  };
}

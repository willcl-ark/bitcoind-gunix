{ runCommandLocal, coreutils, gnused }:
{ name, files }:
runCommandLocal name
{
  nativeBuildInputs = [ coreutils gnused ];
} ''
  # Preserve argv order (upstream's per-host directory order, not basename sort).
  sha256sum ${toString files} \
    | sed -E \
        -e 's@(^[0-9a-f]{64}[[:space:]]+).*/@\1@' \
        -e 's@^([0-9a-f]{64}[[:space:]]+)[0-9a-z]{32}-@\1@' \
    > "$out"
  cat "$out"
''

{ pkgs }:
pkgs.writeShellScript "pi-bash" ''
  set -eu
  root=$(${pkgs.coreutils}/bin/realpath -e .)
  case "$root" in
    /|/home|"$HOME"|/nix|/nix/store|/tmp) echo "Start Pi in a project directory" >&2; exit 1 ;;
  esac
  path=${pkgs.lib.makeBinPath (with pkgs; [ bash coreutils git gnugrep gnused gawk findutils ripgrep fd jq ])}
  IFS=: read -ra entries <<< "$PATH"
  for dir in "''${entries[@]}"; do
    real=$(${pkgs.coreutils}/bin/realpath -e "$dir" 2>/dev/null) || continue
    case "$real" in /nix/store/*) path="$real:$path" ;; esac
  done
  masks=()
  for file in "$root"/.env "$root"/.env.* "$root"/auth.json "$root"/.credentials.json; do
    if [[ -f "$file" && ! -L "$file" ]]; then
      masks+=(--ro-bind /dev/null "$file")
    fi
  done
  for dir in .ssh .aws .gnupg; do
    if [[ -d "$root/$dir" && ! -L "$root/$dir" ]]; then
      masks+=(--tmpfs "$root/$dir")
    fi
  done
  exec ${pkgs.bubblewrap}/bin/bwrap --die-with-parent --new-session \
    --unshare-all --clearenv --ro-bind /nix/store /nix/store \
    --dev /dev --proc /proc --tmpfs /tmp --dir /home/pi \
    --symlink ${pkgs.bash}/bin/bash /bin/bash \
    --symlink /bin/bash /bin/sh --symlink ${pkgs.coreutils}/bin/env /usr/bin/env \
    --bind "$root" "$root" "''${masks[@]}" --chdir "$root" \
    --setenv HOME /home/pi --setenv PATH "$path" --setenv LANG C.UTF-8 \
    ${pkgs.bash}/bin/bash "$@"
''

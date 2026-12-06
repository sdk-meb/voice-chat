# lib/common.sh — helpers shared by ./main, ./chat and ./voice-plugin. Sourced, not run.
# Sets ASSUME_YES=1 when the caller passed -y/--yes.

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '   \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '   \033[33m!\033[0m %s\n' "$*"; }
die()  { printf '   \033[31m✗\033[0m %s\n' "$*" >&2; exit 1; }

as_root() {  # this machine's /usr/bin/sudo is a wrapper around ksudo
  if [[ $EUID -eq 0 ]]; then "$@"
  elif command -v ksudo >/dev/null; then ksudo "$@"
  else sudo "$@"; fi
}

confirm() {  # confirm "question": [y/N]; -y/--yes answers yes
  if [[ ${ASSUME_YES:-0} == 1 ]]; then return 0; fi
  local a
  read -rp "$1 [y/N] " a
  [[ ${a:-n} == [yY] ]]
}

# Strip -y/--yes from the arguments; sets ASSUME_YES and REST_ARGS for the caller.
parse_yes() {
  ASSUME_YES=0; REST_ARGS=()
  local a
  for a in "$@"; do
    case $a in
      -y|--yes) ASSUME_YES=1 ;;
      *) REST_ARGS+=("$a") ;;
    esac
  done
}

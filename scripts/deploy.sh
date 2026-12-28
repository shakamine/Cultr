#!/usr/bin/env bash
# Stream the committed release to an explicit SSH target.
set -euo pipefail
usage() {
  echo "Usage: bash scripts/deploy.sh SSH_ALIAS {live LIVE_URL [LIVE_URL ...] [--allow-local PORT] | acceptance}" >&2
  exit 2
}
target=${1-}
instance=${2-}
[[ $target =~ ^[A-Za-z0-9_][A-Za-z0-9_.@-]*$ ]] || usage
case "$instance" in
  live) bash "$(dirname "$0")/live-origins.sh" "${@:3}" >/dev/null || usage ;;
  acceptance) [[ $# == 2 ]] || usage ;;
  *) usage ;;
esac
# Only forward arguments validated above. The remote login shell need not be Bash.
install_args=$instance
for arg in "${@:3}"; do
  install_args+=" '$arg'"
done
release=$(git rev-parse --verify HEAD)
[[ $release =~ ^[a-f0-9]{40,64}$ ]]
# A staging directory keeps interrupted uploads separate from complete releases.
git archive "$release" | ssh -o BatchMode=yes "$target" "
  set -eu
  umask 077
  root=\$HOME/.local/share/cultr
  mkdir -p \"\$root/releases\"
  exec 9>\"\$root/install.lock\"
  flock 9
  stage=\$(mktemp -d \"\$root/releases/.upload.XXXXXX\")
  trap 'rmdir \"\$stage\" 2>/dev/null || true' EXIT
  if [ -d \"\$root/releases/$release\" ]; then
    cat >/dev/null
  else
    tar -xf - -C \"\$stage\"
    mv \"\$stage\" \"\$root/releases/$release\"
  fi
  cd \"\$root/releases/$release\"
  bash scripts/install-server.sh $install_args
"

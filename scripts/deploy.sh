#!/usr/bin/env bash
# Stream the committed release to an explicit SSH target.
set -euo pipefail
usage() {
  echo "Usage: bash scripts/deploy.sh SSH_ALIAS {live LIVE_URL | acceptance}" >&2
  exit 2
}
target=${1-}
instance=${2-}
live_url=${3-}
[[ $target =~ ^[A-Za-z0-9_][A-Za-z0-9_.@-]*$ ]] || usage
# Only interpolate a validated URL in the remote shell command.
case "$instance" in
  live) [[ $# == 3 && $live_url =~ ^https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~-]+)*/?$ ]] || usage ;;
  acceptance) [[ $# == 2 ]] || usage ;;
  *) usage ;;
esac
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
  bash scripts/install-server.sh $instance '$live_url'
"

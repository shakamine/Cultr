#!/usr/bin/env bash
# Stream the exact committed release to the lab host without forwarding GitHub credentials.
set -euo pipefail
target=${1:?Usage: bash scripts/deploy.sh SSH_ALIAS live_or_acceptance}
instance=${2:?Choose live or acceptance}
[[ $target =~ ^[A-Za-z0-9_.@-]+$ && $target != -* ]]
[[ $instance == live || $instance == acceptance ]]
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
  bash scripts/install-server.sh $instance
"

#!/usr/bin/env bash
# Shared by deploy.sh before SSH and install-server.sh before generating R code.
# The accepted arguments must also be safe inside single-quoted shell arguments.
set -euo pipefail

valid_port() {
  [[ $1 =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 ))
}

url_re='^(https?://([A-Za-z0-9.-]+|\[::1\]))(:([0-9]+))?(/[A-Za-z0-9._~-]+)*/?$'
origins=()
while (( $# )) && [[ $1 != --allow-local ]]; do
  [[ $1 =~ $url_re ]] || exit 2
  origin=${BASH_REMATCH[1]}
  port=${BASH_REMATCH[4]-}
  if [[ -n $port ]]; then
    valid_port "$port" || exit 2
    origin+=":$((10#$port))"
  fi
  origins+=("$origin")
  shift
done
(( ${#origins[@]} )) || exit 2
if (( $# )); then
  [[ $# == 2 ]] || exit 2
  valid_port "$2" || exit 2
  port=$((10#$2))
  origins+=("http://localhost:$port" "http://127.0.0.1:$port" "http://[::1]:$port")
fi
IFS=,
printf '%s\n' "${origins[*]}"

#!/usr/bin/env bash
# Only disposable containers and new Docker volumes. No host data or network.
set -euo pipefail
image=${1:-cultr:local}
previous=${2:-$image}
probe=$(dirname "$0")/image.R
primary= recovery= active= other=

cleanup() {
  for id in "$active" "$other"; do
    if [[ -n $id ]]; then docker rm -f "$id" >/dev/null; fi
  done
  for volume in "$primary" "$recovery"; do
    if [[ -n $volume ]]; then docker volume rm "$volume" >/dev/null; fi
  done
}
trap cleanup EXIT

test "$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.title"}}' "$image")" = Cultr
docker run --rm --pull=never --network none "$image" sh -ec '
  test -s /opt/cultr/LICENSE
  cd /usr/share/doc/cultr
  for notice in NOTICE.md Font-Awesome-*.txt Ubuntu-Font-*.txt shiny/LICENSE.note libuv-*/LICENSE; do
    test -r "$notice"
    test -s "$notice"
    test ! -w "$notice"
  done
  version=$(sed -n "s/.*Font Awesome Free \([0-9.]*\) by.*/\1/p" /opt/cultr-library/fontawesome/fontawesome/css/all.min.css)
  test -s "Font-Awesome-$version.txt"
'

start() {
  local tag=$1 volume=$2
  shift 2
  docker run --pull=never --network none -d --mount "type=volume,src=$volume,dst=/data" "$@" "$tag"
}
check() {
  docker exec -i "$1" Rscript --vanilla - "$2" < "$probe"
}
stop() {
  docker stop "$1" >/dev/null
  test "$(docker wait "$1")" = 0
  docker rm "$1" >/dev/null
}

primary=$(docker volume create)
active=$(start "$previous" "$primary")
check "$active" seed
stop "$active"
active=

active=$(start "$image" "$primary")
check "$active" verify
docker restart "$active" >/dev/null
check "$active" verify

# Only the standalone snapshot crosses into the independent instance.
recovery=$(docker volume create)
recovery_port=4333
other=$(start "$image" "$recovery" -e CULTR_TZ=Asia/Tokyo -e CULTR_PORT="$recovery_port" \
  -e CULTR_ORIGINS="http://127.0.0.1:$recovery_port")
docker exec "$active" cat /tmp/standalone.sqlite |
  docker exec -i "$other" sh -c 'umask 077 && cat > /tmp/standalone.sqlite'
check "$other" recover
check "$active" verify
stop "$other"
other=
stop "$active"
active=
echo "PASS: separate volumes, standalone recovery and clean shutdown."

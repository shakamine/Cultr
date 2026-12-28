#!/usr/bin/env bash
# Exercise deployment argument handling locally, without SSH or a live account.
set -euo pipefail
origins() { bash scripts/live-origins.sh "$@"; }
reject() {
  if origins "$@" >/dev/null; then
    echo "Unexpectedly accepted: $*" >&2
    exit 1
  fi
}

url=https://shiny.example.org/users/example/cultr/
primary=https://shiny.example.org
ip=http://192.168.1.20:3838
local_set='http://localhost:3838,http://127.0.0.1:3838,http://[::1]:3838'
[[ $(origins "$url") == "$primary" ]]
[[ $(origins "$url" "$ip/cultr/") == "$primary,$ip" ]]
[[ $(origins "$url" --allow-local 3838) == "$primary,$local_set" ]]
[[ $(origins "$url" "$ip/cultr/" --allow-local 3838) == "$primary,$ip,$local_set" ]]
[[ $(origins 'http://[::1]:3838/cultr/') == 'http://[::1]:3838' ]]
reject
reject --allow-local 3838
reject "$url" --allow-local
reject "$url" --allow-local 3838 --allow-local 4317
for port in 0 65536 -1 3838/path "3838'"; do
  reject "$url" --allow-local "$port"
done
for bad in 'http://host:65536' 'http://host:0' 'http://*' 'http://user@host' "http://host/'" "$url?x=1" "$url#x"; do
  reject "$url" "$bad"
done
echo "PASS: single and multiple live URLs, loopback origins and invalid arguments."

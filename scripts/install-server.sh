#!/usr/bin/env bash
# Called on the server, in an extracted release, with the deployment lock held.
set -euo pipefail
umask 077
instance=${1:?Choose live or acceptance}
case "$instance" in
  live) port=43838; location=cultr; idle=600; unit=cultr ;;
  acceptance) port=43839; location=acceptance; idle=12; unit=cultr-acceptance ;;
  *) exit 2 ;;
esac
root="$HOME/.local/share/cultr"
state="$root/$instance"
release=$(pwd -P)
# The wrapper, Shiny config and systemd unit below contain literal filesystem paths.
[[ $release =~ ^/[A-Za-z0-9_./-]+$ && $HOME =~ ^/[A-Za-z0-9_./-]+$ ]]
rbin=$(command -v R)
serverbin=$(command -v shiny-server)
runtime=$(Rscript --vanilla -e 'cat(R.version$platform, as.character(getRversion()), sep="-")')
lock=$(sha256sum renv.lock | cut -d' ' -f1)
lib="$root/libraries/$runtime/$lock"
mkdir -p "$state"/{data,logs,bookmarks,backups} "$lib" "$HOME/.config/systemd/user"
CULTR_LIBRARY="$lib" Rscript --vanilla scripts/setup.R
db="$state/data/cultures.sqlite"
if [[ -f $db ]]; then
  backup=$(mktemp "$state/backups/pre-update-XXXXXXXX.sqlite")
  sqlite3 -cmd '.timeout 5000' "$db" ".backup '$backup'"
  [[ $(sqlite3 "$backup" 'PRAGMA integrity_check') == ok ]]
fi
cat > "$state/r-worker.new" <<WRAPPER
#!/bin/sh
export R_LIBS_USER='$lib'
export CULTR_DB='$db'
export CULTR_PORT='$port'
export CULTR_TZ='America/New_York'
exec '$rbin' --vanilla "\$@"
WRAPPER
chmod 700 "$state/r-worker.new"
"$state/r-worker.new" --slave -e 'stopifnot(.libPaths()[1] == Sys.getenv("R_LIBS_USER"), requireNamespace("shiny", quietly=TRUE), requireNamespace("RSQLite", quietly=TRUE))'
mv "$state/r-worker.new" "$state/r-worker"
cat > "$state/server.conf.new" <<CONF
run_as $(id -un);
preserve_logs false;
log_file_mode 0600;
bookmark_state_dir $state/bookmarks;
server {
  listen $port 127.0.0.1;
  server_name 127.0.0.1 localhost;
  location /$location {
    app_dir $release;
    log_dir $state/logs;
    app_init_timeout 90;
    app_idle_timeout $idle;
  }
}
CONF
mv "$state/server.conf.new" "$state/server.conf"
unitfile="$HOME/.config/systemd/user/$unit.service"
cat > "$unitfile.new" <<UNIT
[Unit]
Description=Cultr $instance Shiny Server
[Service]
Type=simple
UMask=0077
Environment=R=$state/r-worker
Environment=LANG=C.UTF-8
ExecStart=$serverbin $state/server.conf
SuccessExitStatus=143
Restart=on-failure
RestartSec=3
[Install]
WantedBy=default.target
UNIT
mv "$unitfile.new" "$unitfile"
systemctl --user daemon-reload
if [[ $instance == live ]]; then systemctl --user enable "$unit.service"; fi
systemctl --user restart "$unit.service"
systemctl --user is-active "$unit.service"
echo "Cultr $instance listener: http://127.0.0.1:$port/$location/"

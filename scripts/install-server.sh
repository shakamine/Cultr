#!/usr/bin/env bash
# Called on the server, in an extracted release, with the deployment lock held.
set -euo pipefail
umask 077
instance=${1:?Choose live or acceptance}
case "$instance" in
  live)
    live_url=${2:?Supply the public HTTP or HTTPS URL of the live Cultr app.}
    [[ $live_url =~ ^(https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?)(/[A-Za-z0-9._~-]+)*/?$ ]] || {
      echo "Use an HTTP or HTTPS app URL without credentials, query or fragment." >&2; exit 2;
    }
    origin=${BASH_REMATCH[1]}
    ;;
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
mkdir -p "$state"/{data,backups} "$lib"
CULTR_LIBRARY="$lib" Rscript --vanilla scripts/setup.R
db="$state/data/cultures.sqlite"
if [[ -f $db ]]; then
  backup=$(mktemp "$state/backups/pre-update-XXXXXXXX.sqlite")
  sqlite3 -cmd '.timeout 5000' "$db" ".backup '$backup'"
  [[ $(sqlite3 "$backup" 'PRAGMA integrity_check') == ok ]]
  CULTR_LIBRARY="$lib" Rscript --vanilla scripts/check-db.R "$backup"
fi
if [[ $instance == live ]]; then
  public="$HOME/ShinyApps/cultr"
  sites="$state/sites"
  # A redeploy of the same release may change its trusted origin or R library.
  config=$(printf '%s\n' "$origin" "$lib" | sha256sum | cut -d' ' -f1)
  site="$sites/${release##*/}-$config"
  mkdir -p "$sites"
  if [[ -e $public || -L $public ]]; then
    [[ -L $public && $(readlink "$public") == "$sites/"* ]] || {
      echo "Existing Cultr app directory is unmanaged." >&2; exit 1;
    }
  fi
  if [[ ! -d $site ]]; then
    stage=$(mktemp -d "$sites/.build-XXXXXXXX")
    ln -s "$release/src" "$stage/"
    cat > "$stage/.Rprofile" <<PROFILE
.libPaths(c("$lib", .libPaths()))
PROFILE
    cat > "$stage/app.R" <<APP
if (normalizePath(dirname(getNamespaceInfo("shiny", "path"))) != normalizePath("$lib") &&
    normalizePath(getNamespaceInfo("shiny", "path")) != normalizePath(file.path("$lib", "shiny")))
  stop("The Shiny worker must use the pinned Cultr library.")
.libPaths(c("$lib", .libPaths()))
Sys.setenv(CULTR_DB = "$db", CULTR_ORIGINS = "$origin")
source("$release/app.R", local = TRUE)\$value
APP
    mv "$stage" "$site"
  fi
  touch "$site/restart.txt"
  tmp_link=$(mktemp -d "$state/.publish-XXXXXXXX")
  ln -s "$site" "$tmp_link/cultr"
  mv -Tf "$tmp_link/cultr" "$public"
  rmdir "$tmp_link"
  echo "Cultr live URL: ${live_url%/}/"
  exit 0
fi
mkdir -p "$state"/{logs,bookmarks} "$HOME/.config/systemd/user"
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
systemctl --user restart "$unit.service"
systemctl --user is-active "$unit.service"
echo "Cultr $instance listener: http://127.0.0.1:$port/$location/"

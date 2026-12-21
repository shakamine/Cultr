# Database recovery

Cultr 6 requires schema 3. For a Cultr 5 backup (schema 2), [run the offline converter included in Cultr 6](upgrade.md) and restore the verified output. Keep the original backup for rollback with Cultr 5. Always run the file utilities from the version matching the database.

For routine backups and restores, use **Options → Backup & restore** in Cultr. The steps below cover file-level recovery when the app cannot start and the managed deployment used in the [M4 drills](checks.md#m4-operational-drills).

## Back up and restore to a separate database

From the checkout on the host holding the DB, use Python 3 and an existing private backup directory on local disk. Set `CULTR_DB` to the actual source file. The example uses the managed deployment paths. Substitute the actual database and backup paths for your installation.

```sh
export CULTR_DB="$HOME/.local/share/cultr/live/data/cultures.sqlite"
backup_dir="$HOME/.local/share/cultr/live/backups"
mkdir -p -m 700 "$backup_dir"
snapshot="$backup_dir/manual-$(date -u +%Y%m%dT%H%M%SZ).sqlite"
python3 scripts/copy-db.py backup "$CULTR_DB" "$snapshot"
restore_dir=$(mktemp -d)
python3 scripts/copy-db.py restore "$snapshot" "$restore_dir/restored.sqlite"
```

The copy utility includes committed WAL changes, verifies SQLite integrity and foreign keys, and requires a new destination for either operation. Test a restore by starting a separate worker with `CULTR_DB` set to the restored file and a free `CULTR_PORT`. Retain the original backup for repeat restores.

### Return a recovered DB to service

Choose the snapshot by its backup time and the last expected operation receipt. Writes after that time require reconciliation. For local recovery, stop the worker and restore into a new file in a persistent directory. Set `CULTR_DB` to that file and run `Rscript --vanilla scripts/run.R` at the usual port. Verify inventory, history and a known request ID before resuming entry.

### Preserve backup history and AI settings

The in-app restore keeps these two stores in place. A standalone snapshot contains only the culture database. Changing its path or replacing its directory leaves the following data at the old location.

- `<CULTR_DB>.backups/` contains the backup files, catalog and automatic backup settings. Keep the directory together.
- `<CULTR_DB>.ai.sqlite` contains shared model and profile settings when configured. The AI connection file and credentials are managed separately on the server.

With all workers stopped, copy the healthy stores alongside the restored database using its new filename as the prefix. Keep any SQLite journals with their own database. Never attach journals from the old culture database to the restored snapshot. If either store is missing or damaged, keep the original for recovery and check the new defaults before resuming work.

## Managed server recovery

For a Cultr 5 to 6 upgrade, follow the [managed switch](upgrade.md#managed-shiny-server). The commands below restore data for the currently installed version.

These commands assume the symlink layout created by [install-server.sh](../../scripts/install-server.sh). A direct checkout under `~/ShinyApps` has a different layout.

For the shared server, the live wrapper expects `~/.local/share/cultr/live/data/cultures.sqlite`. Use a maintenance window. Close Cultr tabs, pause MCP writers and hold the same deployment lock as the installer. In one Bash session on the server, prepare the recovery beside the live data on the same filesystem. Set `snapshot` to the selected backup's absolute path.

```bash
set -eu
umask 077
root="$HOME/.local/share/cultr"
state="$root/live"
public="$HOME/ShinyApps/cultr"
exec 9>"$root/install.lock"
flock -n 9
site=$(readlink -f "$public")
test -L "$public"
test "$(dirname "$site")" = "$state/sites"
release=$(dirname "$(readlink -f "$site/src")")
work=$(mktemp -d "$state/recovery-XXXXXXXX")
mkdir "$work/recovered"
python3 "$release/scripts/copy-db.py" restore "${snapshot:?Select a backup}" "$work/recovered/cultures.sqlite"
CULTR_LIBRARY=$(Rscript --vanilla -e 'source(path.expand("~/ShinyApps/cultr/.Rprofile")); cat(.libPaths()[1])')
(cd "$release" && CULTR_LIBRARY="$CULTR_LIBRARY" Rscript --vanilla scripts/check-db.R "$work/recovered/cultures.sqlite")
mv -T "$public" "$work/published-link"
```

Allow existing Cultr sessions to drain after withdrawing the route. In the same shell, run the following check. Repeat it if handles are listed. Investigate any inspection errors before proceeding.

```bash
command -v lsof
rc=0
lsof -nP +D "$state/data" >"$work/open-handles" 2>"$work/inspection-errors" || rc=$?
cat "$work/open-handles" "$work/inspection-errors"
```

Proceed when `rc` is 1 (no matches) and both files are empty. The following steps copy the companion stores into the fresh recovery directory before switching, leaving the original directory intact for rollback. Check available space for the backup files first. Omit a damaged store and its journals from the copy.

```bash
test "$rc" -eq 1
test ! -s "$work/open-handles"
test ! -s "$work/inspection-errors"
for extra in "$state/data/cultures.sqlite".{backups,ai.sqlite,ai.sqlite-wal,ai.sqlite-shm,ai.sqlite-journal}; do
  if [ -e "$extra" ]; then
    cp -a -- "$extra" "$work/recovered/"
  fi
done
mv -T "$state/data" "$work/before-recovery"
mv -T "$work/recovered" "$state/data"
touch "$site/restart.txt"
mv -T "$work/published-link" "$public"
```

Confirm the expected culture and vial balances, one history chain and a known receipt via `get_operation_result`. Check **Backup & restore** for prior copies and the expected schedule, and **AI settings** for the saved profiles if configured. Release the lock with `flock -u 9` on the server and resume entry. Retain the backup and the pre-recovery directory until reconciliation is complete.

If the switch is interrupted, inspect the three directory locations before continuing. To revert a failed check, withdraw the Cultr link again if published, drain its workers, move the replacement data aside, return the retained directory to `$state/data` and republish the saved link. For a release rollback across a schema change, pair the earlier release with its matching pre-update backup.

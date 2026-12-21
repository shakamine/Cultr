# Upgrading from Cultr 5 to Cultr 6

**New installation?** [Start Cultr 6](setup.md) with a new database path or an empty Docker volume. Cultr creates schema 3 automatically.

**Existing logbook?** The [offline converter](../../scripts/upgrade-db.R) creates a new schema 3 database from a standalone Cultr 5 backup (schema 2). Starting Cultr or restoring a file never converts it. If you have a Cultr 4 backup, first use the converter shipped with Cultr 5 to create a schema 2 file.

## What changes

Conversion removes **Observation scope** (`scope`), **Vessels observed** (`sampled_quantity`) and **Value basis** (`value_basis`) from the observations table. The group size at observation, readings, dates, notes, corrections, inventory, plans, links and committed requests remain intact. Historical entries may still mention the retired fields. Old observation plan counts are ignored. Recreate uncommitted previews.

A standalone backup excludes the [backup catalog, automatic backup settings and shared AI preferences](recovery.md#preserve-backup-history-and-ai-settings). Keep those stores and any external credentials separately.

## Prepare the backup

1. Rehearse on a copy first. Before the final backup, finish outstanding work and pause new entries from all browsers and MCP clients.
2. In Cultr 5, choose **Options → Backup & restore → Back up now**, then **Download** in **Backup history**. Alternatively, use the [backup command](recovery.md#back-up-and-restore-to-a-separate-database) from your Cultr 5 installation.
3. Stop the old workers. Keep the original installation, database, companion stores and backup for rollback. Choose a private local destination with room for a working copy and the new file. The filesystem must support hard links.

## Convert a standalone backup

### Using R

[Set up Cultr 6](setup.md) in a separate directory. From that directory, replace `BACKUP.sqlite` with the backup path and `NEW.sqlite` with a new destination path.

```sh
Rscript --vanilla scripts/upgrade-db.R BACKUP.sqlite NEW.sqlite
Rscript --vanilla scripts/check-db.R NEW.sqlite
```

### Using Docker

Leave the Cultr 5 image and volume in place. From the Cultr 6 directory, build with a separate tag (`cultr:6` in this example). Mount a private directory containing the standalone `backup.sqlite` read-only. The container user (UID 10001) needs read access. Replace `/path/to/backups` with that directory and choose an unused volume name.

```sh
docker build --platform linux/amd64 -t cultr:6 .
docker run --rm --network none -v /path/to/backups:/input:ro -v cultr-v6-data:/data cultr:6 Rscript --vanilla scripts/upgrade-db.R /input/backup.sqlite /data/cultr.sqlite
docker run --rm --network none -v cultr-v6-data:/data cultr:6 Rscript --vanilla scripts/check-db.R /data/cultr.sqlite
```

## Verify and switch

Wait for conversion and verification to succeed. The converter opens a temporary copy, checks the schema, integrity, references and JSON, then writes the verified database without replacing an existing file. If it reports a journal or WAL file, obtain a standalone backup again. Never remove journals to force conversion. After an interruption, retry with a new destination. Treat any leftover `.cultr-upgrade-*` directory as sensitive.

For a live upgrade, keep writes paused until verification is complete.

1. If you need the backup catalog or AI preferences, [copy the companion stores](recovery.md#preserve-backup-history-and-ai-settings) alongside the new database while both instances are stopped. Leave the original journals with the original database.
2. For direct R or a manually configured Shiny Server, set `CULTR_DB` to the new file and start Cultr 6. For Docker, use the new tag and volume in the [startup command](container.md#local-start). For an installation managed by `scripts/deploy.sh`, follow the [managed switch](#managed-shiny-server) instead.
3. Check active groups, vial counts, History, a corrected reading and a linked plan. Verify the backup schedule and any AI profiles. Resume writes only after the checks pass.

To restore a single old backup into an existing Cultr 6 logbook, convert it first, then use **Options → Backup & restore → Restore from file** with the verified output. Check the comparison before replacing the current data. An older catalog entry can be downloaded and converted the same way.

### Managed Shiny Server

The [Git deployment script](setup.md#optional-deployment-from-git) sets a fixed database path. A shell override of `CULTR_DB` has no effect. The installer checks the database before publishing the new application.

1. Keep the route closed to users and MCP clients. Follow the [managed recovery precautions](recovery.md#managed-server-recovery) to save the current `~/ShinyApps/cultr` link and drain the old workers. Keep the deployment lock while switching data. Skip the same-version restore and republish commands.
2. Retain the complete old `~/.local/share/cultr/live/data` directory under a separate name. Put the verified schema 3 database at `~/.local/share/cultr/live/data/cultures.sqlite` in a fresh private directory owned by the server account. Copy any required companion stores there. Keep the old link withdrawn.
3. Release the lock before running `scripts/deploy.sh` from the committed Cultr 6 checkout. The script acquires the same lock and publishes the new link. Check the installation before reopening access.

If deployment or verification fails, withdraw the new link if present. With the lock held and workers stopped, set aside the new directory, return the original directory to `live/data` and restore the saved Cultr 5 link together. Verify the old installation before reopening access.

## Roll back

Stop Cultr 6. Restart Cultr 5 with its original database and companion stores or use [a separate restore](recovery.md#back-up-and-restore-to-a-separate-database) of the untouched schema 2 backup with Cultr 5. For Docker, use the old image and old volume together. Cultr 5 cannot open schema 3. Keep the newer database and reconcile any entries made after the switch before resuming work.

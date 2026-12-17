# Upgrading a Cultr 4 database to Cultr 5

Cultr 5 includes an [offline converter](../../scripts/upgrade-db.R) that creates a **new format 2 file** from a standalone format 1 backup made by Cultr 4.1.1 through 4.4.0. Shiny startup and restore accept only format 2 and never convert files automatically.

## Convert a standalone backup

[Set up Cultr 5](setup.md) in a separate directory. If you already have a standalone backup, skip to step 2. Conversion requires no older application, intermediate release or Git history.

1. For a live installation, rehearse with disposable data first. Pause Shiny and MCP writes before the final backup. In Cultr 4, choose **Options → Backup & restore → Back up now**, then **Download** in **Backup history**. Alternatively, use the [backup command](recovery.md#back-up-and-restore-to-a-separate-database) from your existing Cultr 4 installation. Keep the original installation and database intact.
2. Choose a private local directory with space for a working copy and the converted file. The destination filesystem must support hard links. Use a new filename with no existing database or SQLite journals.
3. From the Cultr 5 directory, replace `BACKUP.sqlite` and `NEW.sqlite` with the full paths to your backup and destination. Run the converter, then check its output.

```sh
Rscript --vanilla scripts/upgrade-db.R BACKUP.sqlite NEW.sqlite
Rscript --vanilla scripts/check-db.R NEW.sqlite
```

The converter opens only a temporary copy of the input in SQLite. It rejects WAL databases and backups with journal files. Never remove journals to force conversion. The converter checks the format, full schema, integrity, references and JSON. It publishes the verified file without overwriting an existing destination.

The new file preserves IDs, event order, corrections, balances, plans and committed operations with their drafts and receipts. It omits uncommitted previews. Groups and stocks start as adherent, volumes are empty and percentages retain their original and corrected values.

If an earlier partial Passage lacks a label recipient ID, the converter checks the original receipt. Missing or ambiguous evidence stops conversion. Keep the source and try a verified backup containing that receipt. Avoid guessing from current labels as they may have been reused. If interrupted, keep the backup and retry with a new output filename. A forced process exit may leave a private `.cultr-upgrade-*` working directory. Treat it as sensitive and never use its files for recovery.

## Verify and switch

Wait for both commands to succeed. To recover a single older backup in Cultr 5, choose **Options → Backup & restore → Restore from file** and select the verified output. Follow the same procedure for a downloaded format 1 entry from an older backup catalog.

For a live upgrade, keep writes paused until verification is complete.

1. Rehearse a backup and restore on a separate worker with disposable data before changing the active installation.
2. With all workers stopped, [copy the backup catalog and AI settings](recovery.md#preserve-backup-history-and-ai-settings) alongside the converted file. Keep the old culture database journals with the old database.
3. Point `CULTR_DB` at the converted database and start Cultr 5. Check group and vial counts, History, a corrected reading, a linked plan and a known request via `get_operation_result`. Check the backup schedule and AI profiles. Recreate unsaved previews. Resume writes only after the checks pass.
4. If a check fails, stop Cultr 5 and restart Cultr 4 with its unchanged database and companion stores. Cultr 4 cannot open the converted file. Keep the newer copy for investigation. Reconcile any writes made after the switch before returning to routine entry.

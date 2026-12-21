# Run Cultr with Docker

Build the Docker image (beta) locally from the [Dockerfile](../../Dockerfile). Cultr does not distribute prebuilt images. The tested platform is Linux AMD64. You can also [run Cultr directly in R or on Shiny Server](setup.md).

## Local start

**Upgrading from Cultr 5?** [Convert a backup](upgrade.md#using-docker) before starting a container. Keep the original image tag and volume for rollback.

From the [repository root](../../README.md#setup), build the image and give it the local tag `cultr:6`. The build downloads dependencies. Startup works offline.

```sh
docker build --platform linux/amd64 -t cultr:6 .
docker run --rm -p 127.0.0.1:4317:4317 -v cultr-v6-data:/data cultr:6
```

[Current cultures](http://127.0.0.1:4317/) should load with an empty list on a new volume. Check the lab time zone under **Options**. The [MCP endpoint](mcp.md) shares the same port at `http://127.0.0.1:4317/mcp`. Both interfaces can change records. Cultr has no built-in login. The example publishes the port only on this computer.

## Data and updates

The named volume `cultr-v6-data` survives container removal. Reuse it for the same logbook. Use a different, empty volume for a demo.

**Keep the database inside a persistent mount.** For a custom filename, add `-e CULTR_DB=/data/lab.sqlite` to the example above. With `--rm`, stopping the container deletes any records, local backups and AI preferences stored outside persistent mounts.

The process runs as `cultr` (UID and GID 10001). If mounting an existing folder, mount the whole directory on a writable local filesystem. The container user needs write access to the directory and must own the database and any existing backup catalog (`catalog.db`) to set their permissions.

| Default path | Contents |
| --- | --- |
| `/data/cultr.sqlite` and its SQLite side files | Records, plans and operation receipts |
| `/data/cultr.sqlite.backups/` | Backup generations, catalog and automatic backup settings |
| `/data/cultr.sqlite.ai.sqlite` | Optional shared model and profile preferences |

Before updating, download a standalone backup from **Options → Backup & restore**. For a Cultr 5 database, [convert the backup into a new volume](upgrade.md#using-docker) before starting Cultr 6. Keep the old volume and image for rollback.

For updates within the same schema, stop the old container before starting its replacement with the same volume and `CULTR_DB` path. A [standalone restore](recovery.md#preserve-backup-history-and-ai-settings) keeps the receiving instance's backup history and AI preferences.

## Settings

Pass overrides with `-e NAME=value` before the image tag in `docker run`. File paths refer to locations inside the container.

| Variable | Default | Purpose |
| --- | --- | --- |
| `CULTR_TZ` | `America/New_York` | Lab time zone, for example `Asia/Tokyo`. |
| `CULTR_DB` | `/data/cultr.sqlite` | Database file. The backup directory and AI preferences follow this path. |
| `CULTR_HOST` | `0.0.0.0` | Listening address inside the container. |
| `CULTR_PORT` | `4317` | Internal port for Shiny and MCP. |
| `CULTR_ORIGINS` | HTTP on `127.0.0.1` and `localhost` at `CULTR_PORT` | Comma-separated browser origins including scheme and any nonstandard port. Omit paths and trailing slashes. |
| `CULTR_AI_CONFIG` | Unset | Path to a readable [API connection file](openai-compatible-api.md). Ask Cultr is off by default. MCP works independently. |
| `CULTR_AI_LOG_DIR` | Unset | Existing writable directory for [optional server logs](openai-compatible-api.md#optional-server-logging). Logging is off by default. |
| `CULTR_AI_LOG_DAYS` | `30` | Number of days to keep server logs when enabled. |

For a different **browser port**, pair `-p 127.0.0.1:8080:4317` with `-e CULTR_ORIGINS=http://127.0.0.1:8080`. The internal port stays at 4317.

For **Ask Cultr**, supply the connection file and any key variables at runtime. The API address must be reachable from the container. Keep credentials out of the image.

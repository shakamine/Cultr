# Starting Cultr

For a new installation, Cultr 6 creates a schema 3 database on first use. If you use Cultr 5, set up Cultr 6 in a separate directory and [convert a standalone backup](upgrade.md) before starting the app. Keep the old installation and database together for rollback.

The [Docker image](container.md) includes R and its packages. The steps below cover direct R and Shiny Server installations.

## R environment

Use R 4.6.x. From the [project root](../../README.md#setup) on the computer that runs R, install the packages from [CRAN](https://cran.r-project.org) with `Rscript --vanilla scripts/setup.R`. Repeat this after changing R or [renv.lock](../../renv.lock).

Some pinned versions may need to be compiled from source. Common prerequisites include [Rtools](https://cran.r-project.org/bin/windows/Rtools/) on Windows, [Command Line Tools for Xcode](https://cran.r-project.org/bin/macosx/) on macOS, or a compiler toolchain, GNU make and development headers for libcurl, libuv and zlib on Linux.

[Setup](../../scripts/setup.R) restores the pinned packages into `.local/library/<platform>/<R major.minor>`. To use a different library, set `CULTR_LIBRARY` to the same absolute path during setup and startup.

## Starting R directly

`Rscript --vanilla scripts/run.R` loads the project library and starts [app.R](../../app.R). It listens on `127.0.0.1:4317` by default. `CULTR_HOST` and `CULTR_PORT` set the listening address and port. Browser origins are configured separately.

The app listens on the computer running R. To work from both a computer and a phone, open the same hosted Cultr instance in each browser.

## Shiny Server user directories

Cultr has no built-in user login. Limit access to trusted users and devices because both the web app and MCP can change shared records. See [Access to a logbook](../../SECURITY.md#access-to-a-logbook) for the trust boundary and private reporting instructions.

Check the [Shiny Server configuration](https://docs.posit.co/shiny-server/) for the account running R. With `user_apps` or `user_dirs` and `run_as :HOME_USER:`, the directory owner runs the app. For example, as that user on the server, run the following once.

```sh
cd ~/ShinyApps/Cultr
Rscript --vanilla scripts/setup.R
```

Shiny Server starts R in the app directory. The worker needs the project library **before Shiny loads**. With [R startup profiles](https://stat.ethz.ch/R-manual/R-devel/library/base/html/Startup.html) enabled, add this to the app directory's `.Rprofile`. Replace the origin with the scheme, host and optional port that users see, without a path or trailing slash.

```r
local({
  source("scripts/library.R", local = TRUE)
  use_cultr_library()
})
Sys.setenv(
  CULTR_ORIGINS = "https://shiny.example.org",
  CULTR_DB = path.expand("~/.local/share/cultr/cultr.sqlite")
)
```

If the server runs apps under a shared account, ask the administrator to provision a library readable by that account and a separate writable database directory for each installation. If app profiles are disabled, configure the worker's R library path and environment before launch. Restart the worker after changes.

### Optional deployment from Git

If the managed installation runs Cultr 5, [switch the database during maintenance](upgrade.md#managed-shiny-server) before deploying Cultr 6.

For a Linux server using the per-user layout above, [deploy.sh](../../scripts/deploy.sh) transfers the committed revision over SSH. The remote account needs a `~/ShinyApps` directory and Bash, R, tar, flock, sha256sum, sqlite3 and shiny-server on its path. The acceptance worker also uses a systemd user service. Supply the full app URL, including its path.

```sh
bash scripts/deploy.sh my-server live https://shiny.example.org/users/example/cultr/
```

To reach the same logbook by hostname, LAN address and local loopback, list the app URLs and put `--allow-local PORT` last.

```sh
bash scripts/deploy.sh my-server live \
  https://shiny.example.org/users/example/cultr/ \
  http://192.168.1.20:3838/users/example/cultr/ \
  --allow-local 3838
```

Each deployment replaces the allowed origins for Shiny and MCP. Cultr uses the scheme, host and port from each URL. The example also allows `http://localhost:3838`, `http://127.0.0.1:3838` and `http://[::1]:3838`. Use the app path on each address. The server or proxy must already listen on the requested addresses and route them to Cultr. Browser preferences and chat history are separate for each origin.

The [installer](../../scripts/install-server.sh) manages the `~/ShinyApps/cultr` link and keeps data and releases under `~/.local/share/cultr`. Check the destination and take a backup before updating an existing installation. For an isolated test worker, follow the [server checks](checks.md#optional-server-checks).

## Data and time zone

- `CULTR_DB` selects a SQLite file. The default is `file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite")`. All sessions using the same file share the same records. The R process needs write access to the parent directory for SQLite journals and backups. Use persistent storage outside the checkout and avoid synchronized folders.
- `CULTR_TZ` sets the lab's IANA time zone. The default is `America/New_York`.

## Optional AI connections

Follow the [OpenAI-compatible API setup guide](openai-compatible-api.md) to configure a local or hosted model, pass credentials to R and test record lookup with a separate demo. **Ask Cultr** and **AI settings** appear only with a valid `CULTR_AI_CONFIG`. MCP works independently.

## Demo database

To try Cultr with fictional records and plans, use a separate database. Both options below use today's date in the configured lab time zone. Dates stay fixed after generation.

- **Create a separate file with R.** Run `Rscript --vanilla scripts/demo.R` from the project root. Set `CULTR_DB` to the absolute path of the resulting `.local/demo.sqlite` before starting Cultr. You can pass a new file path to the script. It refuses to overwrite an existing file.
- **Load sample data in the app.** This replaces **the entire database for all users**. In a test installation, choose **Options → Backup & restore → Reset current data → Load demo data**. Cultr asks twice for confirmation and verifies a **Before reset** backup before replacing the data.

Try **H11 → History → Reuse in Plans** or **C02 → Compare**. Generate a fresh demo to bring the plans back to the current week.

# Starting Cultr

For an existing Cultr 4 installation, set up Cultr 5 in a separate directory and [convert a backup with its offline script](upgrade.md) before starting the app. Keep the old installation and database together for rollback.

Run the [setup command](../../README.md#setup) once from the checkout on the machine that runs R. Repeat it after changing R or [renv.lock](../../renv.lock). Setup needs CRAN access and may need build tools and development headers on Linux, including libcurl when building the R package `curl` from source.

[Setup](../../scripts/setup.R) restores the pinned packages into `.local/library/<platform>/<R major.minor>`. To use a different library, set `CULTR_LIBRARY` to the same absolute path during setup and startup.

## Starting R directly

`Rscript --vanilla scripts/run.R` loads the project library and starts [app.R](../../app.R). The default port is 4317. Set `CULTR_PORT` to change it.

The launcher listens on the computer running R. To work from both a computer and a phone, open the same hosted Cultr instance in each browser.

## Shiny Server user directories

Cultr has no built-in user login. Limit access to trusted users and devices because both the web app and MCP can change shared records.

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

For a Linux server using the per-user layout above, [deploy.sh](../../scripts/deploy.sh) transfers the committed revision over SSH. The remote account needs Bash, R, tar, flock, sha256sum, sqlite3 and shiny-server on its path. The acceptance worker also uses a systemd user service. Set the live URL to the full address of the published app, including its path. The installer derives the browser origin from it.

```sh
bash scripts/deploy.sh my-server live https://shiny.example.org/users/example/cultr/
```

The [installer](../../scripts/install-server.sh) manages the `~/ShinyApps/cultr` link and keeps data and releases under `~/.local/share/cultr`. Check the destination and take a backup before updating an existing installation. For an isolated test worker, follow the [server checks](checks.md#optional-server-checks).

## Data and time zone

- `CULTR_DB` selects a SQLite file. The default is `file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite")`. All sessions using the same file share the same records. The R process needs write access to the parent directory for SQLite journals and backups. Use persistent storage outside the checkout and avoid synchronized folders.
- `CULTR_TZ` sets the lab's IANA time zone. The default is `America/New_York`.

## Optional AI connections

Follow the [OpenAI-compatible API setup guide](openai-compatible-api.md) to configure a local or hosted model, pass credentials to R and test record lookup with a separate demo. **Ask Cultr** and **AI settings** appear only with a valid `CULTR_AI_CONFIG`. MCP works independently.

## Demo database

To try Cultr in a separate database, run `Rscript --vanilla scripts/demo.R` from the checkout. Set `CULTR_DB` to the absolute path of the resulting `.local/demo.sqlite` before starting the app. You can pass a new file path to the script. It refuses to overwrite an existing file.

The script and [Load demo data](../../README.md#demo) both use today's date in the configured lab time zone. Dates stay fixed after generation. Generate a fresh demo to bring the plans back to the current week.

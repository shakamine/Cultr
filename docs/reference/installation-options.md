# M24 · Cultr container image

The [Linux container image](container.md) includes the same Cultr application, SQLite storage, MCP endpoint and optional Ask Cultr integration as a [direct R or Shiny Server installation](setup.md). The build and test workflow uses Docker Engine on Ubuntu. On Windows, the development environment uses [Ubuntu under WSL 2](https://ubuntu.com/wsl/docs/latest/howto/install-ubuntu-wsl2/).

## Image interface

- Start one non-root Shiny process. Listen on container port `4317` by default. The web UI and MCP share this port. Keep the loopback default for [direct startup](../../scripts/run.R).
- Store the database under `/data` by default. Keep its SQLite side files, backup directory and optional AI settings together on a writable local filesystem. [SQLite WAL](https://sqlite.org/wal.html) requires database clients on the same host.
- Preserve existing settings for the database, lab time zone, browser origins, optional API connections and server logging. An API address is resolved from the running Shiny process. Keep credentials, private configuration and logs outside the image.
- Include only Cultr runtime files, required libraries and notices. Never install packages on application startup. The image must start without a provider account, AI configuration or network access for package restoration.

## Implementation sequence

### M24-1 · Build and run the image

The [Dockerfile](../../Dockerfile) pins Rocker R 4.6.2 by digest. A separate stage runs [setup.R](../../scripts/setup.R) to restore and verify [renv.lock](../../renv.lock) without [links to a build-only cache](https://rstudio.github.io/renv/articles/docker.html). Application edits reuse that layer. The [build context](../../.dockerignore) includes only the setup and runtime inputs.

Run the [offline check](checks.md#container-image) on Linux AMD64. The image starts as `cultr` (UID 10001) and defaults to `/data/cultr.sqlite`. Mount writable storage at `/data` to retain data across container replacement.

### M24-2 · Verify persistence and updates

The [replacement check](checks.md#container-image) verifies the [persistent stores](container.md#data-and-updates) across same-format updates and restores a standalone backup on an independent volume. Follow the [database upgrade policy](../data_dictionary.md#database-upgrades) for format changes.

### M24-3 · Verify application features and document the image

The [image guide](container.md) covers local startup, data permissions and settings. [Local verification](../verification.md#container-image) covered Chrome, backup transfers, time zones, origins, MCP and Ask Cultr with a simulated API.

### M24-4 · Prepare distribution

The [local release rehearsal](../verification.md#container-image) covers Linux AMD64. The [image notices](../../docker/NOTICE.md) are installed under `/usr/share/doc/cultr`. The [candidate checks](checks.md#image-release-candidate) also inspect older layers that a running container can no longer see.

#### Proposed release tags

Use [GitHub Container Registry](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) under `ghcr.io/shakamine/cultr`. Match the application version to the source tag, for example `v5.7.0` in Git and `:5.7.0` for the image. Use `:5.7.0-r2` for a second packaging build of the same application. Keep existing tags fixed, omit `latest` and record the registry digest for each release. These names are examples. The [local guide](container.md) builds from source.

#### Before distribution

1. Build from a clean, identified revision. Record the application version, Git revision, platform, base index and platform manifest digests. Validate Linux ARM64 separately before adding it to a [multi-platform image](https://docs.docker.com/build/building/multi-platform/).
2. Review the inventory, image history, build provenance and licenses. Include the original notices, embedded assets and native libraries. Check new source archives for notices that R installation omits. The Dockerfile extracts the current set from the builder.
3. Collect the matching Cultr build inputs, Rocker scripts, R source with recommended packages, additional CRAN archives and Ubuntu source packages including patches. Match the source names and versions in every layer against signed package indexes, using [Ubuntu snapshots](https://snapshot.ubuntu.com/) for superseded versions. Verify archive checksums and the files listed by each `.dsc`. Include required build and relinking materials. Check the [license terms](#r-and-package-licenses) for each component.
4. Provide corresponding source downloads with the binaries and verify access as a recipient. Keep a release manifest with checksums and retrieval instructions. Check [package visibility](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility) separately from repository visibility. Test the published digest on a clean host before recommending it.

**Open checks for the first release.** Clarify how [Canonical's redistribution policy](https://canonical.com/legal/intellectual-property-policy) applies to the Ubuntu-based Rocker image. The policy also preserves rights under individual open-source licenses. In the [fs 2.1.0 source](https://cran.r-project.org/src/contrib/fs_2.1.0.tar.gz), `DESCRIPTION` declares MIT while `inst/COPYRIGHTS` refers to GPLv3. Both notices are retained. Resolve the discrepancy and verify the complete source delivery route before distributing the image.

## Dependency findings

- [Setup](../../scripts/setup.R) bootstraps `renv` 1.3.0 from the [CRAN cloud mirror](https://cran.r-project.org/mirrors.html), restores [renv.lock](../../renv.lock) and checks every pinned version. The lock records R 4.6.1. The supported line is R 4.6.x. The Windows test used R 4.6.2.
- The lock has **40 packages**, including **24** marked `NeedsCompilation: yes`. The tested Windows library contained 24 DLLs. Linux builds need a compiler toolchain, GNU make, zlib, [libcurl](https://cran.r-project.org/web/packages/curl/index.html) and [libuv or CMake](https://cran.r-project.org/web/packages/fs/index.html) among other build dependencies.
- On the review date, the current R 4.6 binary indexes for [Windows x64](https://cran.r-project.org/bin/windows/contrib/4.6/), [Apple silicon](https://cran.r-project.org/bin/macosx/sonoma-arm64/contrib/4.6/) and [Intel Mac](https://cran.r-project.org/bin/macosx/big-sur-x86_64/contrib/4.6/) each matched **33 of 40** exact pins. The same seven differed on all three. The listings change over time.

| Pins absent from those current binary listings | First-run impact on a clean machine |
| --- | --- |
| RSQLite 3.53.3, sass 0.4.10, vctrs 0.7.3 | Native code. A source restore may require Windows Rtools or macOS build tools. |
| DBI 1.3.0, otel 0.2.0, renv 1.3.0, shiny 1.14.0 | No compiled code in the packages themselves. Setup already retrieves the pinned renv source. |

The comparison used the version fields in each `PACKAGES.gz` index and checked the repository directory listings. It does not rule out a cached binary or another repository. [renv can fall back to source](https://rstudio.github.io/renv/articles/package-install.html). A fresh restore and a repeat launch with the network unavailable are separate acceptance checks.

Keep exact versions for the container build. Put native compilation tools in the build environment. Recheck the lock when changing the base image or adding an architecture.

## Earlier feasibility study · Bundled R

A desktop bundle would need testing and maintenance for each OS and architecture, including the [Windows download and signing experience](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation).

The [CRAN macOS builds](https://cran.r-project.org/bin/macosx/) differ by CPU and install an [R framework](https://cran.r-project.org/doc/manuals/r-release/R-admin.html). A normal public Mac app download should budget for [Developer ID and notarization](https://support.apple.com/en-us/102445), including its nested binaries. [Apple Developer Program](https://developer.apple.com/programs/enroll/) membership is normally USD 99 per year, with possible institutional waivers. A signed Windows build can still trigger a reputation warning. [AppImage guidance](https://docs.appimage.org/reference/best-practices.html) explains the Linux compatibility burden.

### Windows feasibility trial

On Windows x64, a temporary folder with spaces held a copy of R 4.6.2, the pinned package directories and the tracked runtime files. The trial restricted PATH, excluded site and user libraries, checked that R home and both library paths resolved inside the copy, verified all 40 package versions and ran [the usual startup script](../../scripts/run.R) with a disposable database. The Shiny page returned HTTP 200, MCP listed eight tools and SQLite `quick_check` returned `ok`. The process stopped and the temporary copy was removed.

| Uncompressed trial files | MiB |
| --- | ---: |
| R runtime tree including standard libraries and documentation | 185.66 |
| Pinned library | 84.07 |
| App, scripts, license and lockfile | 1.45 |
| **Total** | **271.18** |

This supports [CRAN's Windows relocation guidance](https://cran.r-project.org/bin/windows/base/rw-FAQ.html). The machine already had R installed. A clean Windows machine, an offline install, signed downloads, updates and rollback still need testing. The sizes describe the uncompressed working copy. The trial did not cover macOS.

## Distribution and licensing

This is a release planning assessment. Confirm obligations against the exact artifacts, recipients and institutional agreements before distribution.

| Distribution | Practical licensing work |
| --- | --- |
| Cultr source and build recipe | Retain the [Cultr MIT notice](../../LICENSE) and the complete [Marked and Markdown notices](../../src/assets/marked-17.0.5/LICENSE.md). Have the recipient obtain R, packages and any base image from their upstream providers. Review any extra code copied into the recipe. |
| Published image | Also inventory R, packages, bundled assets and all shipped layers, including the OS. Check base image and registry terms. Supply applicable notices and corresponding sources. |
| Bundled runtime or portable ZIP | Apply the same binary checks to R, its standard and recommended packages, native libraries, fonts and installer components for each target. Preserve replaceability where required by the LGPL. |
| Hosted app | Preserve notices for browser assets delivered to clients. |

### R and package licenses

R is [GPL-2 or GPL-3](https://www.r-project.org/Licenses/). The [R Core FAQ, section 2.11](https://cran.r-project.org/doc/FAQ/R-FAQ.html) explains why this permits commercial use. Running Cultr with a separately obtained R installation does not by itself require changing Cultr's MIT license. Distribution of a combined or adapted work can require different terms from mere aggregation. Check the actual integration, including copied or linked code. An MIT notice alone cannot license a whole runtime or image.

The lockfile declares **28 MIT, one BSD-2-Clause, two LGPL and nine GPL-family** packages. The last group includes `httpuv`, whose additional license file lists third-party terms. [Shiny](https://cran.r-project.org/web/packages/shiny/index.html) itself is MIT. The inventory excludes R itself, system libraries, base images and embedded assets. For example, the installed `fontawesome` package includes font files with [separate terms](https://fontawesome.com/license/free).

Before shipping binaries, record exact versions, checksums, licenses and upstream notices per build. Keep [MIT](https://opensource.org/license/mit) and [BSD](https://opensource.org/license/bsd-2-clause) notices. A practical download strategy for GPL components is to offer the matching complete sources, patches and build scripts alongside each binary release. Preserve the files while the binaries are available and honor any longer commitments. A lockfile, an inventory or links to the latest upstream versions do not supply those sources. See [GPLv2 §§2–3](https://www.r-project.org/Licenses/GPL-2), [GPLv3 §§5–6](https://www.r-project.org/Licenses/GPL-3) and [LGPLv2.1 §§4–6](https://www.r-project.org/Licenses/LGPL-2.1).

### Container software and services

- [Docker Engine](https://docs.docker.com/engine/) uses Apache 2.0 and runs directly on Linux. Registry access is a separate service.
- The [Desktop overview](https://docs.docker.com/subscription-billing/desktop-license/) lists free-use categories. Check the [subscription agreement](https://www.docker.com/legal/docker-subscription-service-agreement/) for the actual user and organization. A lab's headcount alone does not establish eligibility. The agreement restricts coordinated use of personal accounts by research groups, and government entities require a paid subscription. In particular, US public education entities may fall under public-sector terms. Do not assume a shared academic project qualifies automatically.
- [Docker Hub terms §§4–5](https://www.docker.com/legal/docker-terms-use/) also cover anonymous downloads. Check the applicable terms for incorporating a base image in a product and for third-party content. [GitHub Container Registry](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) supports anonymous pulls of public images. A private release adds authentication. Keep publication a separate decision from building.
- [Rocker r-ver](https://rocker-project.org/images/versioned/r-ver.html) provides fixed R versions on Ubuntu LTS and treats ARM64 as experimental. For redistribution, review [Canonical's policy](https://canonical.com/legal/intellectual-property-policy), particularly trademarks and modified images. The [official r-base manifest](https://raw.githubusercontent.com/docker-library/official-images/master/library/r-base) lists AMD64 and ARM64 for 4.6.2. Its [Dockerfile](https://raw.githubusercontent.com/rocker-org/rocker/43028b68febaeda68c9c574f08824488405063d4/r-base/4.6.2/Dockerfile) uses Debian testing and packages from unstable. Check the [licenses of all layers](https://github.com/docker-library/docs/blob/master/r-base/README.md#license) with either base.

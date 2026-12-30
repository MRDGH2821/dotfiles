# Declarative Alternatives to `Rishang/install-release`

Date: 2026-12-26

## Executive Summary

No single off-the-shelf tool replaces **all** of what `Rishang/install-release` tries to do —
declaratively installing, upgrading, and pruning GitHub/GitLab/Codeberg release **desktop packages**
(`.rpm`, `.deb`, `.AppImage`, `.exe`/`.msi`) **and CLI binaries** across Fedora, Arch, Debian/Ubuntu,
macOS, and Windows. Every existing alternative splits cleanly along one of three boundaries:

1. **CLI binaries & archives** (cross-platform, declarative, strong verification): **`mise` native
   backends** (`github:`, `gitlab:`, `forgejo:`, `http:`, `aqua:`, `packslip:`) already cover this
   better than adding `zyedidia/eget` (stale since July 2024), `marwanhawari/stew` (quiet since May
   2025), `houseabsolute/ubi` (active, but `mise`'s `ubi:` backend was removed after `2026.11.14`),
   `marcosnils/bin`, or standalone `aquaproj/aqua`.
2. **Linux desktop AppImages & portable bundles** (declarative with prune + `.desktop`/icons):
   **`pkgforge/soar`** (`v0.15.0`, `packages.toml` + `soar apply --prune`) is the only actively
   maintained, truly declarative Linux AppImage manager with pruning. **`ivan-hc/AM` / `AppMan`**
   (`v11.x`, Dec 2026) has a larger curated catalog but only offers snapshot/replay (`am clone`),
   not full prune reconciliation. Neither handles `.rpm`/`.deb` DB packages or Windows.
3. **Host OS packages (`.rpm`, `.deb`, `.pkg.tar.zst`, `.exe`/`.msi`)**: On Windows, `mise`'s
   built-in `winget:` backend (already used for 36 apps in `mise.windows.toml`) plus **`UniGetUI`
   (`Devolutions/UniGetUI`, `.ubundle` + `uniget` CLI)** and **`scoop`** cover nearly everything
   without scraping GitHub releases. On Linux, **no active cross-distro tool** provides declarative
   `apply`/`sync`/`prune` over arbitrary GitHub `.rpm`/`.deb` assets across Fedora, Arch, and
   Debian/Ubuntu — `wimpysworld/deb-get` (`0.5.0`, Dec 2026) is Debian/Ubuntu-only and imperative,
   and `devmatteini/dra` (`v0.10.3`, Aug 2026) handles `.deb`/`.rpm`/`.AppImage` on Linux plus
   archives on Windows/macOS, but is strictly imperative (no manifest, state, upgrades, or prune).

Because the user explicitly accepts specifying install commands in hooks if needed and prefers a
declarative interface, the **best overall architecture** for this repository drops
`Rishang/install-release` entirely instead of chasing another brittle Python wrapper:

1. **CLI binaries (Linux, macOS, Windows):** Stay on `mise`'s built-in `[tools]` backends
   (`github:`, `gitlab:`, `forgejo:`, `aqua:`, `packslip:`, `http:`). Zero extra tools needed.
2. **Covered desktop apps (Linux & Windows):** Move Flathub/Terra/AUR/Nix apps out of GitHub
   scraping (per the earlier matrix, leaving only `gitvolt`, `orca`, `escrcpy`, `sourcegit` on
   Fedora/Debian, `espanso` on Debian, and optionally `rustdesk` if its `systemd` service is
   required). On Windows, stay on `mise`'s built-in `winget:` (optionally adding `scoop:` or
   `UniGetUI` `.ubundle` if multi-manager GUI/CLI bundles are wanted).
3. **Remaining GitHub-release desktop packages (`.rpm`, `.deb`, `.pkg.tar.zst`, `.AppImage`, plus
   any non-`winget` Windows `.exe`/`.msi`):** Use a **thin, repo-owned declarative `[bootstrap.plugins]`
   plugin (or `mise` task) backed by a small TOML/JSON manifest** that invokes `gh release download`
   (or `devmatteini/dra` / GitHub API) + `gh attestation verify` / SHA-256 verification + native
   host installer (`dnf5`, `apt`/`nala`, `pacman -U`, `gearlever --integrate`, or silent Windows
   installer), **paired optionally with `pkgforge/soar`** specifically for AppImages (`escrcpy`,
   and `orca` if AppImage is acceptable).

This builds on the two earlier notes without repeating their app-by-app matrix or
`Rishang/install-release` v0.9.4 source audit:
[2026-12-26-declarative-appimage-github-distro-packages.md](2026-12-26-declarative-appimage-github-distro-packages.md)
and
[2026-12-26-install-release-plugin-options-and-windows.md](2026-12-26-install-release-plugin-options-and-windows.md).

---

## 1. Cross-Platform GitHub / Multi-Forge Release Installers

### `mise` Built-in Backends + `jdx/packslip` (Recommended for CLI Binaries)

Already installed and heavily used in `home/.config/mise/config.toml` (`aqua:`, `forgejo:`,
`github:`, `packslip:`), `mise` `2026.12.x` ships native backends for:

- **`github:`, `gitlab:`, `forgejo:`:** `forgejo:` defaults to Codeberg and shares its core
  implementation and options with `github:` (`mise.jdx.dev/dev-tools/backends/forgejo.html`).
  `gitlab:` supports `gitlab.com` and self-hosted GitLab via `api_url` and `MISE_GITLAB_TOKEN` /
  `MISE_GITLAB_ENTERPRISE_TOKEN` (`mise.jdx.dev/dev-tools/backends/gitlab.html`).
- **`aqua:`:** Reuses `aquaproj/aqua-registry` natively inside `mise.toml`.
- **`http:`:** Supports Tera-templated URLs (`{{ version }}`), platform overrides, checksums, and
  private headers (`mise.jdx.dev/dev-tools/backends/http.html`).
- **`ubi:` — deprecated and removed:** `mise` deprecated `ubi:` in `2026.4.0` and **removed it
  completely after `2026.11.14`** (`mise.jdx.dev/dev-tools/backends/ubi.html`), directing users to
  `github:`, `gitlab:`, or `http:`.
- **`packslip:` (`jdx/packslip`):** Signed release manifest format publishing a single
  `packslip.sigstore.json` Sigstore/in-toto bundle alongside release artifacts (supporting binaries,
  archives, and installers, plus versioned man pages, shell completions, and agent skills). Already
  configured in `home/.config/mise/config.toml` under `[tools.packslip]` for `refpinner` and
  `count-patchula`. **Limitation for desktop apps:** Upstream projects must publish
  `packslip.sigstore.json`; none of the 8 `state.json` desktop apps do today, and `mise`'s tool
  store does not register `.rpm`/`.deb` DB entries or `.desktop`/icon files.
- **Desktop package roadmap in `jdx/mise`:** Discussions #10987 and #8284 confirm `github:` and
  `aqua:` do not target OS package installation — if a `.deb`/`.rpm` is matched, `mise` tries to
  treat it as an executable/archive (failing with `!<arch>: syntax error`), and `.AppImage` works
  only as a raw executable via explicit `asset_pattern` without `.desktop` or icon integration.

### `devmatteini/dra` (Best Imperative Asset Fetcher — `.deb`/`.rpm`/`.AppImage`)

Written in Rust and **actively maintained** (`v0.10.3` released **August 28, 2026**, after
`v0.10.2` May 28, 2026, `v0.10.1` Jan 2, 2026, `v0.10.0` Dec 8, 2025, `v0.9.1` Nov 10, 2025).

- **Formats & OS:** Supports `.deb`, `.rpm`, `.AppImage`, `.tar.gz`, `.zip`, `.7z`, and raw
  executables via `--install` on Linux, plus binaries/archives on macOS and Windows.
- **No auth needed for public repos:** Auto-detects OS/arch and builds smart asset-selection
  patterns without manual globs; supports non-interactive use (`--non-interactive`).
- **Limits:** **GitHub-only** (no GitLab/Codeberg); **no declarative manifest**, lockfile, state DB,
  `hold`, upgrade tracking, or uninstall/prune; no `.desktop`/icon integration for AppImages. Strong
  building block **inside** a thin declarative script/plugin, not a standalone declarative manager.

### `marcosnils/bin` (Active Multi-Forge Binary Manager)

Written in Go and **actively maintained** (`v0.30.0` in late 2026, adding integrated `gh` CLI
token handling and executable permission fixes; `v0.24.2` bridged late 2025 / early 2026).

- **Sources & OS:** GitHub, GitLab, Codeberg, Forgejo, Docker images, and direct HTTP URLs across
  Linux, macOS, and Windows (also on Scoop: `extras/bin`).
- **Declarative-ish features:** Tracks installed binaries in `config.json` (XDG / `~/.bin/` /
  `%USERPROFILE%`). Provides **`bin ensure`** (install/sync configured entries) and **`bin prune`**
  (cleans missing binaries from the tracking DB — note: tracks deleted binaries, not full
  manifest-diff removal).
- **Limits:** Built for single standalone binaries/archives; can download AppImages as executables
  but provides **no `.deb`/`.rpm`/`.exe`/`.msi` package installation** and **no `.desktop`/icon
  integration**. Largely redundant with `mise`'s `[tools]` for CLI binaries.

### `aquaproj/aqua` (Active, Best Supply-Chain CLI Manager)

Written in Go and **actively maintained** (`v2.66.5` in late 2026, hardening command/alias path
traversal checks in `aqua.yaml`).

- **Declarative & secure:** Declarative `aqua.yaml`, `aqua-checksums.json` (updated via
  `aqua update-checksum` or Renovate), native SLSA provenance (`slsa-verifier`), Cosign, Minisign,
  and GitHub Artifact Attestations. Cross-platform (Linux, macOS, Windows).
- **Limits:** Strictly CLI binaries/archives from standard or custom YAML registries (not OS
  packages or `.desktop` integration). Since `mise` already embeds the `aqua:` backend directly,
  running standalone `aqua` duplicates `mise` unless you need `aqua-policy.yaml` enforcement.

### `houseabsolute/ubi` (Active Standalone, Removed from `mise`)

Written in Rust and **actively maintained** (`v0.9.0` Jan 10, 2026, `v0.10.0` July 26, 2026,
through `v0.12.0`–`v0.14.0` in late 2026).

- **Limits:** Strictly imperative single-binary/archive installer (no manifest, state DB, prune,
  `.rpm`/`.deb`, `.exe`/`.msi`, or desktop integration). Since `mise` removed `ubi:` after
  `2026.11.14`, only relevant as a library or one-off CLI outside `mise`.

### `zyedidia/eget` and `xplshn/eget2`

- **`zyedidia/eget` (stale):** Latest release **`v1.3.4` (June 7, 2024)**; last commit **July 9,
  2024** (not archived, but >2 years without upstream updates). Supports declarative `eget.toml` +
  `eget -D` / `--download-all` and `upgrade_only = true` on Linux, macOS, and Windows, handling raw
  binaries, archives, and AppImages. **No prune, no checksum/SLSA verification, no `.rpm`/`.deb`
  DB install, no `.desktop` integration.**
- **`xplshn/eget2` (active rewrite):** Written from scratch in Go as a replacement for `eget`.
  Supports GitHub, GitLab, Codeberg, and **GHCR**, regex/match/exclude filters, and broad archive
  extraction (`.tar.*`, `.zip`, `.7z`, `.rar`, `zst`, `br`, `lz4`). Commits span 2025–2026; primary
  install path documented is `go install github.com/xplshn/eget2@master`. Asset fetcher only — no
  `.rpm`/`.deb` install or `.desktop` integration verified (see Gaps for `eget2` config file).
- **`devopyio/eget`:** No repository or documentation confirmed under that owner (likely confused
  with `zyedidia/eget` or `xplshn/eget2`; see Gaps).

### `marwanhawari/stew` (Quiet Since May 2025)

Written in Go; latest release **`v0.6.0` (April 24, 2025)**, last commit **May 2025**. Supports
GitHub Releases + direct URLs across Linux, macOS, and Windows, with declarative `Stewfile` and
`Stewfile.lock.json` (`GITHUB_TOKEN` supported). **Limits:** Raw binaries/archives only; no
GitLab/Codeberg, no `.rpm`/`.deb` install, no `.desktop` integration, quiet maintenance.

### `gh release download` + `gh attestation verify` + Native Package Manager (Hook Pattern)

Not a standalone tool, but a **zero-new-dependency pattern** using `gh` (already in
`home/.config/mise/config.toml` and `mise.windows.toml`):

- `gh release download [tag] --repo owner/repo --pattern '*.rpm'` handles GitHub auth (`gh auth`),
  private repos, and exact asset globs on **Linux, macOS, and Windows**.
- `gh attestation verify <file> --repo owner/repo` verifies Sigstore/SLSA artifact attestations
  when published by upstream (or fall back to SHA-256 checksums / release asset `digest` from the
  GitHub Releases API).
- Hands the downloaded asset straight to `dnf5 install -y`, `apt`/`nala install -y`,
  `pacman -U --noconfirm`, `gearlever --integrate`, or silent Windows `.exe`/`.msi` switches
  (`Start-Process -Wait`).
- **Pros:** Zero external installer bugs, exact distro-aware asset globs (fixes `ProtonPlus`'s
  `fedora$(rpm -E %fedora)`), handles `sourcegit-scm` -> `sourcegit-org` cleanly, works identically
  on Windows. **Cons:** GitHub-only unless paired with `glab` / `curl` for GitLab/Forgejo; you own
  ~100–250 lines of state/idempotency logic (which a `[bootstrap.plugins]` plugin gives you cleanly).

### Other Checked Names (Out of Scope or Non-Competitors)

- **`cargo-bins/cargo-binstall`:** Pre-built binaries for **Rust crates only** (already enabled via
  `[settings.cargo] binstall = true` in `home/.config/mise/config.toml`).
- **`jdx/fnox`:** Secrets manager (`fnox.toml`), not a release installer (already in `config.toml`).
- **`rossmacarthur/sheldon`:** Shell plugin manager (Zsh/Bash/Fish), not a release installer.
- **`EFForg/apkeep`:** Android APK downloader (Play Store, F-Droid, APKPure), not desktop packages.
- **`pkgctl`:** Arch Linux `devtools` maintainer utility for `PKGBUILD`/chroot builds, not a user
  release installer.
- **`replit/upm`:** Multi-language dependency manager wrapper (Python/Node/Ruby/Go), not desktop
  release packages.
- **`kdeldycke/meta-package-manager` (`mpm`):** Cross-platform meta-wrapper with `mpm dump` /
  `mpm restore` TOML manifests and cooldown support across native managers (APT, DNF, Brew, Scoop,
  Flatpak, Pacstall, etc.). **Does not** fetch arbitrary GitHub `.rpm`/`.deb`/`.AppImage` releases
  directly — overlaps `mise bootstrap packages` rather than filling the GitHub-release gap.
- **`get` / `relget` / `gh-release` / `ghr`:** Searches found no actively maintained, cross-platform
  declarative `.rpm`/`.deb`/`.AppImage`/`.exe`/`.msi` client installer under these names (most hits
  point to CI download Actions such as `robinraju/release-downloader` or `refgenie/refget`).

---

## 2. Ecosystem Package Managers (Windows, macOS, Linux Declarative)

| Tool                                                            | Scope                                                              | Declarative mechanism                                                                                        | Fit for GitHub releases not in repos?                                                                                                                                                                                                     |
| --------------------------------------------------------------- | ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **`mise` `winget:` + `winget import`/`export`**                 | Windows                                                            | `mise.windows.toml` (`winget:<Id> = "version"`) or `winget export -o` / `winget import -i` JSON schema       | No — covers apps in `winget-pkgs` only. Already manages 36 apps in `mise.windows.toml`. Better than raw `winget import` because `mise` merges cross-platform configs and skips `winget:` off Windows.                                     |
| **`scoop`**                                                     | Windows                                                            | Imperative `scoop export` / scripted `scoop import` (plus `mise`'s built-in `scoop:` backend)                | No — requires a bucket manifest (though writing a personal bucket JSON repo is easy for portable Windows CLI/GUI apps). User-space, no UAC.                                                                                               |
| **`Devolutions/UniGetUI`** _(formerly `marticliment/UniGetUI`)_ | **Win, macOS, Linux**                                              | **`.ubundle` (JSON/YAML/XML)**, `uniget tui`, `uniget bundle install` (`--interactive false`, `--skip-hash`) | No — wraps host/language managers (`winget`, `scoop`, `choco`, `apt`, `dnf`, `pacman`, `aur`, `flatpak`, `snap`, `brew`, `npm`, `cargo`, etc.), not raw GitHub releases.                                                                  |
| **Homebrew (`Brewfile`)**                                       | macOS + Linux (Linuxbrew, CLI formulae only; casks are macOS-only) | `Brewfile` + `brew bundle` + **`brew bundle --force cleanup`** (prunes undeclared)                           | No — requires taps/formulae/casks. Excellent on macOS (and supported by `mise`'s `brew:`/`brew-cask:`), not a replacement for Linux `.rpm`/`.deb` desktop apps.                                                                           |
| **Nix / `home-manager`**                                        | Linux + macOS                                                      | `home.packages` in `home.nix` + `home-manager switch` (atomic rollback + GC cleanup)                         | Covers **6 of 9** repo apps (`Heroic`, `MarkText`, `SourceGit`, `RustDesk`, `ProtonPlus`, `Espanso`) in `nixpkgs`; still misses `Orca`, `GitVolt`, `Escrcpy` unless you write custom derivations. Already available via `nix:` in `mise`. |

---

## 3. Linux Desktop Package & AppImage Managers (2025–2026 Status Refresh)

Building on the previous research note, this pass verifies current release activity and exact
declarative capabilities:

- **`pkgforge/soar` (Active — `v0.15.0` latest, `v0.14.2` mid-Nov 2026):**
  Rust, Linux-only (`x86_64`, `aarch64`, `riscv64`). **Best declarative AppImage/portable manager:**
  `packages.toml` + **`soar apply --prune`**, floating forge release tracking across GitHub,
  GitLab, and Codeberg, and rootless XDG `.desktop`/icon integration (plus Aeris desktop frontend
  and `topgrade` support). Adds `family` parameters, `onelf` dependency sets, and `stipplefs`
  payloads. **Hard limits:** No `.rpm`/`.deb` DB installs, no Windows/macOS.
- **`ivan-hc/AM` / `AppMan` (Active — `v11.x` Dec 2026, `v10.2.1` May 2026):**
  Shell-script catalog covering hundreds of AppImages and portable extractions (system-wide `AM` or
  rootless `AppMan`), sandboxing, `.desktop`/icons, and `topgrade` support (`v17.15.0+`).
  **Declarative status:** `am clone` writes `am-clone.source` and `am clone -i [--system|--user]`
  replays it — skipping already-installed apps with **no prune reconciliation**. Linux-only; warns
  against conflicts with `AppImageLauncher`.
- **`mijorus/gearlever` (Active — `v4.6.2` July 2026, `v4.3.1` Feb 2026):**
  Distributed as Flatpak (`it.mijorus.gearlever`). Clean CLI since v3.0.0 (`--integrate`,
  `--update`, `--remove`, `--list-installed --json`, `--list-updates --json`, `--set-update-source`,
  `--fetch-updates`) plus `topgrade` support. **No declarative manifest or apply**; ideal as the
  AppImage integration backend called by a custom `mise` plugin or hook. AppImage-only, Linux-only.
- **`wimpysworld/deb-get` (Active — `0.5.0` Dec 2026):**
  Milestone `0.5.0` migrated APT repos to Deb822 `.sources`, replaced `wget` with `curl` + `jq`,
  added GitHub API caching, broadened Debian/Ubuntu derivative detection, and added ~50 packages
  (500+ total), plus `APT_PIN` (`Pin-Priority: 1001`) and `POST_INSTALL_NOTE`. **Limits:**
  Debian/Ubuntu-only, imperative CLI (no apply/prune manifest). **No Fedora `rpm-get` equivalent**
  exists from `wimpysworld` (`rpm.wimpys.world` only serves his own packages); Fedora relies on
  Copr/Terra.
- **`pacstall/pacstall` (Active — `v7.0.0 "Viridian"` Dec 2025):**
  AUR-style `.pacscript` helper for Ubuntu/Debian only (improved distro/arch failure messages and
  dependency clamping). Imperative; declarative sync only through `mpm`.
- **`xplshn/dbin` (Moderate — `1.7` mid-2025):**
  Go, Linux-only (`amd64`/`arm64`/`riscv64`), stateless `xattr` tracking, 4,100+ static CLI binaries
  in default repos. **No `.deb`/`.rpm`/desktop integration, no Windows/macOS** (sibling project
  `xplshn/pelf` targets portable AppImage alternatives).
- **`TheAssassin/AppImageLauncher` (Active betas — `v3.0.0-beta-x` 2025–2026):**
  Rewrote build system (`linuxdeploy` + native `.deb`/`.rpm`), dropped `i386`, added ARM, updated
  `libappimage` for newer static runtimes. Still relies on kernel `binfmt_misc` / `systemd-binfmt`
  interception (conflicts with `AM` and historically needed `systemctl restart systemd-binfmt` or
  reboots on cleanup). Not declarative; skip in favor of `soar` or `gearlever`.
- **`AppImageCommunity/AppImageUpdate` (Maintenance/alpha — `2.0.0-alpha-1-20251018`, Oct 18, 2025):**
  Unarchived delta-update library/CLI for AppImages with embedded zsync metadata. Not a package
  manager or declarative installer.
- **`srevinsaju/zap` (Stale/effectively abandoned):**
  Unarchived, but last main commits date from **2022–2023**; the v3 roadmap (issue #96, Oct 2022)
  stalled and users opened issue #123 ("Repo Archive?") in mid-2025. **Do not adopt.**

---

## 4. Full Comparison Matrix

Legend: `Yes` = native first-class; `Partial` = limited/workaround; `No` = unsupported; `?` = not
verified from primary source.

| Tool                                                                           | Declarative manifest (`apply` / `prune`)       | Linux: `.rpm` / `.deb` / `.AppImage` / CLI    | Windows: `.exe`/`.msi` / CLI    | macOS                     | Multi-forge (GH / GL / CB)              | Desktop (`.desktop` / icons)     | Pins / Checksums / `hold` / Upgrade / Prune                        | Status (2025–2026)                 | `mise bootstrap` fit                     |
| ------------------------------------------------------------------------------ | ---------------------------------------------- | --------------------------------------------- | ------------------------------- | ------------------------- | --------------------------------------- | -------------------------------- | ------------------------------------------------------------------ | ---------------------------------- | ---------------------------------------- |
| **`Rishang/install-release`**                                                  | Partial (`pull --url`, no prune)               | Yes / Yes / Yes / Yes                         | **No** (exits `1`) / **No**     | CLI only (`--pkg` no-ops) | Yes (GH/GL/CB + self-hosted)            | Via `dnf`/`apt`; AppImage varies | Tag=`hold`, no checksums, upgrade, no manifest prune               | Active (`v0.9.4`, Dec 2026)        | Existing plugin (Linux/macOS CLI only)   |
| **Custom `mise` plugin + `gh`/API + native mgr**                               | **Yes** (`[bootstrap.packages]`)               | **Yes / Yes / Yes** / Yes                     | **Yes** (silent switches) / Yes | Yes (`.dmg`/CLI)          | Optional (`gh` = GH; add `glab`/`curl`) | Via `dnf5`/`apt`/`gearlever`     | **Full** (you define pins, SHA-256/`gh attestation verify`, prune) | Repo-owned                         | **Best** (`[bootstrap.plugins]` phase 8) |
| **`mise` native (`github:`/`gitlab:`/`forgejo:`/`aqua:`/`packslip:`/`http:`)** | **Yes** (`[tools]`)                            | No / No / Raw exec / **Yes**                  | No / **Yes**                    | **Yes**                   | **Yes** (GH/GL/CB/HTTP)                 | No                               | Pins, SHA-256/SLSA/Sigstore, upgrade, lockfile prune               | Very active (`2026.12.x`)          | **Built-in**                             |
| **`devmatteini/dra`**                                                          | No (imperative CLI)                            | Yes / Yes / Yes / Yes                         | Archive/bin only / Yes          | Yes                       | No (GH only)                            | No (AppImage)                    | Tag pick; no DB, `hold`, upgrade, or prune                         | Active (`v0.10.3`, Aug 2026)       | Helper inside hook/plugin                |
| **`pkgforge/soar`**                                                            | **Yes** (`packages.toml` + `--prune`)          | No / No / **Yes** / **Yes**                   | No / No                         | No                        | Yes (GH/GL/CB)                          | **Yes** (rootless)               | Pins, floating, minisign, upgrade, **prune**                       | Active (`v0.15.0`, late 2026)      | Hook or custom plugin (AppImages)        |
| **`ivan-hc/AM` / `AppMan`**                                                    | Partial (`am clone -i`, no prune)              | Extracts only / Extracts only / **Yes** / Yes | No / No                         | No                        | Via catalog scripts                     | **Yes** (root/user)              | Scripts/sandboxing, upgrade; no prune                              | Active (`v11.x`, Dec 2026)         | Hook (`topgrade` supported)              |
| **`mijorus/gearlever`**                                                        | No (imperative CLI + JSON)                     | No / No / **Yes** / No                        | No / No                         | No                        | Update URLs (GH/GL/CB)                  | **Yes**                          | Update/remove; no manifest or prune                                | Active (`v4.6.2`, Jul 2026)        | Backend for AppImages in plugin/hook     |
| **`marcosnils/bin`**                                                           | Partial (`config.json`, `ensure`/`prune` DB)   | No / No / Raw exec / **Yes**                  | No / **Yes**                    | Yes                       | Yes (GH/GL/CB/Docker/HTTP)              | No                               | Pins, upgrade, DB prune                                            | Active (`v0.30.0`, late 2026)      | Redundant with `mise` `[tools]`          |
| **`aquaproj/aqua`**                                                            | **Yes** (`aqua.yaml`)                          | No / No / No / **Yes**                        | No / **Yes**                    | **Yes**                   | GH + HTTP (via registry)                | No                               | Pins, **checksums/SLSA/Cosign**, lazy install                      | Very active (`v2.66.5`, late 2026) | Embedded via `mise` `aqua:`              |
| **`houseabsolute/ubi`**                                                        | No (imperative CLI)                            | No / No / No / **Yes**                        | No / Yes                        | Yes                       | GH / GL / Forgejo                       | No                               | Tag pick; no DB/prune                                              | Active (`v0.14.0`, late 2026)      | Removed from `mise` after `2026.11.14`   |
| **`zyedidia/eget`**                                                            | Partial (`eget.toml` + `-D`, no prune)         | No / No / Raw exec / **Yes**                  | No / **Yes**                    | Yes                       | GH only (primary)                       | No                               | `upgrade_only`, tag; no checksums/prune                            | **Stale** (`v1.3.4`, Jun 2024)     | Avoid (unmaintained)                     |
| **`xplshn/eget2`**                                                             | ? (CLI fetcher; config unverified)             | ? / ? / ? / **Yes**                           | ? / ?                           | ?                         | **Yes** (GH/GL/CB/GHCR)                 | No                               | Regex/exclude filters; no pkg DB                                   | Active (2025–2026)                 | Asset fetcher only (niche)               |
| **`marwanhawari/stew`**                                                        | Yes (`Stewfile` + lockfile)                    | No / No / No / **Yes**                        | No / **Yes**                    | Yes                       | GH + URL                                | No                               | Pins, lockfile, upgrade                                            | **Quiet** (`v0.6.0`, Apr 2025)     | Redundant with `mise` `[tools]`          |
| **`wimpysworld/deb-get`**                                                      | No (imperative catalog)                        | No / **Yes** / No / No                        | No / No                         | No                        | GH/GL/PPA/URL                           | Via `apt`                        | `APT_PIN`, Deb822 `.sources`, upgrade                              | Active (`0.5.0`, Dec 2026)         | Hook (Debian/Ubuntu only)                |
| **`pacstall/pacstall`**                                                        | No (imperative; via `mpm`)                     | No / Yes (builds `.deb`) / Yes / Yes          | No / No                         | No                        | Scripted URLs                           | Via `apt`                        | Distro-clamped `.pacscript`                                        | Active (`v7.0.0`, Dec 2025)        | Hook (Ubuntu/Debian only)                |
| **`xplshn/dbin`**                                                              | Partial (repo index)                           | No / No / No / **Yes**                        | No / No                         | No                        | Repo index / GHCR                       | No                               | Stateless `xattr`                                                  | Moderate (`1.7`, mid-2025)         | Redundant with `mise` `[tools]`          |
| **`Devolutions/UniGetUI`**                                                     | **Yes** (`.ubundle` + `uniget bundle install`) | Wraps `dnf`/`apt`/`pacman`                    | Wraps `winget`/`scoop`/`choco`  | Wraps `brew`/`macports`   | No (manager-backed)                     | Via wrapped mgr                  | Pins, `--interactive false`, `--skip-hash`                         | Active (2026)                      | Optional Windows/GUI companion           |
| **Nix / `home-manager`**                                                       | **Yes** (atomic + GC prune)                    | Replaces `.rpm`/`.deb` via `nixpkgs`          | No                              | **Yes**                   | Custom derivations                      | **Yes**                          | Full hashes/lockfile/rollback                                      | Very active                        | Built-in `nix:` (heavy for 3 apps)       |
| **`srevinsaju/zap`**                                                           | No                                             | No / No / Yes / No                            | No / No                         | No                        | GH catalog                              | Yes                              | Imperative                                                         | **Stale** (2022–2023)              | **Avoid**                                |
| **`AppImageLauncher`**                                                         | No (`systemd-binfmt` daemon)                   | No / No / Yes / No                            | No / No                         | No                        | No                                      | Yes                              | Interceptor only                                                   | Beta (`v3.0.0-beta-x`, 2025–2026)  | **Avoid** (binfmt conflicts)             |

---

## 5. Ranked Recommendations for This Repository

Evaluating the five candidate architectures against `mise bootstrap` across Fedora, Arch,
Debian/Ubuntu, and Windows:

### Rank 1 (Overall Best): Thin Repo-Owned `[bootstrap.plugins]` Plugin + Native Installers (No `install-release`)

Replace `Rishang/install-release` with a tiny, cross-platform `[bootstrap.plugins]` plugin (or
`mise` task + manifest) that reads declarative entries and executes:

- **Fetch & verify:** `gh release download` (or GitHub API JSON via `curl`/PowerShell + `sha256`
  digest check, plus `gh attestation verify` where upstream publishes attestations). Add `glab` /
  Forgejo API only if you actually install a non-GitHub desktop package.
- **Install & integrate:** Dispatch by OS/extension to `sudo dnf5 install -y`,
  `sudo nala install -y` (or `apt`), `sudo pacman -U --noconfirm`,
  `flatpak run it.mijorus.gearlever --integrate`, or Windows silent `.exe`/`.msi` switches (via
  `shell = { "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command" }` in
  `cmd.exec` — avoiding the `$VAR` vs `%VAR%` `cmd.exe` bug documented in the earlier note).
- **Why #1:** Eliminates `install-release`'s Windows exit-`1` crash, `XDG_CONFIG_HOME` bug,
  macOS `--pkg` no-op, missing token env vars, and PR #342 variant-asset regression in ~150–300 LOC
  of code you completely control. Gives exact `fedora$(rpm -E %fedora)` matching for `ProtonPlus`
  (if not moved to Flathub) and explicit `sourcegit-scm` -> `sourcegit-org` handling.
- **Pair with app-scope reduction:** Keep moving `Heroic`, `ProtonPlus`, (and optionally `MarkText`
  / `RustDesk`) to `flatpak-user:` or native repos first so the manifest only tracks the 3–6 apps
  that genuinely need raw GitHub releases.

_Tradeoff vs Option 4 (`gh` in raw hooks):_ Raw `[bootstrap.hooks.post-tools]` shell scripts take
less setup upfront, whereas a `[bootstrap.plugins]` plugin gives proper `mise bootstrap packages
status / plan / apply / upgrade / prune` lifecycle integration.

### Rank 2 (Best Companion for AppImages Only): `pkgforge/soar`

Re-enable `pkgforge/soar` (`home/.config/soar/packages.toml` already exists in this repo) **strictly
for AppImages and portable bundles** such as `escrcpy` (and `orca` if AppImage is acceptable):

- True declarative `packages.toml` + `soar apply --prune`, floating release tracking, minisign,
  rootless `.desktop`/icon integration, and `topgrade` support.
- **Cannot** replace Rank 1 for `.rpm`/`.deb`/`.pkg.tar.zst` (`gitvolt` has no AppImage;
  `rustdesk` needs `.rpm`/`.deb` for its `systemd` service; `espanso` has no Wayland AppImage) or
  Windows.

### Rank 3 (Windows GUI & CLI Apps): Keep `mise` `winget:` + Optional `UniGetUI` / `scoop`

- **Keep `mise`'s built-in `winget:`** in `mise.windows.toml` as the primary declarative Windows
  app layer (already 36 entries, native cross-platform skip on Linux/macOS, strict version pins).
- Add **`scoop:`** (already supported by `mise`) for portable user-space CLI/GUI tools missing from
  `winget`, or a tiny personal Scoop bucket if a Windows app only ships a GitHub release `.zip`.
- Use **`Devolutions/UniGetUI`** (already installed via `mise.windows.toml`) as an optional
  GUI/TUI (`uniget tui`) and `.ubundle` export/import companion — **not** as the primary source of
  truth, because `mise.windows.toml` already manages `winget:` declaratively across OSes.

### Rank 4 (Simpler Alternative to Rank 1 if No Plugin Wanted): `gh release download` / `dra` in Hooks

If you would rather skip writing a Lua plugin for 3–5 Linux apps, keep a small declarative map
(TOML/JSON/TSV) in the repo and run an idempotent `mise` task from `[bootstrap.hooks.post-tools]`
calling `gh release download` (or `devmatteini/dra --install --non-interactive` on Linux for
`.deb`/`.rpm`/`.AppImage`, plus `gearlever --integrate` for AppImages). Simpler than a Lua plugin,
but lacks `mise bootstrap packages status/prune`.

### Rank 5 (CLI Binaries): `mise` Native Backends — Do Not Add `eget` / `bin` / `aqua`

Use `mise`'s built-in `github:`, `gitlab:`, `forgejo:`, `aqua:`, `packslip:`, and `http:` backends
for all CLI tools. Adding `zyedidia/eget` (stale), `marwanhawari/stew` (quiet), `marcosnils/bin`,
or standalone `aquaproj/aqua` adds duplicate state and zero desktop-package capability.

---

## 6. Minimal Declarative Example Sketch (Rank 1 + Rank 2)

```toml
# 1. CLI binaries: mise native backends (home/.config/mise/config.toml)
[tools]
"github:owner/cli-tool" = "latest"
"forgejo:owner/codeberg-tool" = "latest"
"packslip:owner/signed-tool" = "latest"

# 2. AppImages (optional): home/.config/soar/packages.toml -> `soar apply --prune`
[packages.escrcpy]
asset_pattern = "Escrcpy-*-{os}-{arch}.AppImage"
github = "viarotel-org/escrcpy"
version = "*" # verify exact floating syntax for installed soar v0.15.x

# 3. Remaining GitHub-release OS packages: thin declarative manifest + plugin/task
# Example manifest (home/.config/mise/gh-packages.toml):
[packages.gitvolt]
repo = "GitVoltApp/gitvolt"
linux_fedora = "*-x86_64.rpm"
linux_debian = "*_amd64.deb"
linux_arch = "*-x86_64.pkg.tar.zst"
verify = "digest" # "attestation" (gh attestation verify) | "digest" (API sha256)

[packages.protonplus]
repo = "Vysp3r/ProtonPlus"
# Dynamic token expanded by the helper script/plugin at runtime:
linux_fedora = "ProtonPlus-*-fedora{fedora_ver}-x86_64.rpm"
linux_debian = "*_amd64.deb"

[packages.orca]
repo = "stablyai/orca"
linux_fedora = "*.rpm"
linux_debian = "*.deb"
windows = "*-setup.exe"
windows_args = ["/S"]
```

A companion `[bootstrap.plugins]` Lua plugin (or `mise` task run in `post-tools`) reads the
manifest (JSON if pure Lua with no external TOML parser, or TOML via a tiny Python/Rust/PowerShell
helper or `tombi`/`yq`/`jq` already in `config.toml`), checks installed versions via `rpm -q`,
`dpkg-query -W`, `pacman -Q`, `gearlever --list-installed --json`, or Windows uninstall registry
keys, fetches missing/outdated assets via `gh release download` (with `GITHUB_TOKEN`/`gh auth`),
verifies digests or attestations, and delegates installation to the native manager.

---

## 7. Gaps & Uncertainties

- **`xplshn/eget2` config file, formats, and OS matrix:** Primary snippets confirmed Go source,
  GitHub/GitLab/Codeberg/GHCR support, regex filters, and archive extraction, with commits across
  2025–2026. No tagged stable release date, declarative TOML/YAML config schema, Windows/macOS
  release matrix, or `.rpm`/`.deb` install capability was verified directly from its README.
- **`devopyio/eget`:** Search returned no GitHub repo or documentation for `devopyio/eget`; likely
  a typo or non-indexed/deleted fork (real projects are `zyedidia/eget` and `xplshn/eget2`).
- **`pkgforge/soar` exact release dates & floating syntax:** `v0.14.2` (mid-Nov 2026) and `v0.15.0`
  (latest) were confirmed, plus `packages.toml`, `soar apply --prune`, and floating forge versions,
  but exact release date for `v0.15.0` and exact floating version syntax (e.g. `"*"` vs omitted)
  should be confirmed against `soar.qaidvoid.dev` / installed `soar --version` before editing
  `home/.config/soar/packages.toml`.
- **`marcosnils/bin` `v0.30.0` exact date and Windows/AppImage edge cases:** `v0.30.0` and `gh` CLI
  token integration were confirmed via release notes mirror (`newreleases.io`), not an exact GitHub
  timestamp; `bin prune` was documented as removing _missing_ binaries from its DB, not pruning
  undeclared entries from a static manifest.
- **`devmatteini/dra` checksum/SLSA and Windows `--install` details:** Linux `.deb`/`.rpm`/
  `.AppImage` and cross-platform archive downloads were confirmed (`v0.10.3`, Aug 28, 2026), but
  native checksum/SLSA attestation verification and exact Windows `--install` behavior (extract vs
  run `.exe`/`.msi`) were not confirmed from `dra` docs.
- **`Devolutions/UniGetUI` Linux/macOS GA maturity & `uniget` CLI exact release:** Official
  `devolutions.net` and `Devolutions/UniGetUI` docs confirm Windows/macOS/Linux manager support,
  `.ubundle` (JSON/YAML/XML), `uniget tui`, and `uniget bundle install` flags, but exact version
  where Linux/macOS and headless `uniget` shipped (and whether `winget:MartiCliment.UniGetUI`
  automatically transitions to `Devolutions.UniGetUI`) were not checked.
- **`wimpysworld/deb-get` exact December 2026 day & GitHub-API asset behavior:** Release `0.5.0`
  (Dec 2026) and Deb822 `.sources`/`APT_PIN`/`curl`+`jq` were confirmed via `newreleases.io` and
  GitHub docs; exact day of release and whether `/etc/deb-get/` local recipes cover `gitvolt`/
  `orca`/`sourcegit` cleanly were not tested.
- **`mise.windows.toml` vs `winget:` `mise` version:** `mise.windows.toml` currently uses
  `"winget:<id>" = "latest"`, while `mise` docs show strict string version matching; pinning and
  `upgrade` behavior on Windows were not executed in this Linux sandbox.
- **`packslip` installer semantics:** `jdx/packslip` docs mention "binaries, archives, and
  installers", but no primary example showed `packslip` invoking `dnf`/`apt` or creating Linux
  `.desktop` files; treat it as a signed binary/archive distribution format until proven otherwise.

---

## 8. Sources

### Local repository files read

- `.agents/research/2026-12-26-declarative-appimage-github-distro-packages.md`
- `.agents/research/2026-12-26-install-release-plugin-options-and-windows.md`
- `home/.config/mise/config.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.windows.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.fedora.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.debian.toml`
- `home/.config/soar/packages.toml`

### Primary external sources

- `jdx/mise` & docs:
  - <https://github.com/jdx/mise> (Discussions #10987, #8284)
  - <https://mise.jdx.dev/dev-tools/backends/ubi.html> (deprecated `2026.4.0`, removed after `2026.11.14`)
  - <https://mise.jdx.dev/dev-tools/backends/github.html>
  - <https://mise.jdx.dev/dev-tools/backends/gitlab.html>
  - <https://mise.jdx.dev/dev-tools/backends/forgejo.html>
  - <https://mise.jdx.dev/dev-tools/backends/http.html>
  - <https://mise.jdx.dev/dev-tools/backends/packslip.html>
  - <https://mise.jdx.dev/bootstrap/packages/>
- `jdx/packslip`: <https://github.com/jdx/packslip>, <https://packslip.dev/>
- `devmatteini/dra`: <https://github.com/devmatteini/dra>, <https://github.com/devmatteini/dra/releases> (`v0.10.3`, Aug 28, 2026)
- `marcosnils/bin`: <https://github.com/marcosnils/bin>, <https://github.com/marcosnils/bin/releases> (`v0.30.0`)
- `aquaproj/aqua`: <https://github.com/aquaproj/aqua>, <https://aquaproj.github.io/> (`v2.66.5`)
- `houseabsolute/ubi`: <https://github.com/houseabsolute/ubi>, <https://github.com/houseabsolute/ubi/releases> (`v0.9.0`–`v0.14.0`)
- `zyedidia/eget`: <https://github.com/zyedidia/eget>, <https://github.com/zyedidia/eget/releases> (`v1.3.4`, Jun 7, 2024)
- `xplshn/eget2`: <https://github.com/xplshn/eget2>
- `marwanhawari/stew`: <https://github.com/marwanhawari/stew>, <https://github.com/marwanhawari/stew/releases> (`v0.6.0`, Apr 24, 2025)
- `pkgforge/soar`: <https://github.com/pkgforge/soar>, <https://github.com/pkgforge/soar/releases> (`v0.14.2`, `v0.15.0`)
- `ivan-hc/AM` / `AppMan`: <https://github.com/ivan-hc/AM>, <https://github.com/ivan-hc/AM/releases> (`v10.2.1`, `v11.x`)
- `mijorus/gearlever`: <https://github.com/mijorus/gearlever>, <https://github.com/mijorus/gearlever/releases> (`v4.6.2`)
- `wimpysworld/deb-get`: <https://github.com/wimpysworld/deb-get>, <https://github.com/wimpysworld/deb-get/releases> (`0.5.0`, Dec 2026)
- `pacstall/pacstall`: <https://github.com/pacstall/pacstall>, <https://github.com/pacstall/pacstall/releases> (`v7.0.0`, Dec 2025)
- `xplshn/dbin` & `pelf`: <https://github.com/xplshn/dbin>, <https://github.com/xplshn/pelf>
- `srevinsaju/zap`: <https://github.com/srevinsaju/zap> (Issues #96, #123)
- `TheAssassin/AppImageLauncher`: <https://github.com/TheAssassin/AppImageLauncher>, <https://github.com/TheAssassin/AppImageLauncher/releases> (`v3.0.0-beta-x`)
- `AppImageCommunity/AppImageUpdate`: <https://github.com/AppImageCommunity/AppImageUpdate> (`2.0.0-alpha-1-20251018`)
- `Devolutions/UniGetUI`: <https://github.com/Devolutions/UniGetUI>, <https://github.com/Devolutions/UniGetUI/blob/main/cli-arguments.md>
- `kdeldycke/meta-package-manager`: <https://github.com/kdeldycke/meta-package-manager>, <https://mpm.run/>
- `gh` CLI docs: <https://cli.github.com/manual/gh_release_download>, <https://cli.github.com/manual/gh_attestation_verify>
- Non-competitors verified: <https://github.com/cargo-bins/cargo-binstall>, <https://github.com/jdx/fnox>, <https://github.com/rossmacarthur/sheldon>, <https://github.com/EFForg/apkeep>, <https://github.com/replit/upm>, <https://brew.sh/>, <https://scoop.sh/>

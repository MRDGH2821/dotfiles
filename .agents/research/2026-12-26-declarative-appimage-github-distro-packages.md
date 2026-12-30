# Declarative AppImages and GitHub-Release Distro Packages for `mise bootstrap`

Date: 2026-12-26

## Executive Summary

No existing official or community **`mise` bootstrap package manager plugin** was found for
`Rishang/install-release`, AppImages, `pkgforge/soar`, `ivan-hc/AM`/`AppMan`, `deb-get`, or
arbitrary GitHub `.rpm`/`.deb` releases. Likewise, `mise` 2026.12.16's built-in
`[bootstrap.packages]` backends do not install arbitrary GitHub release `.rpm`/`.deb`/`.AppImage`
assets directly, and its `github:` tool backend targets CLI binaries/archives without OS package
database or `.desktop`/icon integration.

Two findings strongly shape the best path for this dotfiles repository:

1. **Most of the 8 `state.json` apps do not need GitHub-release scraping at all.** Four
   (`HeroicGamesLauncher`, `marktext`, `rustdesk`, `ProtonPlus`) are already on **Flathub**,
   **Nixpkgs**, **AUR**, **Copr**, and **Pacstall**; three of those (`HeroicGamesLauncher`,
   `marktext`, `rustdesk`) are also in **`deb-get`**. `espanso` is already handled natively on
   Fedora (`dnf:espanso-wayland` via Terra) and Arch (`aur:espanso-wayland`), and is available in
   `deb-get` and Nixpkgs. Only **`gitvolt`** has no third-party repo coverage anywhere.
   **`orca` (`stablyai/orca`)**, **`sourcegit`**, and **`escrcpy`** each have partial coverage
   (AUR / AM / Copr / Soar), so a tiny GitHub-release installer still has real value for Fedora
   and Debian.
2. **`mise` 2026.12.x's `[bootstrap.plugins]` Lua contract is remarkably small** (two required
   hooks, two optional hooks) and runs plugin packages in **phase 8 — after `[tools]` in phase 7**.
   Because `github:Rishang/install-release` is already in `[tools]`, a ~100–150 line Lua plugin
   can wrap `install-release` (or fetch GitHub releases directly) so `mise bootstrap` gets
   declarative `status`, `apply`, `upgrade`, and `prune` without brittle `post-tools` shell hooks.

**Recommended ranked strategy:**

1. **Reduce scope via existing native/Flathub/repo channels first** (leaves 2–5 GitHub-release
   entries depending on distro and whether you need `rustdesk`'s `systemd` service or MarkText's
   native `~/.config/marktext/` path).
2. **Wrap the remainder in a small custom `[bootstrap.plugins]` Lua plugin** (wrapping
   `install-release` or calling GitHub Releases directly) driven by `[bootstrap.packages]`.
3. **Optionally re-enable `pkgforge/soar`** (already configured in `home/.config/soar/`) solely
   for AppImages/portable apps (`escrcpy`, and optionally `orca` if AppImage is acceptable); it
   cannot install `.rpm`/`.deb` packages.
4. **Optionally use distro-specific tools** (`deb-get` on Debian/Ubuntu, `AM`/`AppMan` for broad
   AppImage catalogs) only if you prefer maintaining curated third-party scripts over a thin
   custom `mise` plugin.

---

## 1. `mise` 2026.12.x Native Capabilities and `[bootstrap.plugins]`

### Built-in `[bootstrap.packages]` managers

Per [`mise.jdx.dev/bootstrap/packages/`](https://mise.jdx.dev/bootstrap/packages/) and the local
`mise 2026.12.16` binary, built-in managers cover:

- **Linux:** `apk`, `apt`, `dnf`, `pacman`, `aur` (via `yay`/`paru`), `zypper`, `snap`,
  `flatpak`, `flatpak-user`.
- **macOS:** `brew`, `brew-cask`, `macports`, `mas`, `macos-app`.
- **Windows:** `winget`, `scoop`, `choco`.
- **Cross-platform:** `nix`.

None of `soar`, `am`/`appman`, `deb-get`, `pacstall`, `gearlever`, `appimage`, `rpm-url`,
`deb-url`, or `install-release` are built-in managers. `mise`'s `[bootstrap.packages]` syntax
targets package names in repository-backed managers (`"dnf:espanso-wayland" = "latest"`,
`"flatpak-user:..." = "latest"`).

Direct local `.deb`/`.rpm` URLs are currently handled in this repo via shell hooks (for example,
`install_deb_url` with `sudo nala install --update -y -o APT::Get::AllowUnauthenticated=true` in
`home/.config/mise/conf.d/os-bootstrap/mise.debian.toml`, and `install-release get --pkg -y` in
both `mise.fedora.toml` and `mise.debian.toml`).

### Why the `github:` `[tools]` backend is not a desktop package manager

Per [`mise.jdx.dev/dev-tools/backends/github.html`](https://mise.jdx.dev/dev-tools/backends/github.html):

- `github:` selects a single release asset per platform (via `asset_pattern`, `matching`, or
  scoring), verifies GitHub asset digests / checksum files / artifact attestations, and extracts
  archives or raw binaries into `mise`'s tool directory.
- Scoring explicitly favors archives/binaries matching OS/arch/libc and deprioritizes desktop
  bundles (`.app` directories), checksums, and signatures.
- Issues in [`jdx/mise`](https://github.com/jdx/mise) note that generic release-asset handling is
  not designed to pass `.deb`/`.rpm` packages to `dpkg`/`apt`/`dnf` or register desktop
  entries/icons/systemd services. Even when `asset_pattern` selects an `.AppImage`, `mise` only
  places an executable under its tool store without `.desktop` files or icons.

### Execution order in `mise bootstrap` (verified locally on `mise 2026.12.16`)

From `mise bootstrap --help` (and [`mise.jdx.dev/bootstrap.html#how-it-runs`](https://mise.jdx.dev/bootstrap.html#how-it-runs)):

1. `accounts`, then `plugins` (`[bootstrap.plugins]`)
2. `files` (`phase = "pre-packages"`), then built-in `packages`
3. Remaining `files`, `ssh`, `services`, `firewall`, `compose`
4. `repos`, then `dotfiles`
5. `mise-shell-activate`, macOS defaults/launchd
6. `linux-systemd-units`, then `user` (login shell)
7. `tools`, then `[bootstrap.tools]` for other accounts
8. **Plugin `packages`**, then user `services` with `requires_tools = true`
9. `task` (`bootstrap` task), then `final-hook`

The `post-packages` hook runs right after built-in packages, or after plugin packages when any are
configured. Critically, **step 7 runs before step 8**, so a package manager plugin can safely
invoke any CLI installed via `[tools]` (such as `install-release`, `gh`, or `jq`).

### `[bootstrap.plugins]` declaration and Lua contract

Per [`mise.jdx.dev/plugins/package-manager-plugins.html`](https://mise.jdx.dev/plugins/package-manager-plugins.html)
and the `mise bootstrap plugins` / `mise bootstrap packages` CLI help:

- Users declare plugins in `[bootstrap.plugins]` using a Git URL, optional `#<ref>` (branch, tag,
  or commit SHA), or subdirectory syntax `git::<url>//<dir>?ref=<ref>`:

  ```toml
  [bootstrap.plugins]
  ir = "https://github.com/example/mise-install-release#v0.1.0"

  [bootstrap.packages]
  "ir:GitVoltApp/gitvolt" = "latest"
  ```

- For local development or vendored plugins, `mise plugins link <name> <path>` links a working
  copy directly. (Remote/git URLs remain the documented `[bootstrap.plugins]` form; `mise
bootstrap plugins status` checks whether git checkouts match the config.)

- Directory layout (having **both** `hooks/package_installed.lua` and `hooks/package_install.lua`
  marks the repo as a package manager plugin):

  ```text
  mise-install-release/
  ├── metadata.lua
  ├── mise.plugin.toml
  └── hooks/
      ├── package_installed.lua   # required: report installed state + version
      ├── package_install.lua     # required: install missing/mismatched batch
      ├── package_upgrade.lua     # optional: upgrade batch (falls back to install)
      └── package_uninstall.lua   # optional: remove batch for `packages prune`
  ```

- `metadata.lua` returns `PLUGIN = { name = "...", version = "...", description = "..." }`.

- `mise.plugin.toml` declares requirements and OS support under `[package-manager]`:
  `requires = ["install-release"]`, `supports_version_pins = true` (or `false`), `os = ["linux"]`.

- `PLUGIN:PackageInstalled(ctx)` receives `ctx.packages` (each `{ name, version }` where `version`
  is `nil` for `"latest"`), and returns:

  ```lua
  return {
    packages = {
      { name = "owner/repo", state = "installed", version = "2.3.0" },
      { name = "other/repo", state = "missing" },
    },
  }
  ```

  `mise` compares pinned versions via exact string equality against the returned `version`.

- `PLUGIN:PackageInstall(ctx)` receives missing or version-mismatched packages in `ctx.packages`
  and runs host commands via `local cmd = require("cmd")` (`cmd.exec(...)`).

- `PLUGIN:PackageUpgrade(ctx)` receives installed requests (including `ctx.dry_run` and
  `pkg.current` so unchanged packages can be skipped).

- `PLUGIN:PackageUninstall(ctx)` receives only packages that `mise` itself installed and that no
  active config declares, enabling `mise bootstrap packages prune --manager <name>`.

### Existing ecosystem plugins

Searching `mise.jdx.dev`, `github.com/jdx/mise`, and general web results turned up only generic
examples/patterns (`vscode`, `krew`, `helm`, `gh` extensions). **No published `mise` package
manager plugin** was found for `install-release`, `soar`, `AM`/`AppMan`, `deb-get`, AppImages, or
GitHub-release `.rpm`/`.deb` packages.

### Effort to write a custom plugin

- **Thin wrapper around `install-release`:** Low (~80–150 lines of Lua across 4 hook files).
  - `PackageInstalled`: reads `~/.config/install_release/state.json` (or `ir state`), maps each
    requested `owner/repo` entry to `{ state, version = tag_name }`.
  - `PackageInstall`: runs `install-release get --pkg -y https://github.com/<name>` (passing any
    asset-filter metadata if encoded in the package name or a sidecar config file).
  - `PackageUpgrade`: runs `install-release update` (or per-package upgrade) unless `ctx.dry_run`.
  - `PackageUninstall`: runs `install-release` uninstall/remove for pruned entries (verify exact
    subcommand locally before implementing).
  - **Caveat:** `install-release` writes OS-dependent `package_type` (`rpm`/`deb`/`AppImage`) and
    requires an optional `--file` / filter word for repos like `espanso` or `ProtonPlus`
    (`fedora45`). Encoding optional filters in a small TOML/JSON map inside dotfiles (or in the
    package spec string) avoids relying on heuristics.
- **Direct GitHub-API + `dnf`/`apt`/`rpm`/`dpkg`/AppImage plugin:** Medium (~250–400 lines of
  Lua, or calling a small Python/Rust/shell helper script). Removes the `install-release`
  dependency, supports exact glob patterns (`ProtonPlus-*-fedora45-x86_64.rpm` or dynamic
  `fedora$(rpm -E %fedora)`), handles `sourcegit-scm` -> `sourcegit-org` redirects explicitly, and
  can integrate AppImages via `gearlever --integrate` or Soar.

---

## 2. Evaluation of Existing Tools

### Summary comparison

| Tool                                                                                                                                                                    | Primary formats                                                | Declarative manifest + prune                              | Desktop integration                                         | Distro scope         | `topgrade` step        |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------- | --------------------------------------------------------- | ----------------------------------------------------------- | -------------------- | ---------------------- |
| [`Rishang/install-release`](https://github.com/Rishang/install-release)                                                                                                 | Binaries, `.rpm`, `.deb`, `.AppImage`, Docker wrappers         | Partial (`ir pull --url <state.json>`; no verified prune) | Delegates to `dnf`/`apt` for `.rpm`/`.deb`; AppImage varies | Linux (cross-distro) | Yes                    |
| [`pkgforge/soar`](https://github.com/pkgforge/soar)                                                                                                                     | Static bins, AppImage, AppBundle, FlatImage, RunImage, `onelf` | Yes (`packages.toml` + `soar apply --prune`)              | Yes (`.desktop` + icons, rootless)                          | Linux (cross-distro) | Yes (v17.9.0+)         |
| [`ivan-hc/AM`](https://github.com/ivan-hc/AM) / `AppMan`                                                                                                                | AppImage + portable extractions from `.deb`/archives           | Partial (`am clone` / `am-clone.source`)                  | Yes (`.desktop` + icons; root or rootless)                  | Linux (cross-distro) | Yes (merged v17.15.0+) |
| [`mijorus/gearlever`](https://github.com/mijorus/gearlever)                                                                                                             | AppImage only                                                  | No (imperative CLI + `--json` lists since v3.0.0)         | Yes (`.desktop` + icons + update sources)                   | Any Flatpak host     | Yes                    |
| [`wimpysworld/deb-get`](https://github.com/wimpysworld/deb-get)                                                                                                         | `.deb` (GitHub/GitLab/PPA/direct URLs) + Deb822 `.sources`     | No (imperative `install`/`upgrade`; `list --installed`)   | Yes (via `apt`/`dpkg`)                                      | Debian/Ubuntu only   | Yes                    |
| [`pacstall/pacstall`](https://github.com/pacstall/pacstall)                                                                                                             | `.pacscript` (builds, `.deb`, AppImage, binaries)              | No (imperative AUR-style helper)                          | Yes (creates `.deb` / installs via `apt`)                   | Ubuntu/Debian only   | Not verified           |
| [`srevinsaju/zap`](https://github.com/srevinsaju/zap)                                                                                                                   | AppImage only                                                  | No (imperative CLI)                                       | Yes (`.desktop`)                                            | Linux (cross-distro) | Not verified           |
| [`xplshn/dbin`](https://github.com/xplshn/dbin)                                                                                                                         | Static binaries / GHCR bundles                                 | Index-based (JSON/YAML/CBOR), stateless (`xattr`)         | No (CLI-focused)                                            | Linux (multi-arch)   | Not verified           |
| [`zyedidia/eget`](https://github.com/zyedidia/eget), [`houseabsolute/ubi`](https://github.com/houseabsolute/ubi), [`marcosnils/bin`](https://github.com/marcosnils/bin) | Raw CLI binaries / `.tar.gz` / `.zip`                          | `eget.toml` (`eget`); imperative (`ubi`/`bin`)            | No (not for `.rpm`/`.deb` DB install)                       | Cross-platform       | Not verified           |
| [`AppImageLauncher`](https://github.com/TheAssassin/AppImageLauncher)                                                                                                   | AppImage interceptor (`systemd-binfmt`)                        | No (GUI/daemon interceptor; v3.0.0 betas active)          | Yes (moves to `~/Applications` + `.desktop`)                | Linux                | No                     |
| [`AppImageUpdate`](https://github.com/AppImageCommunity/AppImageUpdate)                                                                                                 | Embedded-zsync AppImage delta updates                          | No (updater library/CLI)                                  | No                                                          | Linux                | No                     |

### Key notes on the strongest candidates

- **`Rishang/install-release` and `state.json`:**
  `install-release` tracks installed tools in `~/.config/install_release/state.json` and exposes
  `ir state` and `ir pull --url <URL>` to replay a remote `state.json` template across machines.
  However, **tracking or symlinking `state.json` directly is a poor dotfiles pattern**:
  - It conflates _desired state_ with _observed/runtime state_ (`tag_name`, `published_at`,
    `assets[].id`, `node_id`, `download_count`, `size`, `updated_at`, exact download URLs). Every
    release upgrade or `ir` run dirties git diffs.
  - It is **host-format specific**: your current `state.json` stores Fedora `.rpm` asset entries
    (`Heroic-2.22.4-linux-x86_64.rpm`, `ProtonPlus-0.6.10-fedora45-x86_64.rpm`), which do not
    apply on Debian/Ubuntu (`.deb`) or Arch (`.pkg.tar.zst`).
  - For repos with distro-versioned RPMs (like `ProtonPlus-0.6.10-fedora45-x86_64.rpm`), hard
    asset metadata risks breaking across Fedora release upgrades.
  - The README documents `ir pull --url <URL>`, not a local file path or declarative prune mode.
    (Exact `pull` CLI flags could not be inspected locally; see Gaps.)

- **`pkgforge/soar` (already partially configured in this repo):**
  This repository still contains `home/.config/soar/config.toml` (with `soarpkgs` +
  `desktop_integration = true`) and `home/.config/soar/packages.toml` (declaring `escrcpy` pinned
  to `3.3.1` with `asset_pattern = "Escrcpy-*-{os}-{arch}.*"`, plus `pince` `0.10.2`).
  - Soar supports declarative management via `packages.toml` and **`soar apply --prune`**,
    floating versions (`*` / forge latest tracking), minisign-verified repositories, and
    freedesktop `.desktop`/icon integration under `~/.local/share/soar`.
  - **Hard boundary:** Soar manages **portable, distro-independent formats** (static binaries,
    AppImages, AppBundles, FlatImages, RunImages, `onelf`). It does **not** install `.rpm` or
    `.deb` packages into the host `rpm`/`dpkg` database. Companion PkgForge tooling deals with
    packaging/caching (`bincache`, `appbundle`), not host `.rpm`/`.deb` management.
  - None of the 8 target apps (nor `espanso`) appeared in `pkgforge/soarpkgs` searches, though
    `packages.toml` can track direct GitHub release AppImages like `escrcpy` without needing a
    `soarpkgs` recipe.

- **`ivan-hc/AM` / `AppMan`:**
  Acts like an AUR helper for AppImages and portable apps. `AM` installs system-wide; `AppMan`
  runs rootless in user space. Its install scripts can extract payloads from `.deb` or archive
  files into standalone portable directories rather than registering system `.deb`/`.rpm` packages.
  It offers `am clone` / `am-clone.source` to export and replay an app list, which is batch-clone
  rather than full declarative reconciliation with pruning. Note `AM`'s docs explicitly warn that
  `AppImageLauncher` (`.deb`/`.rpm`) can conflict with `systemd-binfmt` handling.

- **`mijorus/gearlever`:**
  Since v3.0.0, Gear Lever exposes a solid CLI (`--integrate`, `--update`, `--remove`,
  `--list-installed --json`, `--list-updates --json`, `--set-update-source`, `--fetch-updates`).
  It is distributed via Flatpak (`it.mijorus.gearlever`) and supported by `topgrade`. It has no
  native declarative manifest or `apply`, though it would make a clean AppImage backend called by
  a `mise` package manager plugin.

- **`wimpysworld/deb-get` and `pacstall/pacstall`:**
  Both are Debian/Ubuntu-only, so neither covers Fedora or Arch. `deb-get` excels at clean Deb822
  `.sources` + `.deb` updates from GitHub/GitLab/PPAs and has a `topgrade` step, plus
  `/etc/deb-get/` local overrides, but lacks a declarative apply manifest. `pacstall` covers 4 of
  the 9 apps via `.pacscript` files.

- **CLI binary fetchers (`eget`, `ubi`, `bin`, `dbin`):**
  Unsuitable as replacements for `install-release --pkg`: they target standalone CLI executables
  and archives, not desktop `.rpm`/`.deb` installation or `.desktop`/icon/service integration.

- **`topgrade` synergy:**
  `home/.config/mise/config.toml` already includes `topgrade = "latest"`. Upstream
  [`topgrade-rs/topgrade`](https://github.com/topgrade-rs/topgrade) has built-in steps for
  `soar`, `install-release`, `deb-get`, `am`/`appman` (merged in v17.15.0), and `gearlever`, so
  ongoing upgrades integrate cleanly with whichever tool you pick.

---

## 3. Per-App Availability Matrix

### Table A: Upstream GitHub release assets & repo status

| App (current `state.json` entry)                              | GitHub Linux assets                                                                                      | Notable upstream / repo quirks                                                                                                                                        |
| ------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Heroic Games Launcher** (`v2.22.4`, `rpm`)                  | `.rpm`, `.deb`, `.AppImage`, `pacman`, `.tar.xz`                                                         | Already `aur:heroic-games-launcher-bin` in `mise.arch.toml`; `install-release` hook in Fedora & Debian.                                                               |
| **MarkText** (`v0.24.0`, `rpm`)                               | `.rpm`, `.deb`, `.AppImage`, `.tar.gz`                                                                   | `mise.linux.toml` manages `~/.config/marktext/{dataCenter,preferences}.json` — Flatpak moves config under `~/.var/app/com.github.marktext.marktext/config/marktext/`. |
| **SourceGit** (`v2026.26`, `rpm`)                             | `.rpm` (confirmed in `state.json`), `.deb`, `.AppImage`                                                  | Repo URL `sourcegit-scm/sourcegit` downloads from `sourcegit-org/sourcegit`. Already `aur:sourcegit-bin` in `mise.arch.toml`.                                         |
| **Orca** (`stablyai/orca`, `v1.4.323`, `rpm`, pkg `orca-ide`) | `.rpm`, `.deb`, `.AppImage`, headless server `.tar.gz`                                                   | Fast-moving releases; no pacman release asset. Distinct from `orca-slicer` / GNOME Orca.                                                                              |
| **GitVolt** (`v2.3.0`, `rpm`)                                 | `.rpm`, `.deb`, `.pkg.tar.zst` (**no `.AppImage`**)                                                      | Formerly GitBolt. Upstream omits AppImage due to CEF backend design.                                                                                                  |
| **RustDesk** (`1.5.5`, `rpm`)                                 | `.rpm` (Fedora + SUSE), `.deb`, `.AppImage`, `.flatpak`                                                  | `.rpm`/`.deb` register a `systemd` service for unattended access; `.AppImage`/Flatpak do not.                                                                         |
| **ProtonPlus** (`v0.6.10`, `rpm`)                             | Fedora-versioned `.rpm` (`fedora45`), native `.deb`/Arch, `.AppImage` (DwarFS/SquashFS)                  | Asset name embeds Fedora version (`ProtonPlus-0.6.10-fedora45-x86_64.rpm`), brittle across Fedora upgrades.                                                           |
| **Escrcpy** (`v3.3.1`, `AppImage`)                            | `.deb`, `.AppImage`, `.flatpak` (**no `.rpm`**)                                                          | Already declared in `home/.config/soar/packages.toml` (pinned `3.3.1`).                                                                                               |
| **Espanso** _(bonus, `mise.debian.toml`)_                     | `.deb` (`espanso-debian-wayland-amd64.deb`, `x11`), X11 `.AppImage` (**no `.rpm`, no Wayland AppImage**) | Already `dnf:espanso-wayland` (Terra) in `mise.fedora.toml` and `aur:espanso-wayland` in `mise.arch.toml`. `mise.linux.toml` runs `setcap cap_dac_override+p`.        |

### Table B: Distribution & third-party channel coverage

Legend: **Yes** = verified present; **No** = not found in targeted primary-source search;
**?** = conflicting or unverified (see Gaps).

| App                   | Flathub                              | Fedora / RPM Fusion | Terra                          | Copr                               | AUR                                                     | Chaotic-AUR         | Nixpkgs                               | `soarpkgs` | `ivan-hc/AM`                  | `deb-get`                          | `pacstall`                        |
| --------------------- | ------------------------------------ | ------------------- | ------------------------------ | ---------------------------------- | ------------------------------------------------------- | ------------------- | ------------------------------------- | ---------- | ----------------------------- | ---------------------------------- | --------------------------------- |
| **Heroic**            | Yes (`com.heroicgameslauncher.hgl`)  | No                  | No                             | Yes (`atim/heroic-games-launcher`) | Yes (`heroic-games-launcher-bin`)                       | Yes                 | Yes (`heroic`)                        | No         | Yes (`heroic-games-launcher`) | Yes (`heroic`)                     | Yes (`heroic-games-launcher-deb`) |
| **MarkText**          | Yes (`com.github.marktext.marktext`) | No                  | No                             | Yes (`linuxguy123/marktext`)       | Yes (`marktext-bin`)                                    | No                  | Yes (`marktext`)                      | No         | Yes (`marktext`)              | Yes (`marktext`)                   | Yes (`marktext-deb`)              |
| **SourceGit**         | No (manifest/sandbox discussions)    | No                  | No                             | No                                 | Yes (`sourcegit-bin`)                                   | No                  | Yes (`sourcegit`)                     | No         | ? (secondary hit only)        | No                                 | No                                |
| **Orca** (`stablyai`) | No                                   | No                  | No                             | No                                 | Yes (`onorca-bin` / `orca-ade-bin` / `stably-orca-bin`) | No                  | No                                    | No         | Yes (`orca`)                  | No                                 | No                                |
| **GitVolt**           | No                                   | No                  | No                             | No                                 | No (manual `pacman -U`)                                 | No                  | No                                    | No         | No                            | No                                 | No                                |
| **RustDesk**          | Yes (`com.rustdesk.RustDesk`)        | No                  | No (SELinux pkg/requests only) | Yes (`surfzoid/rustdesk`)          | Yes (`rustdesk-bin`)                                    | No                  | Yes (`rustdesk` / `rustdesk-flutter`) | No         | No                            | Yes (`rustdesk`)                   | Yes (`rustdesk-deb`)              |
| **ProtonPlus**        | Yes (`com.vysp3r.ProtonPlus`)        | No                  | ? (conflict: see Gaps)         | Yes (`wehagy/protonplus`)          | Yes (`protonplus`, `protonplus-bin`)                    | No                  | Yes (`protonplus`)                    | No         | Yes (`protonplus`)            | No                                 | Yes (`protonplus`)                |
| **Escrcpy**           | No (not on `flathub.org/apps`)       | No                  | No                             | Yes (`biyuan/software`)            | Yes (`escrcpy`, `escrcpy-bin`)                          | No                  | No                                    | No         | Yes (`escrcpy`)               | No                                 | No                                |
| **Espanso**           | No (companion `espansoGUI` only)     | No                  | Yes (`espanso-wayland`)        | —                                  | Yes (`espanso-wayland`)                                 | Yes (`espanso-git`) | Yes (`espanso`, `espanso-wayland`)    | No         | Yes (`espanso`)               | Yes (`espanso`, `espanso-wayland`) | No                                |

_Count summary:_

- **Covered on Flathub:** 4 of 8 `state.json` apps (`Heroic`, `MarkText`, `RustDesk`,
  `ProtonPlus`).
- **Covered in Nixpkgs:** 6 of 9 apps (all except `Orca`, `GitVolt`, `Escrcpy`).
- **Covered on Arch (AUR):** 7 of 9 apps (all except `GitVolt`; `Heroic` and `Espanso` also in
  Chaotic-AUR).
- **Genuinely requiring GitHub releases or AppImages across multiple distros:** **`gitvolt`**,
  **`orca`**, **`escrcpy`**, **`sourcegit`** (on Fedora/Debian), and **`espanso`** (on Debian).
  Add `rustdesk` only if you need the `.rpm`/`.deb` `systemd` service for unattended access.

---

## 4. Ranked Options Tailored to This Repository

This repo already runs `mise bootstrap` across Fedora (RPM Fusion + `home:mkittler` + Terra),
Arch (Chaotic-AUR + `yay`/`paru`), Debian/Ubuntu (`apt`/`nala` + PPAs + Mozilla repo), and Linux
(`flatpak-user:` + `nix:`), with `topgrade = "latest"` in `home/.config/mise/config.toml`.

### Option 1 (Best foundation): Move covered apps to native repos / Flathub / Nix

Eliminates most third-party installer complexity immediately using mechanisms already enabled in
`mise.{linux,fedora,arch,debian}.toml`:

- Move **`HeroicGamesLauncher`** and **`ProtonPlus`** to `flatpak-user:` in `mise.linux.toml`
  (drop `ProtonPlus`'s brittle `fedora45` RPM and stop duplicating `Heroic` across Fedora/Debian
  hooks; optionally keep `aur:heroic-games-launcher-bin` on Arch if preferred over Flatpak).
- Move **`marktext`** to `flatpak-user:com.github.marktext.marktext` **if** you also redirect its
  `~/.config/marktext/*.json` dotfile targets to
  `~/.var/app/com.github.marktext.marktext/config/marktext/` (or use `nix:marktext` / Copr on
  Fedora and `deb-get` on Debian).
- Move **`rustdesk`** to `flatpak-user:com.rustdesk.RustDesk` **only if** you do not need
  unattended access (`systemd` service); otherwise keep `.rpm`/`.deb` via Option 2 (or Copr /
  `aur:rustdesk-bin`).
- Keep **`espanso`** on `dnf:espanso-wayland` (Fedora) and `aur:espanso-wayland` (Arch); on
  Debian, either keep Option 2 for `espanso-debian-wayland-amd64.deb` or use `deb-get`.
- **Remaining GitHub-release core:** `gitvolt`, `orca`, `escrcpy`, `sourcegit` (Fedora/Debian),
  plus `espanso` (Debian) and optionally `rustdesk` (if unattended service is required).

### Option 2 (Best mechanism for the remaining `.rpm`/`.deb`/`.AppImage` apps): Custom `[bootstrap.plugins]` Lua plugin

Write a small, repo-owned `mise` package manager plugin (e.g., `mise-install-release`) implementing
the 4 Lua hooks described in Section 1:

- **Phase A (fastest, ~80–150 LOC):** Wrap `install-release` (already installed in `[tools]`
  before phase 8!). Replace the imperative `post-tools` shell hooks in `mise.fedora.toml` and
  `mise.debian.toml` with declarative entries:

  ```toml
  [bootstrap.plugins]
  ir = "https://github.com/<you>/mise-install-release#v0.1.0"

  [bootstrap.packages]
  "ir:GitVoltApp/gitvolt" = "latest"
  "ir:stablyai/orca" = "latest"
  "ir:sourcegit-scm/sourcegit" = "latest"
  ```

  Encode optional asset filter hints (like `espanso`'s `wayland`) either via a query/suffix or a
  small TOML map in dotfiles. You immediately get `mise bootstrap status`, `plan`, `apply`,
  `upgrade`, and `prune` — while keeping `install-release` in `topgrade` if desired.

- **Phase B (optional hardening, ~250–400 LOC):** Replace `install-release` calls inside the
  plugin with direct GitHub Releases API resolution + `dnf5`/`apt`/`pacman -U` (for `.rpm`/`.deb`/
  `.pkg.tar.zst`) and `gearlever --integrate` (for `.AppImage`). That removes the `install-release`
  runtime dependency, fixes `fedora$(rpm -E %fedora)` matching for ProtonPlus-style RPMs, handles
  `sourcegit-scm` -> `sourcegit-org` cleanly, and lets you remove `state.json` entirely.

### Option 3 (Best companion specifically for AppImages): Re-enable `pkgforge/soar`

Because `home/.config/soar/config.toml` and `home/.config/soar/packages.toml` already exist in
this repository, re-enabling Soar is the lowest-effort declarative AppImage solution (`soar apply
--prune` + `topgrade`):

- Fits **`escrcpy`** cleanly (it is already in `home/.config/soar/packages.toml`, and upstream has
  no `.rpm` and no Flathub listing) and can also manage **`orca`** if you switch it to AppImage.
- **Does not solve** `.rpm`/`.deb`/`.pkg.tar.zst` apps (`gitvolt` has no AppImage at all;
  `rustdesk` needs `.rpm`/`.deb` for its `systemd` service; `espanso` has no Wayland AppImage).
- Note: pinning `version = "3.3.1"` in `packages.toml` stops auto-updates unless switched to a
  floating version specifier (verify exact current `soar` floating syntax before changing).

### Option 4 (Distro-specific supplements): `AM`/`AppMan` or `deb-get`

- **`AM`/`AppMan`:** Worth considering only if you want a large community-maintained AppImage
  catalog (covers `heroic`, `marktext`, `protonplus`, `escrcpy`, `orca`, `espanso`). Still lacks
  `gitvolt` and `rustdesk`, does not manage native `.rpm`/`.deb` DB packages, and offers only
  `am clone` (`am-clone.source`) rather than true declarative reconciliation with pruning.
- **`deb-get`:** Strong fit **only on Debian/Ubuntu** for `.deb` apps (`heroic`, `marktext`,
  `rustdesk`, `espanso`), with clean Deb822 `.sources` management and `topgrade` support. Still
  misses `sourcegit`, `orca`, `gitvolt`, `protonplus`, and `escrcpy`, and does nothing on Fedora
  or Arch.

---

## 5. Gaps & Uncertainties

- **Commit `fc64100` not inspected:** The shell hook in this environment attempted to invoke `rtk`
  (not found in `PATH`) for `git`/`ls`, so the exact reason Soar's bootstrap step was removed in
  `fc64100` could not be verified.
- **`install-release` CLI flags not verified locally:** `install-release` was not on `PATH` in
  the sandbox, so exact flags for `ir pull` (local file support, pinning, prune behavior) and
  `ir remove`/`uninstall` (needed for `PackageUninstall`) must be checked against the installed
  binary before implementing Option 2 Phase A.
- **`ProtonPlus` in Terra (`?`):** `protonplus.vysp3r.com` lists a Fedora (Terra) package
  maintained by Owen Zimmerman, but searches of `github.com/terrapkg/packages` did not confirm a
  current spec path. Verify directly with `dnf info protonplus` on a Fedora machine with Terra
  enabled.
- **`sourcegit` in `ivan-hc/AM` (`?`):** A `github.io` page referenced `sourcegit` in an AppImage
  catalog, but no file inside `github.com/ivan-hc/AM` was directly returned.
- **`sourcegit` GitHub assets discrepancy:** One search summary claimed SourceGit only ships
  `.deb`/AppImage on Linux, whereas local `state.json` proves `sourcegit-2026.26-1.x86_64.rpm` is
  published under `sourcegit-org/sourcegit` releases. Trust `state.json` / direct release API.
- **`escrcpy` Flathub misinformation caught:** Secondary sites (`sourceforge.net`,
  `alternativeto.net`) claimed `io.github.escrcpy.escrcpy` exists on Flathub, but direct queries
  of `flathub.org/apps` and `viarotel-org/escrcpy` confirmed it is **not** on Flathub (upstream
  even disabled uncommon Flatpak builds).
- **Chaotic-AUR coverage:** Searches of `github.com/chaotic-aur` confirmed `heroic` and `espanso`
  only; absence of search hits for the remaining 7 apps does not prove they are absent from the
  live mirror index.
- **`soarpkgs` completeness:** `pkgs.pkgforge.dev` was not browsed directly; no matches were
  found in `github.com/pkgforge/soarpkgs` search results.
- **`mise` `bootstrap/plugins.html` URL & local plugin path config:** `mise.jdx.dev` docs confirm
  `plugins/package-manager-plugins.html`, Git URLs with `#ref` / `git::...//dir?ref=...`, and
  `mise plugins link`; whether `[bootstrap.plugins]` accepts a direct local filesystem path was
  not confirmed. Likewise, whether `mise`'s `dnf:`/`apt:` managers ever pass through raw `.rpm`/
  `.deb` URLs was not documented.
- **`stablyai/orca` AUR fragmentation:** Three similarly named AUR entries surfaced
  (`onorca-bin`, `orca-ade-bin`, `stably-orca-bin`); maintainer activity and relation to
  `stablyai/orca` were not audited.
- **`topgrade` support** for `pacstall`, `zap`, `dbin`, `eget`, `ubi`, and `bin` was not checked.

---

## 6. Sources

### Local repository and host state read

- `/home/mr-fw16/.config/install_release/state.json`
- `home/.config/soar/config.toml`
- `home/.config/soar/packages.toml`
- `home/.config/mise/config.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.fedora.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.debian.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.arch.toml`
- `home/.config/mise/conf.d/os-bootstrap/mise.linux.toml`
- Local CLI output: `mise --version` (`2026.12.16 linux-x64`), `mise bootstrap --help`,
  `mise bootstrap plugins --help`, `mise bootstrap packages --help`

### Primary external sources

- `mise` bootstrap flow: <https://mise.jdx.dev/bootstrap.html#how-it-runs>
- `mise` bootstrap packages: <https://mise.jdx.dev/bootstrap/packages/>
- `mise` package manager plugins: <https://mise.jdx.dev/plugins/package-manager-plugins.html>
- `mise` GitHub backend: <https://mise.jdx.dev/dev-tools/backends/github.html>
- `mise` repository: <https://github.com/jdx/mise>
- `install-release`: <https://github.com/Rishang/install-release>
- `soar` and `soarpkgs`: <https://github.com/pkgforge/soar>, <https://github.com/pkgforge/soarpkgs>
- `AM` / `AppMan`: <https://github.com/ivan-hc/AM>, <https://github.com/ivan-hc/AM/tree/main/programs/x86_64>
- `gearlever`: <https://github.com/mijorus/gearlever>
- `deb-get`: <https://github.com/wimpysworld/deb-get>, <https://github.com/wimpysworld/deb-get/tree/main/01-main/packages>
- `pacstall` & recipes: <https://github.com/pacstall/pacstall>, <https://github.com/pacstall/pacstall-programs>
- `zap`: <https://github.com/srevinsaju/zap>
- `dbin`: <https://github.com/xplshn/dbin>
- `eget`, `ubi`, `bin`: <https://github.com/zyedidia/eget>, <https://github.com/houseabsolute/ubi>, <https://github.com/marcosnils/bin>
- `AppImageLauncher`: <https://github.com/TheAssassin/AppImageLauncher>
- `AppImageUpdate`: <https://github.com/AppImageCommunity/AppImageUpdate>
- `topgrade`: <https://github.com/topgrade-rs/topgrade>
- Distro package trees: <https://github.com/terrapkg/packages>, <https://github.com/chaotic-aur/packages>, <https://github.com/NixOS/nixpkgs>
- Upstream releases and docs:
  - <https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/releases>
  - <https://github.com/marktext/marktext/releases>
  - <https://github.com/sourcegit-org/sourcegit/releases>
  - <https://github.com/stablyai/orca/releases>
  - <https://github.com/GitVoltApp/gitvolt/releases>
  - <https://github.com/rustdesk/rustdesk/releases>
  - <https://github.com/Vysp3r/ProtonPlus/releases>, <https://protonplus.vysp3r.com/>
  - <https://github.com/viarotel-org/escrcpy/releases>
  - <https://github.com/espanso/espanso/releases>

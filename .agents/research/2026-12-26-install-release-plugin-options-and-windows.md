# `Rishang/install-release` Options, Windows Support, and `jdx/mise` Plugin Design

Date: 2026-12-26

## Executive Summary

Primary-source inspection of `Rishang/install-release` (`48a4a284`, v0.9.4, 2026-12-11) and `jdx/mise` (`main` at `d18e6bf4`, plus `v2026.12.16` for `vfox` shell behavior) reveals four critical facts that directly affect `src/mise-install-release/`:

1. **`Rishang/install-release` does not support native Windows.** It exits with status `1` during startup on Windows
   because `InstallRelease/config.py` has no `"windows"` entry in `_PATHS`. Its Windows CI build is commented out in
   `.github/workflows/build-binary.yml`, binary installation rejects non-Linux/macOS hosts, package mode rejects
   non-Linux hosts, `.exe`/`.msi` are in `PENALTY_EXTENSIONS`, and Docker wrappers emit `#!/bin/sh` scripts.
2. **Existing `src/mise-install-release/` has four concrete cross-platform and state bugs** relative to upstream source:
   - `state_path()` checks `XDG_CONFIG_HOME` and `~/.config/install_release/state.json`, whereas upstream ignores `XDG_CONFIG_HOME` on Linux and uses `~/Library/.config/install_release/state.json` on macOS (`darwin`).
   - `mise.plugin.toml` advertises `os = ["linux", "macos"]`, yet `install-release get --pkg` fails early on macOS because `detect_package_type_from_os_release()` only supports Linux.
   - `read_state()` keys only by normalized `entry.url` and filters to `install_method == "package"`, which breaks `mise@` entries (whose `entry.url` is the resolved GitHub URL, not `mise@...`), `hold_update` reconciliation, binary installs, and same-repo dual installs with different `--name` values.
   - `cmd.exec('... "$IR_URL"', { env = ... })` uses POSIX variable syntax, which would break on Windows because `mise` runs Lua plugin commands via `cmd /C` on Windows (and `sh -c` on Unix), **ignoring** `windows_default_inline_shell_args`.
3. **`jdx/mise` `[bootstrap.packages]` does not pass custom per-package options to plugins.** `PackageOptionsTomlConfig` uses `#[serde(deny_unknown_fields)]`, and `PackagePluginManager` only forwards `{ name, version }` to Lua hooks. `[bootstrap.plugins]` only accepts a git URL string or `{ url, version, version_prefix }` (experimental).
4. **Recommended design:** Keep a single `ir` plugin and use **query-string options on the package key** (Option A), extending the existing `?file=` convention to `?type=pkg|binary&file=...&name=...&hold=true|false&docker_opts=...` (with percent-encoding for special characters). Keep `type=pkg` as the default for compatibility with all 13 existing `ir:` entries in `mise.{fedora,debian}.toml`
   (switch to `type=binary` only if macOS/CLI parity outweighs migration churn). Restrict `mise.plugin.toml` to `os = ["linux", "macos"]` (never `"windows"` until upstream adds Windows support), enforce `type=binary` on macOS, fix `state_path()` for Linux/macOS, and keep `mise`'s `cmd.exec` shell differences explicit.

---

## 1. `Rishang/install-release` CLI, Sources, and Schemas

All references below come from `Rishang/install-release` commit `48a4a28444dc08626110f3bc007c9da5585ad3db` (`pyproject.toml` version `0.9.4`).

### 1.1 Complete CLI surface (`InstallRelease/cli.py`)

Shared option aliases: `-v` / `--verbose`, `-q` / `--quiet`, `-F` / `--force`, `-y` / `--yes`.

| Command   | Positional args   | Flags / options                                                                                                                                                                 | Notes                                                                                                                                                                                                                                                                     |
| --------- | ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `get`     | `url`             | `-v`/`--verbose`, `-q`/`--quiet`, `-t`/`--tag <str>`, `-f`/`--file <str>`, `-n`/`--name <str>`, `-y` (approve; no `--yes` alias on `get`), `--pkg`, `--docker-opts <str\|None>` | Inline `:tag` is parsed on `mise@<tool>:<tag>` and `docker@<image>:<tag>` when `--tag` is empty (`cli.py:104-107`). Passing `--tag` sets `hold=True` (`cli.py:113`).                                                                                                      |
| `upgrade` | `name` (optional) | `-v`/`--verbose`, `-q`/`--quiet`, `-F`/`--force`, `-y`/`--yes`, `--pkg`                                                                                                         | Matches `name` against `irKey.parse(k).name` (`cli_interact.py:130`). `--pkg` skips non-packages (`cli_interact.py:147-148`). Skips all entries with `hold_update` truthy (`cli_interact.py:150`).                                                                        |
| `ls`      | —                 | `--hold`, `--json`                                                                                                                                                              | `--json` outputs array of `{ name, version, type, hold, url, description }` (`cli_interact.py:303-315`).                                                                                                                                                                  |
| `info`    | `name` (required) | —                                                                                                                                                                               | Prints table of `Name`, `Description`, `Url`; exits `1` if missing (`cli_interact.py:345-366`).                                                                                                                                                                           |
| `rm`      | `name`            | `-v`/`--verbose`                                                                                                                                                                | Removes first matching `irKey.parse(k).name`, uninstalling package (`release.package_name or name`) or deleting `dest/<name>` binary (`cli_interact.py:369-413`).                                                                                                         |
| `config`  | —                 | `-v`/`--verbose`, `--github-token <str>`, `--gitlab-token <str>`, `--codeberg-token <str>`, `--host <str>`, `--path <str>`, `--pre-release`/`--no-pre-release`                  | Without `--host`, `--gitlab-token` writes key `gitlab.com` and `--codeberg-token` writes `codeberg.org` (`cli.py:216-231`).                                                                                                                                               |
| `state`   | —                 | `-v`/`--verbose`                                                                                                                                                                | Prints raw `state.json` file contents (`cli_interact.py:276-281`).                                                                                                                                                                                                        |
| `pull`    | —                 | `-v`/`--verbose`, `--url <str>`, `-O` (override version)                                                                                                                        | Fetches remote JSON from HTTP URL via `requests_session.get(url)` (no local file path support). Prompts `(Y/n)` interactively and passes only `url`, `version`, `prompt=False`, `name` — dropping `pkg`, `asset_file`, `docker_opts`, `hold` (`cli_interact.py:428-469`). |
| `hold`    | `name`            | `--unset`                                                                                                                                                                       | Sets `hold_update = not unset` on the first matching `irKey.parse(k).name` and saves state (`cli_interact.py:416-425`).                                                                                                                                                   |
| `me`      | —                 | `-U`/`--upgrade`, `--version`                                                                                                                                                   | Prints local version or runs `<basename> get https://github.com/Rishang/install-release -n <basename>` via `os.system` (`cli.py:296-333`).                                                                                                                                |

Note on `get -y`: unlike `upgrade`, `get` only registers short flag `-y`, not `--yes` (`cli.py:92`).

### 1.2 Supported URL / source syntaxes (`providers/base.py`, `cli_interact.py`, `providers/git/`)

| User input syntax                              | Internal state-key URL prefix | Handler                  | Resolution details                                                                                                                                               |
| ---------------------------------------------- | ----------------------------- | ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `https://github.com/<owner>/<repo>`            | `https://github.com`          | `GitHubInfo`             | `cli_interact.py:88` truncates non-prefixed URLs to first 5 `/`-separated segments (`"/".join(url.split("/")[:5])`).                                             |
| `https://gitlab.com/<owner>/<repo>`            | `https://gitlab.com`          | `GitlabInfo`             | Uses GitLab `/api/v4/projects/<encoded_path>/releases`. Public URLs are truncated to 5 segments (`gitlab.com/<owner>/<repo>`), so subgroups require `gitlab@`.   |
| `https://codeberg.org/<owner>/<repo>`          | `https://codeberg.org`        | `ForgejoInfo`            | Uses Forgejo `/api/v1/repos/<owner>/<repo>`. Also truncated to 5 segments.                                                                                       |
| `gitlab@<host>/<group>[/<subgroup>...]/<repo>` | `gitlab@`                     | `SelfHostedGitlabInfo`   | Full path depth preserved for GitLab subgroups (`cli_interact.py:84-86`, `git/base.py:29-40`). Assumes `https://`.                                               |
| `forgejo@<host>/<owner>/<repo>`                | `forgejo@`                    | `SelfHostedForgejoInfo`  | Assumes `https://`. Uses last two path segments as `(owner, repo)` (`forgejo.py:96-99`).                                                                         |
| `mise@<tool>[:<tag>]`                          | `mise:`                       | `MiseInteractProvider`   | Resolves `jdx/mise` registry TOML -> first `aqua:` backend -> `aquaproj/aqua-registry` YAML (`github_release` or `http` types only; `mise/registry.py:165-171`). |
| `docker@<image>[:<tag>]`                       | `docker:`                     | `DockerInteractProvider` | Prepends `library/` when `<image>` has no `/` (`docker/main.py:114-116`). Default tag is `latest`.                                                               |

Internal `mise:` and `docker:` prefixes are also accepted by `get` so `upgrade` and `pull_state` can replay stored state keys (`cli_interact.py:72-83`). Note that `Provider.resolve_provider()` does **not** match arbitrary self-hosted `https://` GitLab/Forgejo URLs without the `gitlab@`/`forgejo@` prefix (`providers/base.py:8-16, 30-35`).

### 1.3 Exact `config.json` and `state.json` schemas

#### `config.json` (`InstallRelease/schemas.py:8-15`, `InstallRelease/config.py:55-86`)

Wrapped under top-level key `"config"` (via `cache_config.set("config", new_config)`):

| Field            | Type             | Default                | Notes                                                                                                            |
| ---------------- | ---------------- | ---------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `token`          | `str \| None`    | `""`                   | GitHub token (`HTTPBasicAuth("user", token)` in `github.py:42`).                                                 |
| `gitlab_token`   | `dict[str, str]` | `{"gitlab.com": ""}`   | Per-host `PRIVATE-TOKEN` map. Auto-migrated from legacy flat string (`config.py:70-86`).                         |
| `codeberg_token` | `dict[str, str]` | `{"codeberg.org": ""}` | Per-host `Authorization: token <tok>` map for Codeberg and self-hosted Forgejo.                                  |
| `path`           | `str \| None`    | `""`                   | Overrides default binary destination (`~/bin`) when non-empty and not `"null"`.                                  |
| `pre_release`    | `bool \| None`   | `False`                | Global pre-release toggle. Used by `get`, `upgrade`, and `mise@` resolution; **no per-package CLI flag exists**. |

#### `state.json` (`InstallRelease/schemas.py:18-32`, `InstallRelease/providers/git/schemas.py:8-55`)

Top-level JSON object keyed by `irKey.build(url, name)` = `"<url>#<name>"` (parsed via `rpartition("#")`). Each value serializes a `Release` dataclass:

| Field                  | Type                  | Default    | Notes                                                                                                                                                                                         |
| ---------------------- | --------------------- | ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `url`                  | `str`                 | required   | For Git: repo URL (`gitlab@`/`forgejo@` kept verbatim). For `docker@`: `"docker@<cli_image>"` (without `library/`). For `mise@`: `"https://github.com/<owner>/<repo>"` (not `mise@<tool>`!).  |
| `name`                 | `str`                 | required   | Repo/tool/image name stored in the `Release` object.                                                                                                                                          |
| `tag_name`             | `str`                 | required   | Installed release tag, mise version, or Docker tag.                                                                                                                                           |
| `prerelease`           | `bool`                | required   | Whether release was marked prerelease (`False` for `mise@`/`docker@`).                                                                                                                        |
| `published_at`         | `str`                 | required   | ISO 8601 timestamp (UTC `Z` or offset-aware).                                                                                                                                                 |
| `assets`               | `list[ReleaseAssets]` | required   | 1 selected asset for Git/`mise@`; `[]` for `docker@`. Fields: `browser_download_url`, `content_type`, `created_at`, `download_count`, `id`, `name`, `node_id`, `size`, `state`, `updated_at`. |
| `description`          | `str \| None`         | `None`     | Repo/registry description or `"Docker image wrapper: <ref>"`.                                                                                                                                 |
| `docker_opts`          | `str \| None`         | `None`     | Extra flags appended inside Docker wrapper script.                                                                                                                                            |
| `hold_update`          | `bool \| None`        | `False`    | When truthy, `upgrade` skips this entry.                                                                                                                                                      |
| `custom_release_words` | `list[str] \| None`   | `None`     | Saved words derived from `--file` or interactive selection (`to_words(stem)`).                                                                                                                |
| `package_type`         | `str \| None`         | `"binary"` | **All valid values:** `"deb"`, `"rpm"`, `"AppImage"`, `"binary"` (`git/schemas.py:9`). Lowercase `"appimage"` is normalized to `"AppImage"`.                                                  |
| `install_method`       | `str \| None`         | `"binary"` | **All valid values:** `"binary"`, `"package"` (`git/schemas.py:8`). There is **no** `"docker"` or `"mise"` value; both save as `"binary"` / `"binary"`.                                       |
| `package_name`         | `str \| None`         | `None`     | Actual package name read from `dpkg-deb -f ... Package` or `rpm -qp --queryformat '%{NAME}'` (e.g., `orca-ide` vs repo `orca`). `None` for AppImage/binary.                                   |

Any other value for `install_method` or `package_type` raises `ValueError` in `Release.__post_init__` (`git/schemas.py:57-63`).

### 1.4 Config, state, and binary paths across OSes (`InstallRelease/config.py`, `state.py`)

`InstallRelease/config.py:12-25` hardcodes `_PATHS` using `HOME = os.path.expanduser("~")` and looks up `platform.system().lower()`:

| Platform (`platform.system().lower()`) | `state.json`                                       | `config.json`                                       | Default binary `dest`    |
| -------------------------------------- | -------------------------------------------------- | --------------------------------------------------- | ------------------------ |
| `"linux"`                              | `$HOME/.config/install_release/state.json`         | `$HOME/.config/install_release/config.json`         | `$HOME/bin`              |
| `"darwin"`                             | `$HOME/Library/.config/install_release/state.json` | `$HOME/Library/.config/install_release/config.json` | `$HOME/bin`              |
| `"windows"`                            | **Missing** -> `exit(1)`                           | **Missing** -> `exit(1)`                            | **Missing** -> `exit(1)` |

`XDG_CONFIG_HOME`, `APPDATA`, `LOCALAPPDATA`, and `platformdirs` are **not** used anywhere in `install-release`. Setting `installState=test` overrides `state_path` and `config_path` to `../temp/temp-{state,config}.json` (`config.py:31-36`), but `dest` still calls `platform_path(paths=bin_path, alt=config_path_str)` and exits `1` on Windows unless `config.path` is set.

### 1.5 Environment variables and tokens

A full scan of all `.py` files in `InstallRelease/` found only four environment variable reads:

- `IR_DEBUG` (`cli.py:57`): `"true"` enables debug logging.
- `LOG_LEVEL` (`utils.py:78`): truthy value sets log level to `DEBUG`.
- `installState` (`config.py:31`): `"test"` redirects config/state paths to `../temp/`.
- `XDG_SESSION_DESKTOP` (`helper/release_scorer.py:85`): penalizes AppImage (`score *= 0.01`) when unset.

**No token environment variables are read.** `GITHUB_TOKEN`, `GH_TOKEN`, `GITLAB_TOKEN`, and `CODEBERG_TOKEN` are completely ignored; tokens come strictly from `config.json`.

### 1.6 `hold_update`, `custom_release_words`, `docker_opts`, `upgrade`, and name collisions

- **`hold_update`:**
  - `ir get -t <tag>` automatically sets `hold_update = True` (`cli.py:113`).
  - `DockerInteractProvider.get()` sets `hold_update = (image.tag != "latest")` (`docker/main.py:239`).
  - `ir upgrade` returns immediately if `release.hold_update` is truthy (`cli_interact.py:150`), even with `--force` or a named target.
  - `ir hold --unset <name>` clears `hold_update` (fixed in PR #304).
- **`custom_release_words`:**
  - Derived from `--file` via `_extract_words_from_filename()` (strips final extension, splits on `-`/`_`/`.`, drops digits and `"v"`/`"unknown"`). Also saved when a user picks an asset interactively.
  - When `custom_release_words` is present, `disable_adjustments = True` suppresses musl/glibc/native-pkg/AppImage penalties and prefers an asset whose tokenized name is a superset of the saved words (`release_scorer.py:210-213, 355-363`).
  - **Known upstream bug (open issue #345, open PR #342):** Because `to_words()` does not split on `.` inside `select_best()` and ties are not broken carefully, variant builds like `rustdesk-<ver>-x86_64-sciter.deb` can replace `rustdesk-<ver>-x86_64.deb` on upgrade when `--file` is not re-passed.
  - Note: `ir upgrade` does **not** re-pass `asset_file`, relying instead on `cached.custom_release_words` and `cached.assets[0].name` (exact filename match in `known_names`, `git/main.py:397-399`).
- **`docker_opts`:**
  - Passed verbatim into `WRAPPER_TEMPLATE` (`docker run --rm -i $termflag -v "${PWD}:/tmp/cmd" -w /tmp/cmd {docker_opts} {ref} {args}` in `providers/docker/config.py:7-11`).
  - When `--docker-opts` is omitted (`None`), `DockerInteractProvider.get()` preserves the cached `docker_opts`; passing `--docker-opts ""` clears it (`docker/main.py:212-214`).
  - `upgrade` forwards `state[k].docker_opts` (`cli_interact.py:231, 241`).
  - Non-Docker URLs log a warning and ignore `--docker-opts` (`cli_interact.py:74-77`).
- **`upgrade --pkg <name>` vs `upgrade <name>`:**
  - Both filter state keys by `irKey.parse(k).name == name` (`cli_interact.py:130`).
  - `--pkg` adds `if packages_only and not release.is_package: return` (`cli_interact.py:147-148`), so running `ir upgrade -y --pkg <name>` on a **binary** install silently does nothing and prints `"All tools are onto latest version"`.
  - Without `--pkg`, `upgrade <name>` puts the named tool in `first_batch` regardless of method, labels the batch `"packages"` if all entries are packages (else `"binaries"`), checks `sudo` for non-AppImage packages, and passes `pkg=pending.is_package` to `get()` (`cli_interact.py:189-266`).
  - `ir upgrade` checks Git/mise updates by `published_dt() > state[k].published_dt()` (Git) or `versions[0] != tag_name` (mise) or Docker manifest digest comparison (`docker buildx imagetools inspect` vs `docker inspect`, only when tag is `latest`).
- **Auto-fallback in non-`--pkg` mode:**
  - Even without `--pkg`, `GitInteractProvider.select()` auto-switches to `--pkg` mode if `get_release()` returns `False` and a native package or AppImage exists (`git/main.py:272-284`).
- **Name collisions and dual installs:**
  - `state_key` is `<url>#<toolname>`, where Git lowercases `toolname` (`repo_name.lower()` or `name.lower()`, `git/main.py:389`), whereas `mise@` and `docker@` keep `name` case verbatim (`mise/main.py:224`, `docker/main.py:199`).
  - Installing the same repo twice **without** distinct `--name` values overwrites the same `state_key` even if `install_method` differs.
  - Installing two different repos (or two entries of the same repo) with the **same** `--name` causes `rm`, `hold`, and `get_info` to act only on the **first** matching dict entry (`break`/`return`), while `upgrade` overwrites `first_batch[i.name]` / `pkg_batch[i.name]` with whichever key finishes last.
  - Therefore, dual installs of one repo (e.g., binary + package) **require distinct `--name` values**.

---

## 2. Windows Support in `Rishang/install-release`

**Verdict: Native Windows is unsupported in v0.9.4 (`48a4a284`); only WSL works.** The README explicitly scopes support to "Linux, macOS, and WSL" (`README.md:20`).

Every Windows blocker verified in source:

1. **Startup crash (`config.py:12-25`, `state.py:20-35`):** `_PATHS` defines only `"linux"` and `"darwin"`. Calling any subcommand on Windows prints `No state dir path set for windows` and calls `exit(1)`.
2. **CI builds disabled (`.github/workflows/build-binary.yml:31-34`):** The `windows-latest` (`install-release-windows.exe`) matrix entry is commented out. Only `linux-x86_64`, `linux-aarch64`, `darwin-aarch64`, and `darwin-x86_64` artifacts are built.
3. **Binary install blocked (`helper/install.py:37-44`):** `_install_binary()` checks `if system not in ("linux", "darwin"): return False` and runs POSIX `install <src> <target>`.
4. **Package mode blocked (`pkgs/main.py:26-28, 92-96`):** `detect_package_type_from_os_release()` logs `"Package installation is only supported on Linux"` and returns `None` whenever `system != "linux"`. `PackageInstaller.pkgs` registers only `"deb"`, `"rpm"`, and `"AppImage"`. There is no `.exe`, `.msi`, `.msix`, or `.zip` installer.
5. **Release scorer penalizes Windows installers (`helper/release_scorer.py:34-48`):** Despite `PACKAGE_ALIASES` listing `"exe": ["windows"]` and `"msi": ["windows"]`, `PENALTY_EXTENSIONS` penalizes both `".msi"` and `".exe"` by `0.5x`.
6. **Docker wrappers are POSIX shell scripts (`providers/docker/config.py:7-11`, `docker/main.py:165-177`):** Writes `#!/bin/sh` with `os.chmod(..., 0o755)` and no `.cmd`/`.ps1` shim.
7. **Archive/file helpers assume Unix:** `utils.py` invokes `7z` only on Linux (`utils.py:279`) and relies on `libmagic` (`python-magic`), which needs extra DLL setup on Windows. `cli.py:319` runs `os.system` in `me -U`.
8. **Silent no-op risk on `get --pkg` for macOS too:** Because `GitInteractProvider.get()` returns `None` (exit code `0`) when `self.package_mode and not self.package_type` (`git/main.py:384-386`), `--pkg` on macOS prints an error log and exits `0` without installing anything.
9. **GitHub issue tracker:** Searching `repo:Rishang/install-release windows` returned 23 hits — 22 Dependabot PRs and 1 closed unrelated bug (#45). No active Windows-support PR or open feature request exists.

(The `pyproject.toml:11` classifier `"Operating System :: OS Independent"` and `providers/mise/config.py:6` `"windows": "windows"` mapping are misleading remnants; the runtime code does not work on Windows.)

---

## 3. `jdx/mise` (`2026.12.x`) Plugin and Package Schema

Inspected against `jdx/mise` `main` (`d18e6bf4d7b8b6caff9d51424952cad351d2dc73`, 2026-12-26) and tag `v2026.12.16` for `vfox` shell defaults.

### 3.1 `PackageTomlConfig` and `PackageOptionsTomlConfig` (`crates/mise-config/src/packages.rs`)

A `[bootstrap.packages]` value is either a version string (`"latest"` or pin) or an options table with `#[serde(deny_unknown_fields)]`:

| Key                                 | Type                             | Applies to                                            |
| ----------------------------------- | -------------------------------- | ----------------------------------------------------- |
| `skip`                              | `bool`                           | All (excludes entry even if declared in lower config) |
| `version`                           | `String`                         | All (defaults to `"latest"`)                          |
| `os`                                | `String \| Vec<String>`          | All (OS or `os/arch` selector)                        |
| `env`                               | `String \| Vec<String>`          | All (mise environment selector)                       |
| `state`                             | `"present" \| "absent"`          | Managers supporting uninstall (not plugins)           |
| `names`                             | `BTreeMap<String, String>`       | Unprefixed package keys                               |
| `adopt`                             | `Option<bool>`                   | `brew-cask`, `macos-app`                              |
| `appdir`                            | `Option<String>`                 | `brew-cask`                                           |
| `url`, `sha256`, `artifact`, `cask` | `Option<String>`                 | `macos-app`                                           |
| `channel`, `classic`                | `Option<String>`, `Option<bool>` | `snap`                                                |
| `options`                           | `Vec<String>`                    | `brew` formula build options (PR #16791)              |

**No arbitrary or plugin-specific keys are allowed.** Unknown keys fail TOML parsing. `PackagePluginManager`
(`src/system/package_plugin.rs:288-296`) sends only `{ name, version }` in `VfoxPackageRequest`; it does not forward
`ManagerPackageOptions` or any table field from `PackageTomlConfig`. Searching `jdx/mise` issues/PRs for
`bootstrap.packages` and `package plugin` options found no open PR/issue/RFC for forwarding custom table options to
package manager plugins (PR #16791 added `options` specifically for Homebrew formula flags).

### 3.2 `[bootstrap.plugins]` schema (`crates/mise-config/src/bootstrap.rs:483-539`)

Each entry under `[bootstrap.plugins]` accepts only:

- A string Git URL (optionally `#<ref>` or `git::<url>//<dir>?ref=<ref>`).
- Or an experimental table (`experimental = true`, `deny_unknown_fields`): `{ url, version, version_prefix? }` (PR #17410).

No plugin configuration or options table exists under `[bootstrap.plugins]`.

### 3.3 `[bootstrap.packages]` key constraints (`crates/mise-config/src/bootstrap.rs:60`)

The JSON schema `propertyNames` pattern in `BootstrapTomlConfig.packages` is:

```regex
^([A-Za-z0-9_-]+:.+|[^:\s]+)$
```

- When prefixed by `<manager>:`, the pattern permits **any character** (`.+`) after the first `:`: `?`, `=`, `&`, `#`, `@`, `:`, `/`, `%`, and spaces are all accepted by the schema (inside quoted TOML keys).
- The `:` inside `docker@image:tag`, `mise@tool:1.2.3`, or `https://...` sits after the leading `ir:`, so it does not conflict with the prefix separator pattern.
- `gitlab@host/group/repo` and `forgejo@host/owner/repo` contain no `:` and also match cleanly.
- One edge case to watch in `mise bootstrap packages use`: `mise` documents `@<version>` parsing for `use` (`docs/bootstrap/packages/index.md:337-340`), so test `mise bootstrap packages use ir:gitlab@...` before relying on `use` (manual TOML declarations avoid that path).

### 3.4 `mise.plugin.toml` and `RUNTIME` (`schema/mise.plugin.json`, `crates/vfox/src/config.rs`, `runtime.rs`)

Under `[package-manager]`:

- `requires`: array of host binaries required on `PATH` (mise adds shims and global `[tools]`, not project tools or `_.path`).
- `supports_version_pins`: boolean (default `false`; `supports-version-pins` also accepted in schema).
- `os`: array of `"linux"`, `"macos"`, `"windows"` (compared against `Settings::get().os()` in `src/system/package_plugin.rs:176-181`).

**Platform string mismatch:** `RUNTIME.osType` returns `"darwin"` on macOS (`crates/vfox/src/config.rs:34-39`), `"linux"` on Linux, and `"windows"` on Windows — **not** `"macos"`. Always check `RUNTIME.osType == "darwin"` in Lua, not `"macos"`.

`mise` also enforces these hard rules in `docs/package-plugin-development.md`:

- Hooks must **never** call `sudo` (see Section 4 caveat about `install-release --pkg` calling `sudo` internally).
- Versions are compared via exact string equality (`==`).
- `PackageInstalled` must be side-effect-free and prompt-free.
- `PackageUpgrade` receives `ctx.update = true` and all installed entries (including already-current ones) so the hook can skip pinned/up-to-date items.
- `PackageUninstall` receives only packages mise saw transition from `missing` to `installed` and that no tracked trusted config declares.

### 3.5 `cmd.exec`, `os.getenv`, and `file.join_path` on Windows vs Unix

Verified in `crates/vfox/src/vfox.rs:96-99`, `crates/vfox/src/lua_mod/cmd.rs:137-169, 370-415, 571-620`, `crates/vfox/src/lua_mod/file.rs:11-21`, and `docs/plugin-lua-modules.md`:

- **Shell selection:** `mise` leaves `vfox.default_inline_shell` as `None` (verified on both `v2026.12.16` and `main`) specifically "so a plugin gets the same shell whatever the user's task shell is." Therefore:
  - Unix always runs `sh -c <command>`.
  - Windows always runs `cmd /s /C "<command>"`, **even when `windows_default_inline_shell_args` is set to PowerShell in `mise.toml`**.
- **Breaking bug with `"$IR_URL"` on Windows:** `cmd.exe` does not expand `$IR_URL`; it passes the literal text `$IR_URL`. Windows `cmd.exe` uses `%IR_URL%` (and PowerShell uses `$env:IR_URL`).
- **No argv-list API:** `cmd.exec` accepts only `(command_string)` or `(command_string, options_table)`. Passing a list as the command is not supported.
- **Explicit `shell` option:** `cmd.exec` and `cmd.stream` accept `options.shell = { "program", "arg1", ... }`
  (a Lua list of strings; validated in `cmd.rs:137-169`), which bypasses `sh`/`cmd` and appends `command` as the final
  argument. On Windows, `cmd.exec` works with `shell = { "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command" }`
  (unit-tested in `cmd.rs:1168-1180`) using `$env:IR_URL`, or with `cmd /C` using `"%IR_URL%"` (watch for `cmd.exe`
  metacharacters such as `&`, `%`, `^`, `!`, `|` in values if delayed expansion or bare tokens are evaluated).
- **`os.getenv` on Windows:** `lookup_env_table()` in `cmd.rs:558-570` performs case-insensitive lookup against `mise_env` on Windows (`USERPROFILE`, `APPDATA`, `LOCALAPPDATA` all work regardless of casing).
- **`file.join_path(...)`:** Joins non-empty string arguments with `std::path::MAIN_SEPARATOR` (`/` on Unix, `\` on Windows; `file.rs:11-21`). Safe cross-platform, though it does not normalize mixed separators or duplicate trailing slashes.
- **`cmd.exec` stdin/env:** `cmd.exec` connects stdin to null unless `raw = true` (which matters if `install-release` ever prompts for `sudo` password or `(Y/n)` — always pass `-y`). `env` table entries override `mise_env` (which holds global `[tools]` on `PATH` and config `[env]`).

---

## 4. Existing Repository State and Bugs Found

Checked read-only across `src/mise-install-release/` and `home/.config/mise/conf.d/os-bootstrap/`:

- **`mise.fedora.toml`:** 8 `ir:` entries (`GitVoltApp/gitvolt`, `Heroic-Games-Launcher/HeroicGamesLauncher`, `Vysp3r/ProtonPlus`, `marktext/marktext`, `rustdesk/rustdesk`, `sourcegit-scm/sourcegit`, `stablyai/orca`, `viarotel-org/escrcpy`) — **all 8 are desktop OS packages** (`.rpm` / `.AppImage`).
- **`mise.debian.toml`:** 5 `ir:` entries (`Heroic-Games-Launcher/HeroicGamesLauncher`, `espanso/espanso?file=wayland`, `marktext/marktext`, `sourcegit-scm/sourcegit`, `stablyai/orca`) — **all 5 are desktop `.deb` packages**.
- **`mise.linux.toml`, `mise.arch.toml`, `mise.windows.toml`:** 0 `ir:` entries. `mise.windows.toml` uses `winget:` exclusively.
- **`mise.toml`:** Sets `windows_default_inline_shell_args = "powershell -NoProfile -Command"` — which does **not** affect Lua plugin `cmd.exec()`.

Bugs and mismatches in current `src/mise-install-release/`:

1. **`state_path()` mismatch (`lib/ir.lua:48-55`):** Checks `XDG_CONFIG_HOME` and falls back to `~/.config/install_release/state.json`. Upstream ignores `XDG_CONFIG_HOME` on Linux and uses `~/Library/.config/install_release/state.json` on macOS (`darwin`).
2. **macOS `--pkg` mismatch (`mise.plugin.toml:2`, `lib/ir.lua:89`):** Declares `os = ["linux", "macos"]`, yet hardcodes `--pkg`, which silently logs an error and returns `None` (exit `0`) on macOS.
3. **`read_state()` keying (`lib/ir.lua:74-84`):** Filters to `entry.install_method == "package"` and indexes solely by `normalize_url(entry.url)`. Breaks binary installs, `mise@<tool>` lookups (where `entry.url` is `https://github.com/...`), `hold_update` inspection, and dual installs differentiated by `--name`.
4. **`package_upgrade.lua:23`:** Hardcodes `--pkg "$IR_NAME"`, which is a no-op for binary entries (upstream `upgrade --pkg` skips non-packages).
5. **POSIX-only shell syntax (`lib/ir.lua:93-99`, `package_uninstall.lua:11`, `package_upgrade.lua:23`):** Uses `"$IR_URL"`, `"$IR_FILE"`, `"$IR_TAG"`, `"$IR_NAME"`, which break under `cmd /C` if Windows is ever enabled.
6. **`sudo` contract tension:** `mise` states package manager plugins "never use sudo and must not elevate themselves"
   (`docs/package-plugin-development.md:258`), while `install-release` internally runs `sudo` for `.deb`/`.rpm` installs
   and upgrades (not for binaries or AppImages). `cmd.exec` also detaches stdin unless `--raw` is set, so non-`NOPASSWD`
   sudo prompts fail unless credentials are cached.

---

## 5. Design Comparison for `src/mise-install-release/`

### Option A: Query-string options on `ir:` (Recommended)

Extend the existing `?file=` convention in `lib/ir.lua` to support `type`, `file`, `name`, `hold`, and `docker_opts` (URL-encoded via `%XX`):

```toml
# Package mode (if default is type=pkg — zero churn for existing 13 entries)
"ir:GitVoltApp/gitvolt" = "latest"
"ir:espanso/espanso?file=wayland" = "latest"

# Binary mode & advanced sources
"ir:denoland/deno?type=binary" = "latest"
"ir:mise@terraform?type=binary" = "latest"
"ir:docker@alpine?type=binary&name=alpine&docker_opts=-v%20%2Fdata%3A%2Fdata" = "latest"
"ir:gitlab@gitlab.example.com/group/sub/tool?type=binary&name=mytool" = "latest"
"ir:forgejo@git.example.com/owner/tool?type=binary" = "latest"
"ir:rustdesk/rustdesk?type=pkg&file=x86_64.rpm&hold=true" = "latest"
```

#### Sub-decision: Default `type=pkg` vs `type=binary`

| Aspect                                                   | Default `type=pkg`                                                  | Default `type=binary`                                                     |
| -------------------------------------------------------- | ------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| Churn in existing `mise.{fedora,debian}.toml`            | Zero (all 13 entries remain unchanged)                              | Must edit all 13 entries to append `?type=pkg`                            |
| Matches `metadata.lua` description                       | Yes (`"Manage OS packages (deb/rpm/AppImage)"`)                     | Requires updating description                                             |
| Matches upstream `ir get` default                        | No (upstream defaults to binary with pkg fallback)                  | Yes                                                                       |
| Behavior on macOS (where `--pkg` fails)                  | Confusing unless macOS requires `?type=binary` or errors explicitly | Works out of the box for CLI binaries                                     |
| Risk of accidentally installing tarball vs `.rpm`/`.deb` | Low on Linux (always passes `--pkg`)                                | Medium on Linux desktop apps that ship both CLI/tarball and `.rpm`/`.deb` |

**Recommendation:** Keep **`type=pkg` as the default** on `ir` for now (zero churn across all 13 existing Linux desktop
entries and matches `metadata.lua`), **reject `type=pkg` explicitly with `error()` on macOS
(`RUNTIME.osType == "darwin"`)**, and accept `?type=binary` everywhere `install-release` runs. If you later adopt `ir`
primarily for CLI binaries across Linux and macOS, switch default to `type=binary` in a single breaking bump (or
reconsider Option B).

#### Pros and cons of Option A

- **Pros:** Single `[bootstrap.plugins]` entry; extends the `?file=` syntax already in `mise.debian.toml`; keeps every option visible inline at the package declaration; works with `mise bootstrap packages status/apply/upgrade/prune`; no extra config file to sync or locate; naturally supports `gitlab@`, `forgejo@`, `mise@`, and `docker@` after the `ir:` prefix.
- **Cons:** Percent-encoding makes `docker_opts` with spaces/slashes verbose (e.g., `-v%20...`); long keys hurt readability if many options are combined; `mise bootstrap packages use` may interact awkwardly with `?` or `@` characters; `pre_release` cannot be implemented per-package because upstream has no CLI flag for it.

### Option B: Two plugin prefixes (`ir` and `ir-pkg`)

- **Important catch from `jdx/mise` source:** `docs/package-plugin-development.md:39` notes that `PLUGIN.name` does **not** have to match the key in `[bootstrap.plugins]`, and `src/system/package_plugin.rs:157-160` passes only `dir_name` (the directory basename on disk) to `VfoxPlugin::new`, leaving `metadata.lua`'s `PLUGIN.name` unchanged.
- Therefore, **a single plugin checking `PLUGIN.name` cannot distinguish `ir` from `ir-pkg`.** It would either require:
  1. Two separate plugin directories/manifests in `[bootstrap.plugins]` (e.g., `//src/mise-install-release-bin` and `//src/mise-install-release-pkg`), or
  2. Reading the basename of `RUNTIME.pluginDirPath` (fragile if linked under a different folder name or if `mise` normalizes `foo_bar` -> `foo-bar`).
- **Pros:** Cleanest keys for the common binary vs package split (`"ir:denoland/deno"` vs `"ir-pkg:GitVoltApp/gitvolt"`).
- **Cons:** Still needs query parameters (or a sidecar) for `file`, `name`, `hold`, and `docker_opts`; duplicates `[bootstrap.plugins]` declarations and checkout management; breaks on naive `PLUGIN.name` inspection.

### Option C: External sidecar manifest (TOML/JSON)

Store options in e.g. `~/.config/mise/ir-packages.toml` (path optionally overridden via `[env]`) while keeping `[bootstrap.packages]` keys bare (`"ir:espanso/espanso" = "latest"`).

- **Pros:** Cleanest `[bootstrap.packages]` keys; no percent-encoding for `docker_opts` or `--file`; easy to hold structured fields.
- **Cons:** Splits desired state across two files (drift risk when removing/renaming entries); dual installs of the same
  repo with different `--name` or `install_method` still need distinct keys in `[bootstrap.packages]` anyway; `mise`
  does not expose a native Lua TOML parser (only `json` is built in, so JSON would be required or a CLI call); harder to
  share/compose across `mise.{fedora,debian}.toml` overrides because a single sidecar file doesn't participate in
  `mise`'s config merging.

### Comparison matrix

| Criterion                                      | Option A (query string) | Option B (`ir` + `ir-pkg`)       | Option C (sidecar JSON/TOML) |
| ---------------------------------------------- | ----------------------- | -------------------------------- | ---------------------------- |
| Single `[bootstrap.plugins]` entry             | Yes                     | No (needs 2 dirs/manifests)      | Yes                          |
| Supports `file`, `name`, `hold`, `docker_opts` | Yes (inline)            | Still needs query string/sidecar | Yes (structured)             |
| Dual installs of same repo (`--name`)          | Yes (distinct keys)     | Only if binary vs pkg            | Awkward (key collision)      |
| Composes across `mise.<os>.toml`               | Yes (native mise merge) | Yes                              | No (manual merge)            |
| Readability for `docker_opts`                  | Low (percent-encoded)   | Low (still needs encoding)       | High                         |
| Config drift risk                              | None                    | Low                              | Medium-High                  |
| Built-in Lua parser support                    | Yes (pure Lua pattern)  | Yes                              | JSON only (no TOML)          |

---

## 6. Cross-Cutting Implementation Details (for follow-up)

These notes capture exact details needed if implementing Option A in `src/mise-install-release/`:

1. **`mise.plugin.toml` OS list:** Keep `os = ["linux", "macos"]` (do **not** add `"windows"` — upstream crashes with `exit(1)` on Windows). On macOS (`RUNTIME.osType == "darwin"`), fail loudly in `PackageInstall`/`PackageUpgrade` (or `PackageInstalled`) if `spec.type == "pkg"`.
2. **`state_path()` fix:** Check `RUNTIME.osType`:
   - `"darwin"` -> `file.join_path(home, "Library", ".config", "install_release", "state.json")`
   - `"linux"` -> `file.join_path(home, ".config", "install_release", "state.json")` (drop `XDG_CONFIG_HOME` override to match upstream `InstallRelease/config.py:13-24`)
   - `"windows"` -> raise explicit error (unsupported by upstream `install-release`).
3. **State lookup matching:** Parse every `state.json` key via `rpartition("#")` (Lua `key:match("^(.*)#([^#]+)$")`) instead of indexing solely by `entry.url`:
   - For Git (`https://...`, `gitlab@...`, `forgejo@...`): match `(normalize_url(key_url), optional key_name)` and filter by `entry.install_method == spec.install_method` when `spec.name` is unset; if `spec.name` is set, match `key_name == spec.name:lower()`.
   - For `mise@<tool>[:<tag>]`: match `key_url == "mise:" .. tool` (not `entry.url`, which is `https://github.com/...`).
   - For `docker@<image>[:<tag>]`: normalize missing `/` to `library/<image>` when matching `key_url == "docker:" .. image`.
   - Also validate `spec.type`: `"pkg"` -> `install_method = "package"`, `"binary"` -> `install_method = "binary"`.
   - Note: `mise@` and `docker@` accept inline `:tag` in upstream `get`, which conflicts conceptually with `[bootstrap.packages]` version pins (`"ir:docker@alpine" = "3.20"`). Reject inline `:tag` when `pkg.version` is also set (or document version pins as the single place for versions).
4. **`hold` reconciliation:**
   - Upstream `get --tag <v>` auto-sets `hold_update = true`, and `docker@` auto-sets `hold_update = (tag != "latest")`.
   - In `PackageInstall` / `PackageUpgrade`, after installing: if `spec.hold == true`, run `install-release hold "$IR_NAME"`; if `spec.hold == false` (explicitly requested unhold, or `pkg.version == nil` on a non-held tool), run `install-release hold --unset "$IR_NAME"`.
   - In `PackageUpgrade`, check `installed.hold_update`: if `spec.hold == true` or (`installed.hold_update == true` and `spec.hold == nil`), skip upgrading (matching `ir upgrade`'s behavior); otherwise pass `install-release upgrade -y --pkg "$IR_NAME"` for `package` or `install-release upgrade -y "$IR_NAME"` for `binary`.
   - Caution: if `spec.file` was set on a package, `upgrade` relies on upstream `custom_release_words` and `assets[0].name` (see upstream issue #345 / PR #342 for variant-asset regression risk).
5. **`docker_opts`:**
   - Only forward `--docker-opts "$IR_DOCKER_OPTS"` when `spec.url` starts with `docker@` (passing `""` clears cached options). Keep `docker_opts` out of non-Docker calls to avoid warnings.
6. **`pre_release`:**
   - Upstream has **no** per-package `--pre-release` flag — only global `config.json` `pre_release` (`ir config --pre-release`). Do **not** expose a misleading `?pre_release=true` query key unless upstream adds a CLI flag or the plugin mutates global `config.json` (avoid mutating global config as a side effect).
7. **Command execution (`cmd.exec`):**
   - On Linux/macOS (`sh -c`), keep passing dynamic values via `env = { ... }` and referencing `"$IR_VAR"` (do not interpolate untrusted strings).
   - If Windows support is ever added upstream in the future, branch on `RUNTIME.osType == "windows"` and pass `shell = { "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command" }` with `$env:IR_VAR` (or `cmd /C` with carefully escaped `%IR_VAR%`), and resolve `state.json` using whatever path upstream adopts (`USERPROFILE`/`APPDATA`/`LOCALAPPDATA`).
8. **`sudo` caveat:**
   - `install-release` calls `sudo` internally for `.deb`/`.rpm` installs and upgrades, while `mise` docs forbid `sudo` in package plugins and detach stdin unless `--raw` is set. Document that users need cached or `NOPASSWD` sudo for `.deb`/`.rpm` packages (AppImages and binaries do not need `sudo`).

---

## 7. Gaps & Uncertainties

- **Exact `split_once(':')` call site in `jdx/mise`:** The JSON schema regex in `crates/mise-config/src/bootstrap.rs:60`
  (`^([A-Za-z0-9_-]+:.+|[^:\s]+)$`) confirms arbitrary characters are allowed after the first `:` in
  `[bootstrap.packages]` keys, and `src/system/package_plugin.rs` passes `pkg.name` through untouched. However, the exact
  Rust line splitting `"manager:package"` on the first `:` (and any runtime validation in `mise bootstrap packages use`)
  was not located during this pass; test `mise bootstrap packages status` and `use` against keys containing `?`, `=`,
  `&`, `@`, `:`, `/`, `%` before shipping.
- **Redirected GitHub repo URLs (`sourcegit-scm` -> `sourcegit-org`):** In `GitHubInfo.__init__` (`github.py:29`), `self.repo_url` stores the requested URL string (not the redirected HTML URL), so `state.json` should keep `sourcegit-scm/sourcegit`. This was not verified against a live `install-release` run.
- **Upstream `PR #342` status:** Open PR #342 in `Rishang/install-release` addresses issue #345 (wrong variant asset selected on upgrade, e.g. `-sciter.deb`). Its diff was not reviewed; behavior described here reflects `main` at `48a4a284`.
- **`mise` `main` vs `v2026.12.16` delta:** `crates/vfox/src/vfox.rs` and `cmd.rs` shell behavior were checked on both `v2026.12.16` and `main` (`d18e6bf4`) and match. `PackageTomlConfig`, `BootstrapTomlConfig`, and `package_plugin.rs` were read on `main` (`d18e6bf4`); minor schema additions since `v2026.12.16` may exist (e.g., `mise`'s open `chore: release 2026.12.19` PR #17549).
- **Local `install-release` binary not executed:** The sandbox environment did not mount `/home/mr-fw16/.local/share/mise/installs/github-rishang-install-release/latest`, so CLI behavior was verified against `Rishang/install-release` `HEAD` source (`48a4a284`) and its `pytest` suite (`test/test_upgrade.py`), not against the locally installed binary (whose version could differ from `0.9.4`).
- **Windows `install-release` behavior on WSL:** WSL runs Linux (`platform.system().lower() == "linux"`), so it takes the Linux code path; Windows-interop edge cases (such as `libmagic` or `.deb`/`.rpm` vs AppImage on headless WSL without `XDG_SESSION_DESKTOP`) were not tested.
- **Real `config.json` not inspected:** Per instructions, `/home/mr-fw16/.config/install_release/config.json` was not read.

---

## 8. Sources

### Local repository files read (read-only)

- `src/mise-install-release/metadata.lua`
- `src/mise-install-release/mise.plugin.toml`
- `src/mise-install-release/lib/ir.lua`
- `src/mise-install-release/hooks/package_installed.lua`
- `src/mise-install-release/hooks/package_install.lua`
- `src/mise-install-release/hooks/package_uninstall.lua`
- `src/mise-install-release/hooks/package_upgrade.lua`
- `home/.config/mise/conf.d/os-bootstrap/mise.{toml,linux.toml,fedora.toml,debian.toml,arch.toml,kde.toml,windows.toml}`
- `home/.config/mise/config.toml`
- `.agents/research/2026-12-26-declarative-appimage-github-distro-packages.md`
- Local CLI: `mise --version` (`2026.12.16 linux-x64`), `mise bootstrap packages --help`, `mise bootstrap plugins --help`

### Primary external sources

- **`Rishang/install-release`** (`48a4a28444dc08626110f3bc007c9da5585ad3db`, v0.9.4, 2026-12-11):
  - `InstallRelease/cli.py`, `InstallRelease/cli_interact.py`, `InstallRelease/config.py`, `InstallRelease/state.py`, `InstallRelease/schemas.py`, `InstallRelease/utils.py`
  - `InstallRelease/helper/install.py`, `InstallRelease/helper/release_scorer.py`, `InstallRelease/helper/state.py`
  - `InstallRelease/pkgs/{base.py,main.py,deb.py,rpm.py,app_images.py}`
  - `InstallRelease/providers/base.py`
  - `InstallRelease/providers/git/{base.py,github.py,gitlab.py,forgejo.py,main.py,schemas.py}`
  - `InstallRelease/providers/mise/{config.py,main.py,registry.py}`
  - `InstallRelease/providers/docker/{config.py,main.py,schemas.py}`
  - `.github/workflows/build-binary.yml`, `pyproject.toml`, `README.md`, `test/test_upgrade.py`
  - Issues/PRs: <https://github.com/Rishang/install-release/issues/345> (open), PR #342 (open), PR #343, PR #339, PR #337, PR #321, PR #317, PR #314, PR #311, PR #304
- **`jdx/mise`** (`main` at `d18e6bf4d7b8b6caff9d51424952cad351d2dc73`, 2026-12-26; plus tag `v2026.12.16` for `crates/vfox`):
  - `crates/mise-config/src/packages.rs`
  - `crates/mise-config/src/bootstrap.rs`
  - `crates/mise-system/src/package_config.rs`
  - `crates/mise-system-packages/src/options.rs`
  - `src/system/package_plugin.rs`
  - `crates/vfox/src/{config.rs,plugin.rs,runtime.rs,vfox.rs}`
  - `crates/vfox/src/lua_mod/{cmd.rs,file.rs}`
  - `schema/mise.plugin.json`
  - `docs/bootstrap/packages/{index.md,plugins.md}`
  - `docs/package-plugin-development.md`, `docs/plugin-lua-modules.md`
  - Issues/PRs: PR #16791 (brew formula build options), PR #17410 (versioned bootstrap plugins), PR #17433 (hook env), PR #17564 (`ctx.update` on upgrade)

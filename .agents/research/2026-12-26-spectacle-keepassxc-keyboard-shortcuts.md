# Preserving Spectacle and KeePassXC keyboard shortcuts reproducibly in dotfiles

**Date:** 2026-12-26
**Question:** How to preserve and reproducibly apply Spectacle (KDE Plasma 6 on Arch/Debian/Ubuntu/Fedora) and KeePassXC (cross-platform Linux + Windows) keyboard shortcuts declaratively or via CLI in this repo's `mise dotfiles` + `mise bootstrap` setup — beyond already-exported shortcut files (such as `.kksrc`)?

## Summary

**Neither app has a good "drop in the exported shortcut file and forget it" CLI workflow.** Both require targeted key-level writes instead of whole-file replacement or comment-delimited `mise` `block` edits, because both KDE `KConfig` and Qt `QSettings::IniFormat` rewrite their config files and strip comments.

| App                             | Best unattended bootstrap method                                                                                                                   | Best live-session method                                                                                                                           | Why not `.kksrc` / full file / `mise` `block`                                                                                                                                                                                     |
| ------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Spectacle** (KDE Plasma 6)    | `kwriteconfig6` targeting `[services][org.kde.spectacle.desktop]` in `~/.config/kglobalshortcutsrc` (runs before session or requires logout/login) | D-Bus `org.kde.KGlobalAccel.setShortcutKeys` via `gdbus` or `busctl` (immediate, zero race with `kglobalacceld`)                                   | `.kksrc` has **no CLI or D-Bus importer**; `kglobalshortcutsrc` is constantly rewritten and mixes machine/app state; `KConfig` strips `mise` `block` comments; `/etc/xdg/kglobalshortcutsrc` cascading is broken (KDE Bug 456958) |
| **KeePassXC** (Linux + Windows) | `mise` `[dotfiles]` `merge = true` (auto-inferred `ini` format) on `keepassxc.ini` while KeePassXC is closed                                       | Same `mise` `merge` before launch; **Wayland caveat:** portal-bound global shortcut must also be re-registered/managed via the desktop environment | No native shortcut export/import, no `--auto-type` CLI flag, no `autoType` D-Bus method; `QSettings::IniFormat` strips `mise` `block` comments on save and rewrites the whole file                                                |

**Key findings for this repo:**

1. `home/.config/mise/conf.d/os-bootstrap/mise.kde.toml` already uses the right mechanism (`kwriteconfig6` with `--group services --group org.kde.spectacle.desktop` and a literal tab via `printf`), **not** a broken guess — but it has four subtle caveats worth checking:
   possible value-format mismatch vs 3-field `active,default,friendlyName`, no live reload / race against a running Plasma 6 session, Plasma 5 group-name mismatch in the `kwriteconfig5` fallback, and a duplicate `mise` `block` edit on `~/.config/systemsettingsrc` whose markers `KConfig` will strip.
2. `home/.config/spectaclerc.tera` should stay shortcut-free; Spectacle global shortcuts live in `kglobalshortcutsrc`, not `spectaclerc`.
3. **KeePassXC 2.8.0** (released **2026-10-21**, Qt 6) changed the landscape significantly: it added **native Wayland Auto-Type** via XDG Desktop Portals (`GlobalShortcuts` + `RemoteDesktop`) and **customizable in-app shortcuts** stored under `[Shortcuts]` in `keepassxc.ini`,
   while keeping `GlobalAutoTypeKey` / `GlobalAutoTypeModifiers` as raw integers under `[General]`. Ephemeral state (`LastDatabases`, `LastOpenedDatabases`, `MainWindowGeometry`) is split into `keepassxc_local.ini`.
4. There is a real **KDE Plasma Wayland bug** affecting KeePassXC 2.8.0 Global Auto-Type persistence after restart ([keepassxc#13578](https://github.com/keepassxreboot/keepassxc/issues/13578)).

---

## 1. Spectacle (KDE Plasma 6)

### Where Spectacle shortcuts actually live

- **Global shortcuts:** `~/.config/kglobalshortcutsrc`, under the nested group **`[services][org.kde.spectacle.desktop]`** in Plasma 6.
  - `KServiceActionComponent` in [`plasma/kglobalacceld`](https://invent.kde.org/plasma/kglobalacceld/-/blob/master/src/kserviceactioncomponent.cpp) backs desktop-file-defined global shortcuts (reading default keys and friendly names from the `.desktop` entry).
  - Spectacle's action IDs in [`src/ShortcutActions.cpp`](https://invent.kde.org/plasma/spectacle/-/blob/master/src/ShortcutActions.cpp) match the jumplist actions in [`desktop/org.kde.spectacle.desktop.cmake`](https://invent.kde.org/plasma/spectacle/-/blob/master/desktop/org.kde.spectacle.desktop.cmake):
    - `_launch` — Launch Spectacle
    - `FullScreenScreenShot` — Capture Entire Desktop
    - `CurrentMonitorScreenShot` — Capture Current Monitor
    - `ActiveWindowScreenShot` — Capture Active Window
    - `RectangularRegionScreenShot` — Capture Rectangular Region (default `X-KDE-Shortcuts=Meta+Shift+Print`)
    - `WindowUnderCursorScreenShot` — Capture Window Under Cursor
    - `OpenWithoutScreenshot` — Open Without Taking Screenshot
    - `RecordScreen` — Record Screen
    - `RecordWindow` — Record Window
    - `RecordRegion` — Record Region
- **`~/.config/spectaclerc`:** Stores capture/annotation/save/GUI preferences (as in this repo's `home/.config/spectaclerc.tera`), **not** global shortcuts.
- **`spectacleui.rc` / `kxmlgui`:** Modern Plasma 6 Spectacle uses Qt Quick/QML (`CaptureOverlay.qml`) and `ShortcutActions` wrapping a `KActionCollection` in C++, rather than a legacy `KXmlGuiWindow` + `spectacleui.rc` layout.

### Format of `kglobalshortcutsrc` entries

KDE serializes key sequences using `QKeySequence::PortableText` (locale-independent strings such as `Meta+Shift+Print`). Two delimiters appear in `kglobalshortcutsrc`:

- **Comma (`,`)** separates the three fields of standard component entries: `ActiveShortcut,DefaultShortcut,FriendlyName` (with `none` representing an unassigned shortcut).
- **Tab (`\t`, literal byte `0x09`)** separates **multiple bindings** within a single shortcut slot (for example `Meta+Shift+Print\tMeta+Shift+S`). A frequent scripting bug is writing the two-character escape sequence `\t` instead of a literal tab byte, which breaks parsing.

**Important Plasma 6 nuance for `[services][...]` entries:**
Because `KServiceActionComponent` reads default shortcuts and human-readable labels from the `.desktop` file (`X-KDE-Shortcuts`, `Name`), Plasma 6 `[services][org.kde.spectacle.desktop]` entries can omit the `,default,friendlyName` tail and hold only active keys (or `active\tsecondary`).
However, KDE bug threads and user configs also show the 3-field `active,default,friendlyName` form on migrated or manually edited files. Verify the exact format your installed Plasma 6 build writes on a live host (see [Gaps and Uncertainties](#gaps-and-uncertainties)).

**Plasma 5 vs Plasma 6 group path:**
Plasma 6 nests `.desktop` service shortcuts under `[services][org.kde.spectacle.desktop]`; Plasma 5 placed them directly under `[org.kde.spectacle.desktop]`.

### Comparison of Spectacle preservation / apply methods

| Method                                                                                          | Declarative / Reproducible          | Live reload in Plasma 6 Wayland         | Headless / Bootstrap safe                                   | Tradeoffs                                                                                                                                                                                                                                                                                                                                                                                                      |
| ----------------------------------------------------------------------------------------------- | ----------------------------------- | --------------------------------------- | ----------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **a. Exported `.kksrc` file**                                                                   | Partial (good snapshot)             | GUI only (System Settings)              | **No**                                                      | `plasma-desktop`'s [`kcms/keys`](https://invent.kde.org/plasma/plasma-desktop/-/tree/master/kcms/keys) has **no CLI flag or D-Bus method** to import `.kksrc`. Unusable for unattended `mise bootstrap`.                                                                                                                                                                                                       |
| **b. `kwriteconfig6`**                                                                          | **High** (per-key idempotent)       | **No** (needs logout/login or D-Bus)    | **Yes**                                                     | Cleanly writes nested `--group services --group org.kde.spectacle.desktop` entries and preserves literal tabs from `printf`. **Risk:** if executed inside an active Plasma 6 Wayland session, `kglobalacceld` (which batches writes via `writeoutTimer`) can overwrite the file from memory.                                                                                                                   |
| **c. `mise` `[dotfiles]` `block` on `kglobalshortcutsrc`**                                      | Broken                              | No                                      | Broken                                                      | `mise` wraps blocks in `# >>> mise:<id> >>>` markers (for extensionless files; `;` for `.ini`). **KConfig discards comments on rewrite**, so markers disappear the first time Plasma saves the file.                                                                                                                                                                                                           |
| **c'. `mise` `[dotfiles]` `merge = true, format = "ini"` on `kglobalshortcutsrc`**              | Low–Medium (unverified for KConfig) | No                                      | Risky                                                       | `mise_util::ini_merge` is a flat, `configparser`-style line-by-line editor (no section nesting, `#`/`;` comments only, case-sensitive). Even if `[services][org.kde.spectacle.desktop]` matches as a literal header, `ini_merge` does not understand KConfig escaping/defaults, cannot detect key collisions, and still races with `kglobalacceld`.                                                            |
| **c''. Full-file symlink/template of `kglobalshortcutsrc`**                                     | Brittle                             | No                                      | Bad                                                         | `kglobalshortcutsrc` contains unrelated app shortcuts, custom entries, and activity/session state; `kglobalacceld` rewrites it constantly (breaking symlinks or causing constant drift).                                                                                                                                                                                                                       |
| **d. `/etc/xdg/kglobalshortcutsrc` or `~/.config/kdedefaults/kglobalshortcutsrc`**              | Broken                              | No                                      | **No**                                                      | **KDE Bug 456958** ([bugs.kde.org/456958](https://bugs.kde.org/show_bug.cgi?id=456958)): `kglobalaccel` bypasses standard `$XDG_CONFIG_DIRS` cascading (`KConfig::SimpleConfig` / programmatic registration) and eagerly populates `~/.config/kglobalshortcutsrc` with built-in defaults. System-level defaults do not reliably propagate.                                                                     |
| **e. D-Bus `org.kde.KGlobalAccel.setShortcutKeys`**                                             | **High** (when wrapped in a script) | **Yes** (immediate + persisted)         | **No** (needs active Plasma session + registered component) | Uses `gdbus` or `busctl` (not `qdbus`/`qdbus6`, which cannot marshal `a(ai)`). Takes numeric Qt keycodes (`Qt::Key \| Qt::KeyboardModifier`). Best when run inside a live Plasma session because `kglobalacceld` updates memory and disk atomically.                                                                                                                                                           |
| **f. Custom `~/.local/share/applications/*.desktop` with `X-KDE-Shortcuts=` + `spectacle` CLI** | High (plain dotfile)                | Needs `kbuildsycoca6` / session refresh | Yes                                                         | Spectacle exposes `-b/--background`, `-r/--region`, `-c/--copy-image` ([`src/CommandLineOptions.cpp`](https://invent.kde.org/plasma/spectacle/-/blob/master/src/CommandLineOptions.cpp)). Good for _extra_ custom commands, **bad** for overriding built-in Spectacle actions because the original action stays registered and can collide on the same key (see `plasma-manager` #136 for `Print` collisions). |

#### Plasma 6 Wayland reload detail

Unlike Plasma 5 (where restarting the standalone `kglobalaccel5` daemon was standard), in Plasma 6 `kglobalacceld` is tightly integrated with `kwin_wayland`, and `plasma-kglobalaccel.service` behaves differently (it is not a reliably restartable standalone Wayland shortcut reloader).
Calling `qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure` reloads KWin rules/effects, **not** arbitrary `kglobalshortcutsrc` edits. For file-based edits via `kwriteconfig6`, either apply **before** logging into Plasma or log out and back in; for immediate live changes, use D-Bus `setShortcutKeys`:

```bash
# Example shape (substitute Qt keycodes for the target shortcut):
gdbus call --session \
  --dest org.kde.kglobalaccel \
  --object-path /kglobalaccel \
  --method org.kde.KGlobalAccel.setShortcutKeys \
  "['org.kde.spectacle.desktop', 'RectangularRegionScreenShot', 'Spectacle', 'Capture Rectangular Region']" \
  "[([$KEYCODE_1, 0, 0, 0],), ([$KEYCODE_2, 0, 0, 0],)]"
```

### Audit of this repo's existing KDE files

In [`home/.config/mise/conf.d/os-bootstrap/mise.kde.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.kde.toml):

```toml
"$kde_write" --file "$HOME/.config/kglobalshortcutsrc" --group services --group org.kde.spectacle.desktop --key RectangularRegionScreenShot "$(printf 'Meta+Shift+Print\tMeta+Shift+S')"
```

- **What is already right:** Using `kwriteconfig6`, nesting `--group services --group org.kde.spectacle.desktop`, and emitting a literal tab byte with `printf` rather than `\\t`. Also keeping [`home/.config/spectaclerc.tera`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/spectaclerc.tera) focused on Spectacle app settings without shortcuts.
- **Caveat 1 — `kwriteconfig5` fallback group:** If `kwriteconfig5` ever runs on Plasma 5, Plasma 5 expects `--group org.kde.spectacle.desktop` without `--group services`.
- **Caveat 2 — No session awareness / reload:** If `mise bootstrap` runs inside an active Plasma 6 Wayland session, `kwriteconfig6` writes to disk without notifying `kglobalacceld` (so changes will not apply until re-login, and `kglobalacceld`'s in-memory state may overwrite the file).
- **Caveat 3 — Value format sanity check:** Confirm on a live Plasma 6 machine that `RectangularRegionScreenShot` written as `Meta+Shift+Print\tMeta+Shift+S` (without `,Meta+Shift+Print,Capture Rectangular Region`) is read cleanly and preserved verbatim by System Settings → Shortcuts and `kglobalacceld` across a logout/login cycle.
- **Caveat 4 — Duplicate `systemsettingsrc` + `mise` `block`:** `mise.kde.toml` currently writes `HighlightNonDefaultSettings=true` to `~/.config/systemsettingsrc` via **both** `kwriteconfig6` and a `mise` `block` entry. Because `KConfig` strips `#` comments on rewrite, the `mise` `block` markers are fragile and redundant alongside `kwriteconfig6`.
- **Caveat 5 — Key collisions:** If another action already claims one of the keys you bind, `kglobalacceld` can reject or blank the binding (a well-known edge case documented in `plasma-manager` issue #136 for `Print`).

---

## 2. KeePassXC (Linux + Windows)

### Exact config file paths

Per [`src/core/Config.cpp`](https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/Config.cpp) and the official KeePassXC docs, KeePassXC splits settings into **two** INI files:

| File                                | Purpose                                                                                                      | Linux native (Arch / Debian / Ubuntu / Fedora)                                                  | Linux Flatpak                                                       | Windows                                                                                 | Override                                      |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------- | ------------------------------------------------------------------- | --------------------------------------------------------------------------------------- | --------------------------------------------- |
| **`keepassxc.ini`** (`Roaming`)     | Shareable preferences, shortcuts, Global Auto-Type shortcut                                                  | `${XDG_CONFIG_HOME:-~/.config}/keepassxc/keepassxc.ini`                                         | `~/.var/app/org.keepassxc.KeePassXC/config/keepassxc/keepassxc.ini` | `%APPDATA%\KeePassXC\keepassxc.ini` (`QStandardPaths::AppDataLocation`)*                | `--config <path>` or `KPXC_CONFIG`            |
| **`keepassxc_local.ini`** (`Local`) | Ephemeral/machine state (`LastDatabases`, `LastOpenedDatabases`, `LastActiveDatabase`, `MainWindowGeometry`) | `${XDG_STATE_HOME}/keepassxc/keepassxc_local.ini` (historically `${XDG_CACHE_HOME}/keepassxc/`) | Under `~/.var/app/org.keepassxc.KeePassXC/` state/cache dirs        | `%LOCALAPPDATA%\KeePassXC\keepassxc_local.ini` (`QStandardPaths::AppLocalDataLocation`) | `--localconfig <path>` or `KPXC_CONFIG_LOCAL` |

- **Portable mode:** When `isPortable()` is true, both files live alongside the executable (in its local config directory).
- \* **Doc discrepancy noted:** One search snippet from `keepassxc.org/docs` cited `%LocalAppData%\KeePassXC\keepassxc.ini` on Windows, whereas `src/core/Config.cpp` maps roaming `keepassxc.ini` to `QStandardPaths::AppDataLocation` (`%APPDATA%\KeePassXC`) and `keepassxc_local.ini` to `QStandardPaths::AppLocalDataLocation` (`%LOCALAPPDATA%\KeePassXC`).
  Confirm `%APPDATA%` vs `%LOCALAPPDATA%` on your actual Windows install before wiring `[dotfiles]`!

**Distro versions in this repo:**

- Arch (`pacman:keepassxc`), Fedora (`dnf:keepassxc`), Windows (`winget:KeePassXCTeam.KeePassXC`), and Ubuntu with `ppa:phoerious/keepassxc` (already configured in `mise.debian.toml`) ship **KeePassXC 2.8.0+**.
- Plain Debian stable repositories may still ship **2.7.x** unless installed from Flatpak/Snap/backports.

### Where KeePassXC stores keyboard shortcuts

Confirmed in [`src/core/Config.cpp`](https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/Config.cpp):

1. **Global Auto-Type shortcut** (`[General]` section, `Roaming` scope — **not** under `[AutoType]` or `[Shortcuts]`):

   ```ini
   [General]
   GlobalAutoTypeKey=86
   GlobalAutoTypeModifiers=134217728
   ```

   - `GlobalAutoTypeKey` (default `0`): integer **Qt key code** (e.g. `Qt::Key_V` / `86`, `Qt::Key_C` / `67`).
   - `GlobalAutoTypeModifiers` (default `0`): integer **Qt modifier bitmask** (`Qt::KeyboardModifiers`; e.g. `134217728` = `0x08000000` = `Qt::AltModifier`, verified in Qt docs — capture exact values from your GUI-configured `keepassxc.ini` rather than computing by hand).
   - Related key: `GlobalAutoTypeRetypeTime`.

2. **Customizable in-app keyboard shortcuts** (`[Shortcuts]` section):
   - KeePassXC 2.8.0 reads and writes custom UI action shortcuts via `Config::getShortcuts()` and `Config::setShortcuts()` under the `[Shortcuts]` group:
     - `m_settings->beginGroup("Shortcuts")`
     - Key = UI action name (`QAction` identifier); value = shortcut string.
     - Note: `Config::setShortcuts()` calls `m_settings->remove("")` before writing, so KeePassXC rewrites the entire `[Shortcuts]` group on save.
   - Built-in defaults are documented in [`docs/topics/KeyboardShortcuts.adoc`](https://github.com/keepassxreboot/keepassxc/blob/develop/docs/topics/KeyboardShortcuts.adoc) and viewable in-app with `Ctrl+/` (`Cmd+/` on macOS).

### Export/import, CLI flags, and D-Bus reality check

- **No native shortcut export/import:** KeePassXC has no shortcut export button or `.kksrc`-equivalent file.
- **No `--auto-type` CLI flag:** `keepassxc --help` exposes `--config`, `--localconfig`, `--lock`, `--keyfile`, `--pw-stdin`, `--minimized`, `--allow-screencapture`, `--debug-info`, `-h/--help`, `--help-all`, `-v/--version`. The separate `keepassxc-cli` utility operates directly on `.kdbx` files and does not drive the unlocked GUI instance.
- **No `autoType` D-Bus method:** [`org.keepassxc.KeePassXC.MainWindow.xml`](https://github.com/keepassxreboot/keepassxc/blob/develop/src/gui/org.keepassxc.KeePassXC.MainWindow.xml) exposes window/database lifecycle methods such as `openDatabase`, `lockAllDatabases`, `closeAllDatabases`, `isHardwareKeySupported`, `refreshHardwareKeys`, and `exit` — **not** global Auto-Type.
  - Consequence: a KDE custom global shortcut **can** trigger `lockAllDatabases` via D-Bus (or `keepassxc --lock`), **cannot** trigger KeePassXC's GUI Global Auto-Type via CLI or D-Bus.

### Critical Linux / Wayland details (KeePassXC 2.8.0)

KeePassXC **2.8.0** (released **October 21, 2026**, Qt 6) added **native Wayland Auto-Type** using two XDG Desktop Portals (on KDE Plasma 6, provided by `xdg-desktop-portal-kde`):

1. **`org.freedesktop.portal.GlobalShortcuts`** — registers the global hotkey with the compositor.
2. **`org.freedesktop.portal.RemoteDesktop`** — securely injects keystrokes into the active window.

**Important caveats on KDE Plasma 6 Wayland:**

- **Dual shortcut state:** When using the `GlobalShortcuts` portal, KDE stores the compositor-side binding in `kglobalshortcutsrc` / `kglobalaccel` _separately_ from `GlobalAutoTypeKey`/`GlobalAutoTypeModifiers` in `keepassxc.ini`. Merging `keepassxc.ini` alone does not guarantee the Plasma portal shortcut stays bound or matches.
- **No active window title matching on Wayland:** Unlike X11, KeePassXC does not track the focused window title on Wayland (if focus changes mid-sequence, typing continues into the newly focused window).
- **IME interference:** Input method frameworks (`fcitx5`, `ibus`) can drop modifiers or corrupt characters with simulated Wayland key events.
- **Active KDE restart bug:** [keepassxreboot/keepassxc#13578](https://github.com/keepassxreboot/keepassxc/issues/13578) (_"Plasma Wayland Auto-Type keyboard shortcut not working after KeePassXC restart"_) — quitting KeePassXC completely and restarting breaks the global Auto-Type shortcut even though the shortcut remains visible in Plasma System Settings.
  Workaround reported in the issue: delete the lingering KeePassXC entry in System Settings → Shortcuts and restart KeePassXC.
- **Session-logout bug:** [keepassxreboot/keepassxc#14025](https://github.com/keepassxreboot/keepassxc/issues/14025) — quitting during session logout can re-activate `xdg-desktop-portal` (seen as a 90 s shutdown delay on GNOME/Wayland).
- **Pre-2.8.0 fallback (e.g. older Debian stable):** Native Wayland Auto-Type is unavailable; options are upgrading via PPA/Flatpak/Snap, using the `keepassxc-browser` extension, or launching under XWayland (`QT_QPA_PLATFORM=xcb keepassxc`).

### Comparison of KeePassXC preservation / apply methods

| Method                                                     | Cross-platform (Linux + Windows)                   | Preserves unmanaged GUI prefs | Survives KeePassXC rewrites | Tradeoffs                                                                                                                                                                                                                                                                                                                                                                                                                          |
| ---------------------------------------------------------- | -------------------------------------------------- | ----------------------------- | --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **a. Full `keepassxc.ini` symlink / copy / template**      | Yes                                                | **No**                        | **No**                      | Clobbers browser integration, FDO Secrets, DB settings, and any GUI tweaks. `QSettings` rewrites the file atomically, which can break symlinks; read-only breaks saving settings.                                                                                                                                                                                                                                                  |
| **b. `mise` `[dotfiles]` `block`**                         | Yes                                                | Yes                           | **No**                      | `QSettings::IniFormat` **strips all comments (`#` and `;`)** on rewrite, destroying `mise` block markers on the next save.                                                                                                                                                                                                                                                                                                         |
| **c. `mise` `[dotfiles]` `merge = true` (INI)**            | **Yes**                                            | **Yes**                       | **Yes** (re-apply anytime)  | Best fit! `mise_util::ini_merge` auto-detects `.ini`, updates only declared keys, preserves everything else, uses no comment markers, and needs no external tools (`crudini`, Python, `kwriteconfig6`). **Limits:** must run while KeePassXC is closed; does **not** delete stale keys removed from source; on Wayland does not manage the compositor's portal binding. Use `merge = "missing"` if you only want initial defaults. |
| **d. `kwriteconfig6` / `crudini` / Python `configparser`** | **No** (extra deps; no `kwriteconfig6` on Windows) | Yes                           | Yes                         | Only worth using if you need dynamic key deletion/computation that `mise` `merge` cannot express.                                                                                                                                                                                                                                                                                                                                  |
| **e. `--config` / `KPXC_CONFIG` override**                 | Yes                                                | No                            | No                          | Still rewritten by KeePassXC unless read-only (which breaks saving preferences). Useful only to relocate the file or isolate a profile.                                                                                                                                                                                                                                                                                            |
| **f. KDE custom shortcut → CLI / D-Bus**                   | Linux only                                         | N/A                           | N/A                         | Works for `lockAllDatabases` only; **not possible** for Auto-Type (no CLI flag, no D-Bus method).                                                                                                                                                                                                                                                                                                                                  |

---

## 3. Recommended setup for this repo

Do **not** modify configs until you confirm the exact values on live hosts (see [Gaps and Uncertainties](#gaps-and-uncertainties)), but the cleanest target design fits this repo's existing `mise` structure:

### Spectacle (`home/.config/mise/conf.d/os-bootstrap/mise.kde.toml`)

1. Keep `home/.config/spectaclerc.tera` strictly for non-shortcut Spectacle preferences.
2. Keep `kwriteconfig6` for `~/.config/kglobalshortcutsrc` under `--group services --group org.kde.spectacle.desktop` (do **not** use `mise` `block`, full-file symlink, `.kksrc`, or `/etc/xdg/kglobalshortcutsrc`).
3. If you want `mise bootstrap` to apply changes **live** when run inside an active Plasma 6 session, branch on whether `org.kde.kglobalaccel` is reachable on the session D-Bus:
   - **Live session:** call `gdbus` / `busctl` `org.kde.KGlobalAccel.setShortcutKeys` (immediate, avoids race with `kglobalacceld`'s cached state).
   - **Headless / no session:** run `kwriteconfig6` (and print a reminder to log out/in if Plasma was already running).
4. Drop `--group services` in the `kwriteconfig5` branch if you still care about Plasma 5 hosts.
5. Remove the duplicate `mise` `block` on `~/.config/systemsettingsrc` so `kwriteconfig6` is the single writer (avoids comment-marker churn).

### KeePassXC (`mise.linux.toml` + `mise.windows.toml` / shared snippet)

Use **`mise` `[dotfiles]` INI merge** pointing at a minimal source snippet containing **only** the keys you care about (keep it out of `keepassxc_local.ini`):

```toml
# Example minimal source file: home/.config/keepassxc/keepassxc.shortcuts.ini
[General]
GlobalAutoTypeKey=86
GlobalAutoTypeModifiers=134217728

[Shortcuts]
# Add exact action names captured from your configured keepassxc.ini
```

```toml
# In mise.linux.toml (native package installs; add ~/.var/app/org.keepassxc.KeePassXC/... if using Flatpak)
[dotfile_groups.home.entries]
"~/.config/keepassxc/keepassxc.ini/shortcuts" = { source = ".config/keepassxc/keepassxc.shortcuts.ini", merge = true }
```

```toml
# In mise.windows.toml (verify %APPDATA% vs %LOCALAPPDATA% on your Windows install first!)
[dotfile_groups.home.entries]
"~/AppData/Roaming/KeePassXC/keepassxc.ini/shortcuts" = { source = ".config/keepassxc/keepassxc.shortcuts.ini", merge = true }
```

- Guard with a check or note that KeePassXC should be **closed** before running `mise dot apply`, otherwise KeePassXC will overwrite those keys on exit.
- On **KDE Plasma 6 Wayland**, document the one-time portal binding step (and the `#13578` workaround if Auto-Type stops firing after a full KeePassXC restart).
- Keep your exported `.kksrc` file only as a human-readable reference/backup (not wired into `mise bootstrap`).

---

## Gaps and uncertainties

Because this research session ran without direct access to a live KDE Plasma 6 session, a Windows KeePassXC install, or raw HTTP fetches beyond search excerpts, verify these five items locally before changing configs:

1. **Exact `KServiceActionComponent` serialization format on your Plasma 6 build:** Search excerpts conflicted on whether `[services][org.kde.spectacle.desktop]` entries written by Plasma 6 omit `,default,friendlyName` (just `Meta+Shift+Print\tMeta+Shift+S`) or require 3 comma-separated fields.
   Check `~/.config/kglobalshortcutsrc` right after editing `RectangularRegionScreenShot` in System Settings → Shortcuts.
2. **Spectacle internal (non-global) shortcuts:** We confirmed `spectaclerc` holds non-shortcut prefs and `ShortcutActions.cpp` holds the 10 global actions, and that modern Spectacle no longer relies on `spectacleui.rc` — but we did not inspect every QML file to confirm whether any secondary in-app shortcuts are user-remappable and persisted elsewhere.
3. **Exact Windows path for `keepassxc.ini` on KeePassXC 2.8.0:** `src/core/Config.cpp` maps roaming `keepassxc.ini` to `QStandardPaths::AppDataLocation` (`%APPDATA%\KeePassXC\`), whereas one `keepassxc.org/docs` excerpt listed `%LocalAppData%\KeePassXC\keepassxc.ini`. Confirm which file Windows KeePassXC actually reads/writes on your machine.
4. **Exact `[Shortcuts]` action key names and `GlobalAutoTypeKey`/`GlobalAutoTypeModifiers` integers:** Capture the exact keys/values generated by configuring shortcuts once in KeePassXC 2.8.0's GUI (`Tools → Settings`), since we did not pull the full action-name list.
5. **`mise` `merge` on `kglobalshortcutsrc`:** We did not empirically test `mise_util::ini_merge` against a real `kglobalshortcutsrc` containing `[services][org.kde.spectacle.desktop]` nested headers and literal `\t` bytes, though `kwriteconfig6` / D-Bus remain better choices regardless because of `kglobalacceld`'s in-memory state.

---

## Sources

### Spectacle & KDE Plasma 6

- Spectacle global shortcut action IDs: [`invent.kde.org/plasma/spectacle/-/blob/master/src/ShortcutActions.cpp`](https://invent.kde.org/plasma/spectacle/-/blob/master/src/ShortcutActions.cpp)
- Spectacle desktop entry & default `X-KDE-Shortcuts`: [`invent.kde.org/plasma/spectacle/-/blob/master/desktop/org.kde.spectacle.desktop.cmake`](https://invent.kde.org/plasma/spectacle/-/blob/master/desktop/org.kde.spectacle.desktop.cmake)
- Spectacle CLI options (`--background`, `--region`, `--copy-image`): [`invent.kde.org/plasma/spectacle/-/blob/master/src/CommandLineOptions.cpp`](https://invent.kde.org/plasma/spectacle/-/blob/master/src/CommandLineOptions.cpp)
- Plasma 6 `kglobalacceld` daemon & `KServiceActionComponent`: [`invent.kde.org/plasma/kglobalacceld/-/blob/master/src/kserviceactioncomponent.cpp`](https://invent.kde.org/plasma/kglobalacceld/-/blob/master/src/kserviceactioncomponent.cpp) and [`kserviceactioncomponent.h`](https://invent.kde.org/plasma/kglobalacceld/-/blob/master/src/kserviceactioncomponent.h)
- Plasma Desktop Keyboard Shortcuts KCM (`.kksrc` GUI-only import/export): [`invent.kde.org/plasma/plasma-desktop/-/tree/master/kcms/keys`](https://invent.kde.org/plasma/plasma-desktop/-/tree/master/kcms/keys)
- `kglobalshortcutsrc` failing to cascade via `$XDG_CONFIG_DIRS`: [KDE Bug 456958](https://bugs.kde.org/show_bug.cgi?id=456958)
- `QKeySequence::PortableText` / `listToString`: [Qt Documentation — `QKeySequence`](https://doc.qt.io/qt-6/qkeysequence.html)
- `org.kde.KGlobalAccel.xml` D-Bus interface (`allComponents`, `setShortcutKeys`): `github.com/KDE/kglobalaccel` / `invent.kde.org/frameworks/kglobalaccel`
- Key-collision behavior for `Print` in `[services][org.kde.spectacle.desktop]`: `plasma-manager` issue #136 (`github.com/nix-community/plasma-manager`)

### KeePassXC & Qt

- Config paths (`keepassxc.ini` vs `keepassxc_local.ini`, `KPXC_CONFIG` / `KPXC_CONFIG_LOCAL`, `isPortable()`, `GlobalAutoTypeKey`, `GlobalAutoTypeModifiers`, `GlobalAutoTypeRetypeTime`, `getShortcuts()` / `setShortcuts()`): [`github.com/keepassxreboot/keepassxc/blob/develop/src/core/Config.cpp`](https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/Config.cpp)
- Default keyboard shortcuts doc: [`github.com/keepassxreboot/keepassxc/blob/develop/docs/topics/KeyboardShortcuts.adoc`](https://github.com/keepassxreboot/keepassxc/blob/develop/docs/topics/KeyboardShortcuts.adoc)
- Wayland Auto-Type docs & requirements: `github.com/keepassxreboot/keepassxc/blob/develop/docs/topics/AutoType.adoc` and KeePassXC 2.8.0 release announcement (2026-10-21, `keepassxc.org`)
- D-Bus interface (no `autoType` method): `github.com/keepassxreboot/keepassxc` (`org.keepassxc.KeePassXC.MainWindow.xml`)
- KDE Plasma Wayland restart bug: [keepassxreboot/keepassxc#13578](https://github.com/keepassxreboot/keepassxc/issues/13578)
- Session-logout portal reactivation bug: [keepassxreboot/keepassxc#14025](https://github.com/keepassxreboot/keepassxc/issues/14025)
- `QSettings::IniFormat` stripping comments on rewrite: Qt Documentation / Qt Forum (`doc.qt.io` / `forum.qt.io`)
- `Qt::AltModifier` (`0x08000000` = `134217728`): [Qt Documentation — `Qt` namespace](https://doc.qt.io/qt-6/qt.html#KeyboardModifier-enum)

### `mise` dotfiles

- `mise` dotfiles `block` markers and `merge` (`format = "ini"`, `merge = true` / `"missing"`): [`mise.jdx.dev/dotfiles.html`](https://mise.jdx.dev/dotfiles.html)
- `mise_util::ini_merge` & `structured_merge` behavior (flat non-nesting INI, `#`/`;` comments, line-by-line preservation): `docs.rs/mise-util` (`jdx/mise`)

### Repo files inspected

- [`home/.config/mise/conf.d/os-bootstrap/mise.kde.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.kde.toml)
- [`home/.config/spectaclerc.tera`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/spectaclerc.tera)
- [`home/.config/mise/conf.d/os-bootstrap/mise.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.toml)
- [`home/.config/mise/conf.d/os-bootstrap/mise.arch.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.arch.toml)
- [`home/.config/mise/conf.d/os-bootstrap/mise.debian.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.debian.toml)
- [`home/.config/mise/conf.d/os-bootstrap/mise.fedora.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.fedora.toml)
- [`home/.config/mise/conf.d/os-bootstrap/mise.linux.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.linux.toml)
- [`home/.config/mise/conf.d/os-bootstrap/mise.windows.toml`](file:///home/mr-fw16/.local/share/chezmoi/.worktrees/chezmoi/feat-mise-bootstrap-dotfiles/home/.config/mise/conf.d/os-bootstrap/mise.windows.toml)

# Making the home mise config a project conf.d bootstrap

**Date:** 2026-12-20
**Question:** What if `<project-root>/home/.config/mise` were migrated into `<project-root>/.config/mise/conf.d/*` files
and then bootstrapped from the project root? What changes for config discovery, conf.d merging, platform files, project trust,
`dotfiles.root`, bootstrap packages and dotfiles, fresh-machine setup, and the global config?

All CLI behavior below was checked against the locally installed mise **2026.12.12** on Linux. Prototype checks used a throwaway
copy of the repository under `/tmp/proto-conf.Oi5Dot/src` with an isolated HOME and `MISE_STATE_DIR`. The current branch
was not modified.

## Summary

Moving the home config into project `.config/mise/conf.d/*` fragments can make `mise bootstrap` work from the project root
and can remove the need for `--config-dir`. It changes the model from "global config linked into a checkout" to "project
config in the checkout". That has three material costs:

1. Project config requires trust. `mise bootstrap --from` trusts the checkout for that run, but direct `mise bootstrap`,
   `mise -C ~/.dotfiles ...`, scripts, and non-TTY commands need a trust record first.
2. Project config is only active inside the checkout. There is no `~/.config/mise` global config, so later mise commands
   run from `~` do not see the tools, settings, dotfiles entries, or bootstrap packages. Running from the checkout (or `mise -C ~/.dotfiles`)
   is required.
3. Global-only settings are ignored in non-global config. The prototype emitted warnings and dropped `self_update.auto` and
   `windows_default_inline_shell_args`. The latter currently makes Windows `run_windows` hooks run under PowerShell; without
   it, mise's default Windows inline shell is `cmd /c` and the PowerShell hooks break.

The existing project toolchain in `.config/mise/config.toml` also loads alongside the moved home fragments and overrides
overlapping home `[tools]` entries because `conf.d` fragments load before `config.toml`.

## Config discovery and precedence

- Project config is discovered from the current directory upward. The supported paths include `mise.toml`, `mise/config.toml`,
  `.mise/config.toml`, `.config/mise.toml`, `.config/mise/config.toml`, and fragments in `.config/mise/conf.d/*.toml` ([Config file locations](https://mise.jdx.dev/configuration.html#mise-toml)).
- Within one directory, `.config/mise/conf.d/*.toml` fragments load in alphabetical order and before the directory's own
  `config.toml`, so `config.toml` overrides fragments ([Split config with conf.d](https://mise.jdx.dev/configuration.html#conf-d)).
- Configuration merges value by value rather than replacing whole files. `[tools]` merges per tool with the nearest file
  winning, `[env]` and `[vars]` merge per variable, `[settings]` merges per setting, and `[tasks]` merges per task name ([How config files combine](https://mise.jdx.dev/configuration.html#configuration-hierarchy)).
- For project config, `config_root` is the project directory, including for `.config/mise/config.toml` and `.config/mise/conf.d/*.toml`
  fragments. A conf.d folder is its own config root ([config_root](https://mise.jdx.dev/configuration.html#config-root)).
- A project's `.miserc.toml` (or `.config/miserc.toml`) is read from the current directory or a parent and needs no trust
  ([Where mise looks for .miserc.toml](https://mise.jdx.dev/configuration.html#miserc-locations), [What needs trust](https://mise.jdx.dev/security.html#what-needs-trust)).
  This is where `auto_env = true` must live; `[settings]` in `mise.toml` or `config.toml` is too late ([auto_env](https://mise.jdx.dev/configuration/settings.html#auto_env)).
- Trust belongs to config roots. `.config/mise` is a config root inside a project, and a project's `conf.d` folder can also
  be a root ([Manage trust](https://mise.jdx.dev/security.html#manage-trust)).

Prototype observation: with project config in `.config/mise`, `mise config ls` failed with `Config files in .../.config/mise/config.linux.toml
are not trusted` until `mise trust --yes .` ran. After trust, files loaded in this order: conf.d fragments, `.config/mise/config.toml`,
`.config/mise/config.linux.toml`.

## conf.d merging and platform files

- `conf.d` fragments are ordinary config files, so `[bootstrap.packages]` merges per package key, `[bootstrap.files]` merges
  per target path, `bootstrap.hooks` commands combine across config files (global first), and `[dotfiles]` entries merge
  by target path ([How declarations combine](https://mise.jdx.dev/bootstrap/packages/index.html#how-declarations-combine), [How configs combine](https://mise.jdx.dev/bootstrap/files.html#how-configs-combine), [Hooks](https://mise.jdx.dev/bootstrap.html#hooks), [How entries combine](https://mise.jdx.dev/dotfiles/reference.html#how-entries-combine)).
- Dotfile groups are different: a more local config file defining `[dotfile_groups.<name>]` replaces the whole group ([Selecting groups](https://mise.jdx.dev/dotfiles/groups.html#selecting-groups)).
  Prototype: putting `[dotfile_groups.home]` root/target/exclude in one shared fragment and `[dotfile_groups.home.entries]`
  in `config.linux.toml` caused the platform file to replace the group, losing `root = "."` and making sources resolve to
  `home/home`. Keep each group declaration and its entries in the same effective file or use a `conf.d` folder.
- Existing project `.config/mise/conf.d/ai.toml` collides by filename with home `.config/mise/conf.d/ai.toml`. One needs
  renaming; the prototype used `home-ai.toml`.
- Platform environments are enabled by `auto_env = true` in `.miserc.toml`, adding `unix`, `{os}`, and `{os}-{arch}` with
  lower precedence than explicit `-E`/`MISE_ENV` ([Platform environments](https://mise.jdx.dev/configuration/environments.html#platform-environments)).
  Platform environments do not appear in `mise_env`, so `vars.device_type` and `vars.gpu_vendor` remain driven by the explicit
  `kde`/`laptop`/`tablet` and `amd`/`nvidia`/`none` profiles.
- Under a project `.config/mise/` directory, `config.linux.toml` and `config.windows.toml` are the project environment files
  for the `linux` and `windows` environments ([File names and precedence](https://mise.jdx.dev/configuration/environments.html#file-names-and-precedence)).
  The prototype loaded `config.linux.toml` when the root `.miserc.toml` had `auto_env = true`.
- Alternative: a `.config/mise/conf.d/<name>/` folder can hold `mise.toml`, `mise.linux.toml`, and `mise.windows.toml`. Folder
  environment files load for platform environments and are not affected by `env_conf_d` ([conf.d folders](https://mise.jdx.dev/configuration.html#conf-d-folders)).
  Its config root is the folder itself, so `dotfiles.root` would need a relative path up out of `.config/mise/conf.d/<name>`
  instead of the cleaner `{{ config_root }}/home`.
- Alternative: set `env_conf_d = true` and use dotted fragment names such as `bootstrap.linux.toml`. That is opt-in until
  mise 2027.8.10, dots in fragment names are deprecated, and the behavior is scheduled to change ([conf.d environments](https://mise.jdx.dev/configuration/environments.html#conf-d-environments), [env_conf_d](https://mise.jdx.dev/configuration/settings.html#env_conf_d)).
  Keeping platform files as `.config/mise/config.<os>.toml` avoids that migration surface.

## Project trust and bootstrapping from the project root

- A project `mise.toml` needs `mise trust` before mise reads it; the docs explicitly call this out for `[bootstrap]` ([Quick start](https://mise.jdx.dev/bootstrap.html#quick-start)).
  Project config with `[settings]`, `[env]`, `[hooks]`, templates, or tool option tables is not in the no-trust allowlist
  ([What needs trust](https://mise.jdx.dev/security.html#what-needs-trust)).
- `mise bootstrap --from <url>` runs bootstrap from the checkout and "mise trusts that configuration for this run" ([Choose --from or --adopt](https://mise.jdx.dev/bootstrap/from-repository.html#choose-from-or-adopt)).
  That trust is run-scoped; a later direct `mise bootstrap` in the checkout still needs trust unless the directory already
  has a trust record.
- Typing a mise command interactively in an untrusted project can record trust without prompting when stdin/stdout/stderr
  are terminals and ownership checks pass ([Typed in a terminal](https://mise.jdx.dev/security.html#typed-in-a-terminal)).
  Scripts, CI without `CI`, and non-TTY runs fail with `Config files ... are not trusted` unless `mise trust` ran or `CI`
  is set ([CI and --yes](https://mise.jdx.dev/security.html#ci-and-yes)).
- `mise bootstrap` from a project config ran successfully in the prototype dry-run after `mise trust --yes .`: it listed
  the two PAM `[bootstrap.files]` entries and the home dotfile group and hooks.

## Global-only settings and Windows hooks

The prototype moved the current global `home/.config/mise/config.toml` into `.config/mise/conf.d/home.toml` and ran `mise
config ls`. mise warned:

```text
mise WARN  self_update.auto in non-global config .../.config/mise/conf.d/home.toml is ignored for security reasons
mise WARN  windows_default_inline_shell_args in non-global config .../.config/mise/conf.d/home.toml is ignored for security reasons
```

- `windows_default_inline_shell_args` is documented as global-only ([settings reference](https://mise.jdx.dev/configuration/settings.html#windows_default_inline_shell_args)).
  Its default on Windows is `cmd /c`. Moving the setting into project config makes it ignored, so `run_windows` bootstrap
  hooks would run under cmd instead of PowerShell unless each hook explicitly invokes PowerShell or the setting stays in
  global config.
- `self_update.auto` is also ignored outside global config; mise self-update auto behavior would be lost.
- Linux hooks are unaffected because mise's Unix inline shell is `sh -c` and the hooks are POSIX-sh compatible.

## dotfiles.root and the home tree

- `settings` templates support `dotfiles.root`, get `config_source` and `config_root`, and resolve a relative result against
  the config root ([Templates in settings](https://mise.jdx.dev/templates.html#settings-templates)).
- In the prototype, `dotfiles.root = "{{ config_root }}/home"` in `.config/mise/conf.d/home.toml` resolved to `<project-root>/home`;
  `mise dot apply --dry-run` planned 47 symlinks from that tree plus templates and the Zed copy.
- The existing `home/` tree, templates, and group definitions do not need to move. The `home/.config/mise` directory becomes
  unnecessary if its files are moved into project `.config/mise/` and the templates remain under `home/.config/`.
- The `dotfile_groups.home` group must keep its `root = "."`, `target = "~"`, `exclude` list, and `entries` together for
  the active platform; splitting the group across fragments loses the shared keys (see above).

## Fresh-machine and global-config implications

- `mise bootstrap --from <url> --from-dir ~/.dotfiles` can clone the repository and bootstrap from the project root using
  the moved project config, without `--config-dir`. That is the natural fresh-machine path if the config becomes project-only.
- `--adopt` still does not fit. `--adopt` clones the repository root into `~/.config/mise` (expecting `config.toml`, `conf.d/`, `tasks/` at the repository root)
  or restores a tracked setup repository with `.mise-history/format.toml` ([Global configuration (--adopt)](https://mise.jdx.dev/bootstrap/from-repository.html#global-mise-configuration),
  [Setup repository (--adopt)](https://mise.jdx.dev/bootstrap/from-repository.html#shared-dotfile-history)). This repository's
  config is under `home/.config/mise` today and would be under `.config/mise/` after the move, not at the repository root.
- If `--config-dir` is pointed at `.config/mise` after the move, mise links `~/.config/mise` to the project config directory.
  That would make the contributor config `.config/mise/config.toml` (pinned dev tools, `[env] HK_MISE=1`, `_.file = [".env"]`, `[hooks] postinstall`, dev tasks)
  part of global config, and the same files would also be project config when running from the checkout. That is a mixed-dev/global
  configuration and is not equivalent to the current `home/.config/mise` layout.
- Without `--config-dir`, `~/.config/mise` is absent or empty after bootstrap. Commands run from `~` will not load the home
  tools, dotfile entries, or bootstrap declarations; users must run from `<checkout>` or use `mise -C <checkout> ...`. `mise bootstrap --update` also needs to run from the checkout (or with `-C`), rather than from `~` through a config link.
- Global config coexistence: existing `~/.config/mise/config.toml` and `~/.config/mise/conf.d` would remain separate from
  the project config. If a machine already has global mise config, project config merges above it; `[tools]` and settings
  from global config remain active from `~`, while bootstrap/dotfiles sections would now live only in the project.
- Tool precedence changes inside the checkout: the existing project `.config/mise/config.toml` loads after `conf.d` and overrides
  overlapping home `[tools]` keys. Examples in this repository are `bun` (project `1.4.5` vs home `latest`), `cspell`, `python`,
  `hk`, `uv`, `yq`, `tombi`, `typos`, `rumdl`, `git-cliff`, `cocogitto`, `ls-lint`, `betterleaks`, and others. The home tools
  still apply outside the project when a global config exists; in a project-only setup they are only active in the checkout.
- Project `.config/mise/config.toml` also declares `[env]`, `[hooks] postinstall`, `[deps.bun]`, and dev tasks. Running bootstrap
  from the project root includes those project hooks and dependencies; the current `--from --config-dir` flow already loads
  the checkout's project config during bootstrap, as documented in the previous README note.
- Lockfile: project `.config/mise/mise.lock` exists for the contributor tools. Moving home `[tools]` into the same project
  means the project lockfile and tool set cover the merged tool list; `lockfile = true` / `lockfile_auto_prune = true` may
  rewrite or report the lockfile when home tools are added. Verify in a container before relying on a committed lockfile.

## Additional prototype findings

- `.miserc.toml` is discovered from the current directory and its parents, not from the
  `--from` checkout. Running `mise bootstrap --from ...` from `~` without `MISE_AUTO_ENV=true`
  did not read `~/.dotfiles/.miserc.toml`: mise warned about the platform config file and left
  `config.linux.toml` inactive, so the project-home dotfile group did not apply. Adding
  `MISE_AUTO_ENV=true` (or `auto_env = true` in a global `miserc.toml`) activated the platform
  environment and the dotfiles deployed. Commands run from inside the checkout later read the
  root `.miserc.toml` automatically.
- A `conf.d` folder used for platform files is also its own config root. With
  `.config/mise/conf.d/platform/mise.linux.toml`, `mise trust --yes .` trusted the folder
  rather than the project root, leaving `.config/mise/config.toml` untrusted. Prefer the
  project environment files directly under `.config/mise/`.
- Moving `required` prompt vars into project config would make every project mise command,
  including git hooks and CI, fail until the values are saved or exported. The branch uses
  `default` placeholders plus `prompt` so config loading still works and `--prompt-vars` can ask.
- The repository project config contains `[deps.uv] auto = true` and `[deps.capabilities] auto = true`
  through `.config/mise/conf.d/python.toml` and `.config/mise/conf.d/ai.toml`. After the config
  change, the first `mise x` (used by the git pre-commit hook) ran both stale providers and
  updated `.config/mise/mise.lock` plus `.config/mise/locks/*` before the hook completed.

## Verification on the implementation branch

Branch: `MRDGH2821/feat/mise-project-conf-d-bootstrap`. The moved files are
`.config/mise/conf.d/00-home.toml`, `.config/mise/conf.d/ai-home.toml`, the other home AI
fragments, `.config/mise/config.linux.toml`, `.config/mise/config.windows.toml`, and root
`.miserc.toml`; `home/.config/mise` is removed.

Podman test (Ubuntu 24.04, mise 2026.12.12, local bare repository, isolated HOME, fake
hook binaries):

```sh
MISE_AUTO_ENV=true mise -E kde,laptop,amd bootstrap \
  --from /srv/dotfiles.git --from-dir "$HOME/.dotfiles" --only dotfiles --yes
```

Observed and asserted:

- Clone succeeded and the checkout was clean after `--only dotfiles`.
- `~/.config/mise` stayed absent; no global config link was created.
- 47 home symlinks, 3 KDE plasma-workspace symlinks, rendered/copied machine files, the
  Zed `0600` copy, executable `.local/bin` files, and the fake Espanso/Soar hook effects all landed.
- Without `MISE_AUTO_ENV=true` the same command warned about `.config/mise/config.linux.toml`
  and did not deploy the project-home group; the first test failed the `.bashrc` assertion.
- From `~` after bootstrap, `mise config ls` produced no project config, `mise dot status` showed
  no active files and reported the previous group files as orphaned, and
  `mise bootstrap --update` had nothing to apply.
- From `~/.dotfiles` before trust, `mise dot apply --dry-run` failed with the untrusted config
  error. `mise trust --yes .` trusted the project; `mise config ls` then loaded
  `conf.d/00-home.toml`, `ai-*.toml`, `config.toml`, and `config.linux.toml`.
- Creating `.dotfiles/.miserc.local.toml` with `env = ["kde", "laptop", "amd"]` drove
  `device_type` and `gpu_vendor` and remained ignored by Git.
- `mise bootstrap --only files --dry-run` listed both PAM `[bootstrap.files]` entries.
- With `MISE_AUTO_ENV=false` and `MISE_ENV=windows`, `config.windows.toml` loaded, the
  `[tasks.bootstrap]` task parsed, and the packages dry-run reported 36 winget packages skipped
  on Linux. Windows execution was not tested.
- Server-side project config hooks/deps ran; the first hook invocation after the move updated
  `.config/mise/mise.lock` (3,885 insertions) and added 8 lock provenance files under
  `.config/mise/locks/`.

## Recommendation

Keep the linked-global-config flow on `MRDGH2821/feat/mise-bootstrap-dotfiles` (commits
`2a00c6f`, `47d3777`, `24026a3`, `2bdc1b1`) as the recommended fresh-machine path:
`mise bootstrap --from <url> --from-dir ~/.dotfiles --config-dir home/.config/mise`. It keeps
global tools and settings active outside the checkout, avoids project trust for the first run,
and keeps the global-only Windows shell and self-update settings effective.

The project `.config/mise/conf.d` bootstrap on this branch proves that `mise bootstrap` works from
the project root without `--config-dir`, but it makes the checkout the sole config source. That
requires `MISE_AUTO_ENV=true` for the initial `--from` run, trust for later non-interactive
commands, running updates from the checkout, accepting the merged contributor tool pins and
lockfile, losing global config outside the checkout, and moving Windows PowerShell hooks to a
task shell. Use this branch only if self-contained project configuration is preferred over
global config.

## Sources

- [mise configuration reference](https://mise.jdx.dev/configuration.html) — config locations, conf.d order, conf.d folders,
  config_root, .miserc.toml
- [Config environments](https://mise.jdx.dev/configuration/environments.html) — file names/precedence, conf.d environments,
  platform environments
- [mise settings reference](https://mise.jdx.dev/configuration/settings.html) — dotfiles.root, auto_env, env_conf_d, windows_default_inline_shell_args
- [Templates](https://mise.jdx.dev/templates.html) — templates in settings, config_source/config_root
- [Security and configuration trust](https://mise.jdx.dev/security.html) — what needs trust, implicit trust, typed commands,
  CI/--yes, trust roots
- [Bootstrap](https://mise.jdx.dev/bootstrap.html) — project config trust, run order, hooks, bootstrap task
- [Bootstrap from a repository](https://mise.jdx.dev/bootstrap/from-repository.html) — --from vs --adopt, trust for a run,
  --config-dir
- [Bootstrap packages](https://mise.jdx.dev/bootstrap/packages/index.html) — package declaration merging
- [Bootstrap files](https://mise.jdx.dev/bootstrap/files.html) — file declaration merging
- [Dotfiles reference](https://mise.jdx.dev/dotfiles/reference.html) and [Groups](https://mise.jdx.dev/dotfiles/groups.html)
  — entry merging and whole-group replacement
- Local mise 2026.12.12 experiments in `/tmp/proto-conf.Oi5Dot/src` with isolated HOME/state directories (trust failure, warnings, config order, dotfiles.root resolution, dry-run output)

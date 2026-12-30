# dotfiles

[![Copier](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/copier-org/copier/refs/heads/master/img/badge/black-badge.json)](https://github.com/copier-org/copier)

Dotfiles and machine setup managed with [mise](https://mise.jdx.dev/)
(`mise bootstrap` and `mise dotfiles`).

## Apply to a fresh machine

Install mise, then let mise clone this repository and bootstrap it from its
project config:

```sh
curl https://mise.run | sh
MISE_AUTO_ENV=true mise -E kde,laptop,amd bootstrap \
  --from <repository-url> \
  --from-dir ~/.dotfiles \
  --prompt-vars --yes
```

`--from` keeps the checkout at `~/.dotfiles`, trusts the repository's project
config for this run, and bootstraps from the project root. The machine setup
lives in `.config/mise/conf.d/` and `.config/mise/config.linux.toml` or
`config.windows.toml`; the root `.miserc.toml` enables platform config files.
Set `MISE_AUTO_ENV=true` for the initial `--from` run because `.miserc.toml` is
discovered from the current directory, which is outside the checkout; later
commands from `~/.dotfiles` read it automatically.
`--adopt` does not fit this repository: it expects the repository root to be
the global mise config (`config.toml`, `conf.d/`, and `tasks/` at the root) or a
tracked setup repository containing `.mise-history/format.toml`. Here the mise
files are under `.config/mise/`.

Choose the profiles for the machine: `kde` for KDE, `laptop` or `tablet`, and
`amd`, `nvidia`, or `none` for the GPU. `--prompt-vars` asks for `git_email`,
`pcloud_folder`, and `keepassxc_database`; the answers are saved outside the
repository. Provide them as environment variables of the same names to skip
the prompts, or set them after the first run:

```sh
cd ~/.dotfiles
mise trust
mise vars git_email=you@example.com
mise vars pcloud_folder=/path/to/pCloud
mise vars keepassxc_database=/path/to/database.kdbx
```

To keep the profile selection for the checkout, create the gitignored project
override file:

```sh
printf 'env = ["kde", "laptop", "amd"]\n' > ~/.dotfiles/.miserc.local.toml
```

On Windows (PowerShell), install mise first and use the same `--from` flow:

```powershell
$env:MISE_AUTO_ENV = "true"
mise -E laptop,none bootstrap --from <repository-url> --from-dir "$env:USERPROFILE\.dotfiles" --prompt-vars --yes
```

Use `laptop` or `tablet` and `amd`, `nvidia`, or `none`; omit `kde` on
Windows.

`--from` trusts the project config only for that run. Later commands must run
from the checkout (or with `mise -C ~/.dotfiles`), and non-interactive commands
need `mise trust ~/.dotfiles` first. Because the setup is project config, no
global `~/.config/mise` config is installed: global tools, settings, and
`mise dot apply` are only available while mise loads the project. The
checkout's contributor `.config/mise` config also loads, so its tool pins
override overlapping home `[tools]` entries.

Preview and apply parts independently from the checkout:

```sh
cd ~/.dotfiles
mise trust
mise bootstrap --dry-run
MISE_NO_HOOKS=1 mise dot apply
mise dot status
mise bootstrap --update
```

## Layout

`home/` is the single home-shaped source tree deployed to `~` with
`[dotfile_groups.home]` (`symlink-each` by default). Project setup lives in
`.config/mise/conf.d/00-home.toml` (settings, vars, and tools),
`.config/mise/conf.d/ai-*.toml`, and `.config/mise/config.linux.toml` or
`.config/mise/config.windows.toml`, loaded by `auto_env = true` in the root
`.miserc.toml`. `dotfiles.root` resolves to `{{ config_root }}/home`.

Templates use the `.tera` suffix, Tera syntax, `[vars]`, and the selected
config environments. Machine values are not committed.

### Explicit exceptions

- Machine-dependent files are rendered rather than linked:
  `.config/emplace.toml`, `.config/git/config`,
  `.config/marktext/dataCenter.json`, `.config/marktext/preferences.json`,
  `.config/spectaclerc`, and the PowerShell profiles. One shared
  `.config/powershell/profile.ps1.tera` source renders the six PowerShell and
  VSCode profile targets.
- `.config/zed/settings.json` is copied with permissions `0600` because a
  symlink cannot enforce the mode.
- `.config/plasma-workspace` deploys only when the `kde` profile is selected.
- Windows deploys the PowerShell profile templates plus `.shellcheckrc` and
  `.zshenv`; Linux owns the bash, zsh, `.config`, and `.local` trees, matching
  the previous OS selection rules.
- The root-owned `/etc/pam.d/fingerprint-sufficient` and
  `/etc/pam.d/u2f-sufficient` files are inline `[bootstrap.files]` entries in
  `config.linux.toml` with `root:root`, mode `0644`, and Linux gating.
- Setup without a native mise section lives in idempotent `[bootstrap.hooks]`
  entries. Windows PowerShell setup runs in `[tasks.bootstrap]` with
  `shell = "powershell -Command"` because `windows_default_inline_shell_args` is
  global-only and ignored in project config. `self_update.auto` is likewise
  global-only and is not set by the project config. Project `[tools]` and the
  project `mise.lock` now also cover the migrated home tool list.

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md) for setup, checks, and the contribution workflow.

## Licence

[MIT](./LICENSE)

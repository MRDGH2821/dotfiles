# dotfiles

[![Copier](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/copier-org/copier/refs/heads/master/img/badge/black-badge.json)](https://github.com/copier-org/copier)

Dotfiles and machine setup managed with [mise](https://mise.jdx.dev/)
(`mise bootstrap` and `mise dotfiles`).

## Apply to a fresh machine

Install mise, then let mise clone this repository, link its
`home/.config/mise` directory as the global mise config, and bootstrap the
machine:

```sh
curl https://mise.run | sh
mv ~/.config/mise ~/.config/mise.bak 2>/dev/null || true
mise -E kde,laptop,amd bootstrap \
  --from <repository-url> \
  --from-dir ~/.dotfiles \
  --config-dir home/.config/mise \
  --save-env --prompt-vars --yes
```

`--from` keeps the checkout at `~/.dotfiles` and applies it as a bootstrap
project. `--config-dir home/.config/mise` links `~/.config/mise` to the global
config directory inside that checkout. The target path must be missing, empty,
or already this link, so move an existing `~/.config/mise` aside first.
`--adopt` does not fit this repository: it expects the repository root to be
the global mise config (`config.toml`, `conf.d/`, and `tasks/` at the root) or a
tracked setup repository containing `.mise-history/format.toml`. Here the
global config lives under `home/.config/mise`.

Choose the profiles for the machine: `kde` for KDE, `laptop` or `tablet`, and
`amd`, `nvidia`, or `none` for the GPU. `--save-env` stores the selection in
`~/.config/mise/miserc.local.toml` (ignored by Git). `--prompt-vars` asks for
`git_email`, `pcloud_folder`, and `keepassxc_database`; the answers are saved
outside the repository. Provide them as environment variables of the same
names to skip the prompts, or set them after the first run:

```sh
mise vars git_email=you@example.com
mise vars pcloud_folder=/path/to/pCloud
mise vars keepassxc_database=/path/to/database.kdbx
```

On Windows (PowerShell), install mise first, move an existing config directory
aside if needed, and use the same `--from --config-dir` flow:

```powershell
if (Test-Path "$env:USERPROFILE\.config\mise") {
  Move-Item "$env:USERPROFILE\.config\mise" "$env:USERPROFILE\.config\mise.bak"
}
mise -E laptop,none bootstrap --from <repository-url> --from-dir "$env:USERPROFILE\.dotfiles" --config-dir home/.config/mise --save-env --prompt-vars --yes
```

Use `laptop` or `tablet` and `amd`, `nvidia`, or `none`; omit `kde` on
Windows.

`--from` runs bootstrap from the checkout under `~/.dotfiles`, so the
repository's contributor `.config/mise` configuration also loads during that
run. Later commands such as `mise dot apply` and `mise bootstrap --update` find
the linked global config through `~/.config/mise` and the checkout through that
link.

Preview and apply parts independently when needed:

```sh
mise bootstrap --dry-run
MISE_NO_HOOKS=1 mise dot apply
mise dot status
mise bootstrap --update
```

## Layout

`home/` is the single home-shaped source tree deployed to `~` with
`[dotfile_groups.home]` (`symlink-each` by default). `home/.config/mise/` is
the global mise configuration linked by the setup command above and excluded
from the dotfiles walk. Platform setup lives in `home/.config/mise/config.linux.toml`
and `home/.config/mise/config.windows.toml`, loaded by `auto_env = true` in
`home/.config/mise/miserc.toml`.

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
  entries. Windows hooks use `run_windows` and the global
  `windows_default_inline_shell_args = "powershell -NoProfile -Command"` setting.

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md) for setup, checks, and the contribution workflow.

## Licence

[MIT](./LICENSE)

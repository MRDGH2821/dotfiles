# dotfiles

[![Copier](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/copier-org/copier/refs/heads/master/img/badge/black-badge.json)](https://github.com/copier-org/copier)

Dotfiles and machine setup managed with [mise](https://mise.jdx.dev/)
(`mise bootstrap` and `mise dotfiles`).

## Apply to a fresh machine

Install mise, clone this repository, and link mise's global config to the
home-shaped source tree:

```sh
curl https://mise.run | sh
git clone <repository-url> ~/.dotfiles
mkdir -p ~/.config
mv ~/.config/mise ~/.config/mise.bak 2>/dev/null || true
ln -s ~/.dotfiles/home/.config/mise ~/.config/mise
cd ~
mise -E kde,laptop,amd bootstrap --save-env --prompt-vars --yes
```

Choose the profiles for the machine: `kde` for KDE, `laptop` or `tablet`, and
`amd`, `nvidia`, or `none` for the GPU. `--save-env` stores the selection in
`~/.config/mise/miserc.local.toml` (ignored by Git). `--prompt-vars` asks for
`git_email`, `pcloud_folder`, and `keepassxc_database`; the answers are saved
outside the repository. You can set them beforehand instead:

```sh
mise vars git_email=you@example.com
mise vars pcloud_folder=/path/to/pCloud
mise vars keepassxc_database=/path/to/database.kdbx
```

On Windows (PowerShell), link the config directory with a junction and run
bootstrap from the profile directory:

```powershell
git clone <repository-url> "$env:USERPROFILE\.dotfiles"
New-Item -ItemType Junction -Path "$env:USERPROFILE\.config\mise" -Target "$env:USERPROFILE\.dotfiles\home\.config\mise"
Set-Location $env:USERPROFILE
mise -E laptop,none bootstrap --save-env --prompt-vars --yes
```

Use `laptop` or `tablet` and `amd`, `nvidia`, or `none`; omit `kde` on
Windows.

Run machine setup from a directory outside the checkout. The repository's own
`.config/mise/config.toml` is its contributor toolchain, and mise loads it when
commands run from inside `~/.dotfiles`.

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

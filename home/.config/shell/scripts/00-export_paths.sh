# shellcheck shell=bash

# AppImages
export PATH="${HOME}/AppImages:${HOME}/Applications:${PATH}"

# XDG Base dirs

export XDG_STATE_HOME="${XDG_STATE_HOME:-${HOME}/.local/state}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-${HOME}/.cache}"

# mise (must come before antidot: antidot is a mise-installed tool)
export PATH="${HOME}/.local/share/mise/shims:${PATH}"
export PATH="/home/linuxbrew/.linuxbrew/bin:${PATH}"

# soar
export PATH="${XDG_DATA_HOME:-${HOME}/.local/share}/soar/bin:${PATH}"

# antidot
eval "$(antidot init)" || true

# XDG folders
export HISTFILE="${XDG_STATE_HOME}"/shell/history

# bin
export PATH="${HOME}/.local/bin:${PATH}"

# cargo
export PATH="${CARGO_HOME}/bin:${PATH}"

# bun
export PATH="${HOME}/.cache/.bun/bin:${PATH}"

# opencode
export PATH="${HOME}/.opencode/bin:${PATH}"

# Default Apps
export EDITOR="zed --wait"
export VISUAL="zed --wait"
export PAGER="less"

# Other variables
if command -v getenforce &>/dev/null; then
    export SELINUX_MODE="${SELINUX_MODE:-$(getenforce)}"
fi

# OpenCodex
# shellcheck source=/dev/null
source "${HOME}/.opencodex/codex-shell-env.sh"

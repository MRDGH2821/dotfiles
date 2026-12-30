### BASHRC START

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

# Source global definitions
if [[ -f /etc/bashrc ]]; then
  # shellcheck source=/dev/null
  . /etc/bashrc
fi

# User specific environment
if ! [[ ${PATH} =~ ${HOME}/.local/bin:${HOME}/bin: ]]; then
  PATH="${HOME}/.local/bin:${PATH}"
fi
export PATH

# Uncomment the following line if you don't like systemctl's auto-paging feature:
# export SYSTEMD_PAGER=

# Make less more friendly for non-text input files, see lesspipe(1)
# shellcheck disable=SC2312
[[ -x /usr/bin/lesspipe ]] && eval "$(SHELL=/bin/sh lesspipe)"

# User specific aliases and functions
if [[ -d ~/.bashrc.d ]]; then
  for rc in ~/.bashrc.d/*; do
    if [[ -f ${rc} ]]; then
      # shellcheck source=/dev/null
      . "${rc}"
    fi
  done
fi
unset rc

# Alias definitions.
# You may want to put all your additions into a separate file like
# ~/.bash_aliases, instead of adding them here directly.
# See /usr/share/doc/bash-doc/examples in the bash-doc package.

if [[ -f ~/.bash_aliases ]]; then
  # shellcheck source=/dev/null
  . ~/.bash_aliases
fi

# Bash prompt from Endeavour OS
# PS1='[\u@\h \W]\$ '

# Bash prompt from KDE Neon
# Set fancy prompt (non-color, unless we know we "want" color)
# shellcheck disable=SC2249 disable=SC2034
case "${TERM}" in
  xterm-color | *-256color) color_prompt=yes ;;
esac

# Move shell invocations to ~/.bashrc.d/

# Check for content outside managed bashrc sections and alert user
mkdir -p "${HOME}/.bashrc.d"

# Extract content before START marker (excluding shebang)
BEFORE_CONTENT=$(sed -n '1,/^### BASHRC START$/p' "${HOME}/.bashrc" | head -n -1 | grep -v '^#!/usr/bin/env bash$' | grep -v '^$' || true)

# Extract content after END marker
AFTER_CONTENT=$(sed -n '/^### BASHRC END$/,$p' "${HOME}/.bashrc" | tail -n +2 | grep -v '^$' || true)

# Check if any problematic content exists
if [[ -n ${BEFORE_CONTENT} ]] || [[ -n ${AFTER_CONTENT} ]]; then
  echo "⚠️  WARNING: Content found outside managed bashrc sections!" >&2
  echo "" >&2

  if [[ -n ${BEFORE_CONTENT} ]]; then
    echo "📍 Content BEFORE '### BASHRC START':" >&2
    echo "${BEFORE_CONTENT}" | nl -s': ' >&2
    echo "" >&2
  fi

  if [[ -n ${AFTER_CONTENT} ]]; then
    echo "📍 Content AFTER '### BASHRC END':" >&2
    echo "${AFTER_CONTENT}" | nl -s': ' >&2
    echo "" >&2
  fi

  echo "💡 Please move this content to ~/.bashrc.d/ files and re-run" >&2
fi

unset BEFORE_CONTENT AFTER_CONTENT

# Zoxide

eval "$(fzf --bash)" || true

eval "$(zoxide init bash --cmd cd)" || true

### BASHRC END

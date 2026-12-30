# shellcheck shell=bash

for _mise_shell_script in "${XDG_CONFIG_HOME:-${HOME}/.config}/shell/scripts/"*.sh; do
  if [[ -f ${_mise_shell_script} ]]; then
    # shellcheck source=/dev/null
    . "${_mise_shell_script}"
  fi
done
unset _mise_shell_script

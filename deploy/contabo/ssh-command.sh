#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# La llave de Actions solo puede desplegar un SHA; no abre una terminal.
if [[ ${SSH_ORIGINAL_COMMAND:-} =~ ^deploy\ ([a-f0-9]{40})$ ]]; then
    exec sudo -n /usr/local/sbin/almacen-deploy "${BASH_REMATCH[1]}"
fi
echo 'Solo se permite: deploy SHA' >&2
exit 64

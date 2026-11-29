#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077

[[ $EUID -eq 0 && $# -eq 0 ]] || {
    echo 'Uso: sudo bash /home/fernando/apps/almacenVilagro/actions-setup/prepare.sh' >&2
    exit 64
}
readonly source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly app=/home/fernando/apps/almacenVilagro
[[ $source_dir == "$app/actions-setup" ]] || { echo 'Ruta de instalacion inesperada.' >&2; exit 1; }
[[ -f $source_dir/almacen-actions.pub ]] || { echo 'Falta la llave publica de Actions.' >&2; exit 1; }

# El entorno inicial se transfirio por SSH y nunca se guardo en Git.
if [[ ! -f $app/config/backend.env ]]; then
    [[ -f $source_dir/backend.env.initial ]] || { echo 'Falta backend.env.initial.' >&2; exit 1; }
    install -d -o root -g root -m 0755 "$app"
    install -d -o root -g root -m 0700 "$app/config"
    install -o root -g root -m 0600 "$source_dir/backend.env.initial" "$app/config/backend.env"
    rm -- "$source_dir/backend.env.initial"
fi

bash "$source_dir/install.sh" "$source_dir/almacen-actions.pub"
if [[ ! -d $app/repo/.git ]]; then
    git clone --branch master https://github.com/joferdev2022/almacenBack.git "$app/repo"
fi
echo 'Preparacion de almacenVilagro completada.'
echo 'Entorno: /home/fernando/apps/almacenVilagro/config/backend.env'
echo 'Codigo: /home/fernando/apps/almacenVilagro/repo'
echo 'El primer despliegue requiere subir a GitHub los archivos Docker preparados.'

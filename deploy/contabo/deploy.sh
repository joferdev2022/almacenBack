#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export GIT_TERMINAL_PROMPT=0
umask 077

readonly app=/home/fernando/apps/almacenVilagro
readonly state=/var/lib/almacen-deploy
readonly repo=$app/repo
readonly image=almacen-backend
readonly builder=almacen-builder
readonly remote=https://github.com/joferdev2022/almacenBack.git

[[ $EUID -eq 0 && $# -eq 1 ]] || { echo 'Uso: sudo almacen-deploy SHA|--rollback|--cleanup' >&2; exit 64; }
[[ $1 =~ ^[a-f0-9]{40}$ || $1 == --rollback || $1 == --cleanup ]] || exit 64
[[ -d $state && -f $app/config/backend.env ]] || { echo 'Ejecuta primero install.sh.' >&2; exit 1; }
exec 9>"$state/deploy.lock"
flock -w 600 9 || { echo 'Hay otro despliegue en curso.' >&2; exit 1; }

current=
previous=
if [[ -f $state/revisions ]]; then
    mapfile -t revisions < "$state/revisions"
    current=${revisions[0]:-}
    previous=${revisions[1]:-}
fi
for revision in "$current" "$previous"; do
    [[ -z $revision || $revision =~ ^[a-f0-9]{40}$ ]] || exit 1
done

compose() {
    local revision=$1
    shift
    IMAGE_TAG="$revision" APP_ENV_FILE="$app/config/backend.env" \
        docker compose --project-name almacen --project-directory "$app/releases/$revision" \
        -f "$app/releases/$revision/compose.yaml" "$@"
}

cleanup() {
    # Solo contenedores detenidos del proyecto almacen. Docker protege los activos.
    docker container prune --force --filter label=com.docker.compose.project=almacen --filter until=24h || return 1
    # Solo nuestras etiquetas; nunca forzar el borrado de una imagen en uso.
    while IFS= read -r reference; do
        [[ $reference =~ ^almacen-backend:[a-f0-9]{40}$ ]] || continue
        [[ $reference == "$image:$current" || $reference == "$image:$previous" ]] && continue
        docker image rm "$reference" || echo "Imagen conservada porque esta en uso: $reference" >&2
    done < <(docker image ls --filter label=com.almacen.application=backend --format '{{.Repository}}:{{.Tag}}')
    # Builder exclusivo de Almacen; nunca limpiar el cache de tesistool.
    docker buildx prune --builder "$builder" --force --filter until=168h --max-used-space 2GB || return 1
    python3 - "$app/releases" "$current" "$previous" <<'PY'
import re
import shutil
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve(strict=True)
keep = set(sys.argv[2:])
for path in root.iterdir():
    if re.fullmatch(r'[a-f0-9]{40}', path.name) and path.name not in keep:
        if path.is_dir() and not path.is_symlink() and path.resolve().parent == root:
            shutil.rmtree(path)
PY
}

if [[ $1 == --cleanup ]]; then
    cleanup
    exit
fi

target=$1
if [[ $target == --rollback ]]; then
    [[ -n $previous ]] || { echo 'No hay una version anterior.' >&2; exit 1; }
    target=$previous
    docker image inspect "$image:$target" >/dev/null
    [[ -f $app/releases/$target/compose.yaml ]] || exit 1
else
    if [[ ! -d $repo/.git ]]; then
        git init "$repo"
        git -C "$repo" remote add origin "$remote"
    fi
    [[ $(git -C "$repo" remote get-url origin) == "$remote" ]] || exit 1
    git -C "$repo" fetch --prune --no-tags origin +refs/heads/master:refs/remotes/origin/master
    latest=$(git -C "$repo" rev-parse refs/remotes/origin/master)
    if [[ $target != "$latest" ]]; then
        echo 'Se omite este commit: master ya tiene uno mas reciente.'
        exit
    fi
    if [[ ! -d $app/releases/$target ]]; then
        stage=$(mktemp -d "$app/releases/.staging.XXXXXXXX")
        trap '[[ -z ${stage:-} ]] || rm -rf -- "$stage"' EXIT
        git -C "$repo" archive "$target" | tar -x -C "$stage"
        mv -- "$stage" "$app/releases/$target"
        stage=
    fi
    [[ -f $app/releases/$target/compose.yaml ]] || exit 1
    compose "$target" config --quiet
    if ! docker image inspect "$image:$target" >/dev/null 2>&1; then
        docker buildx build --builder "$builder" --pull --load \
            --label "org.opencontainers.image.revision=$target" \
            --tag "$image:$target" "$app/releases/$target"
    fi
fi

# La imagen se construye antes de reemplazar el contenedor activo.
if ! compose "$target" up --detach --no-build --wait --wait-timeout 180; then
    echo 'La nueva version fallo. Restaurando la version activa anterior.' >&2
    if [[ -n $current ]]; then
        if ! compose "$current" up --detach --no-build --wait --wait-timeout 180; then
            echo 'ERROR: tambien fallo la restauracion. Revisa Docker y la conexion a Atlas.' >&2
        fi
    else
        compose "$target" rm --stop --force backend || true
    fi
    exit 1
fi

if [[ $target != "$current" ]]; then
    previous=$current
    current=$target
fi
printf '%s\n%s\n' "$current" "$previous" > "$state/revisions.new"
mv -- "$state/revisions.new" "$state/revisions"
echo "Backend saludable, revision $current"
if ! git -C "$repo" -c advice.detachedHead=false checkout --detach "$current"; then
    echo 'AVISO: la API esta saludable, pero no se pudo actualizar la copia visible en repo/.' >&2
fi
# Un fallo de mantenimiento no revierte una API que ya esta saludable.
if ! cleanup; then
    echo 'AVISO: despliegue correcto; revisar la limpieza de recursos.' >&2
fi

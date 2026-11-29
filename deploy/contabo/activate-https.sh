#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077

[[ $EUID -eq 0 && $# -eq 0 ]] || {
    echo 'Uso: sudo bash /home/fernando/apps/almacenVilagro/actions-setup/activate-https.sh' >&2
    exit 64
}
readonly app=/home/fernando/apps/almacenVilagro
readonly proxy_dir=/home/fernando/apps/proxy
readonly source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly domain=vilagro.duckdns.org
readonly frontend=https://almacen-front.vercel.app
readonly override=$proxy_dir/compose.override.yaml

for file in proxy-almacen.yaml vilagro.caddy; do
    [[ -f $source_dir/$file ]] || { echo "Falta $file" >&2; exit 1; }
done
[[ -f $proxy_dir/Caddyfile && -f $proxy_dir/compose.yaml ]] || exit 1
docker network inspect almacen_proxy >/dev/null

python3 - <<'PY'
import socket
addresses = {item[4][0] for item in socket.getaddrinfo('vilagro.duckdns.org', 443, socket.AF_INET, socket.SOCK_STREAM)}
if addresses != {'92.242.190.26'}:
    raise SystemExit('El subdominio debe apuntar a 92.242.190.26.')
PY

expected_revision=$(curl --fail --silent --show-error --connect-timeout 5 --max-time 15 \
    http://127.0.0.1:8001/api/health | python3 -c \
    'import json,re,sys; data=json.load(sys.stdin); assert data.get("status")=="ok"; revision=data["revision"]; assert re.fullmatch("[a-f0-9]{40}",revision); print(revision)')

# No reemplazar overrides creados por otros proyectos.
if [[ -f $override ]] && ! cmp --silent "$override" "$source_dir/proxy-almacen.yaml"; then
    echo 'Ya existe un compose.override.yaml distinto. Integrar su red antes de continuar.' >&2
    exit 1
fi

candidate=$(mktemp "$proxy_dir/Caddyfile.vilagro.XXXXXXXX")
trap 'rm -f -- "$candidate"' EXIT
python3 - "$proxy_dir/Caddyfile" "$source_dir/vilagro.caddy" "$candidate" <<'PY'
from pathlib import Path
import sys
current = Path(sys.argv[1]).read_text()
fragment = Path(sys.argv[2]).read_text().strip()
if 'vilagro.duckdns.org' in current:
    if fragment not in current:
        raise SystemExit('Ya existe otro bloque para vilagro.duckdns.org; revisarlo manualmente.')
    candidate = current
else:
    candidate = current.rstrip() + '\n\n' + fragment + '\n'
Path(sys.argv[3]).write_text(candidate)
PY

proposed_proxy() {
    docker compose --project-directory "$proxy_dir" -f "$proxy_dir/compose.yaml" \
        -f "$source_dir/proxy-almacen.yaml" "$@"
}
proxy() {
    docker compose --project-directory "$proxy_dir" "$@"
}

proposed_proxy config --quiet
proposed_proxy run --rm --no-deps --volume "$candidate:/etc/caddy/Caddyfile:ro" \
    caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile

install -d -o root -g root -m 0700 "$app/backups"
backup=$(mktemp -d "$app/backups/proxy-vilagro.XXXXXXXX")
cp -- "$proxy_dir/Caddyfile" "$backup/Caddyfile"
had_override=false
if [[ -f $override ]]; then
    cp -- "$override" "$backup/compose.override.yaml"
    had_override=true
fi

rollback() {
    trap - ERR
    set +e
    echo "No se completo HTTPS. Restaurando proxy; respaldo: $backup" >&2
    cat "$backup/Caddyfile" > "$proxy_dir/Caddyfile"
    if [[ $had_override == true ]]; then
        install -m 0644 "$backup/compose.override.yaml" "$override"
    else
        rm -f -- "$override"
    fi
    proxy up --detach caddy
    proxy exec -T caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
    exit 1
}
trap rollback ERR

# Mantener el inode del Caddyfile que el contenedor monta como archivo.
cat "$candidate" > "$proxy_dir/Caddyfile"
install -o root -g root -m 0644 "$source_dir/proxy-almacen.yaml" "$override"
proxy up --detach caddy

reloaded=false
for attempt in {1..10}; do
    if proxy exec -T caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile; then
        reloaded=true
        break
    fi
    sleep 2
done
[[ $reloaded == true ]]

healthy=false
for attempt in {1..24}; do
    if curl --fail --silent --connect-timeout 5 --max-time 10 "https://$domain/api/health" \
        | python3 -c 'import json,sys; data=json.load(sys.stdin); assert data.get("status")=="ok" and data.get("revision")==sys.argv[1]' "$expected_revision" 2>/dev/null; then
        healthy=true
        break
    fi
    echo "Esperando HTTPS: intento $attempt de 24..."
    sleep 5
done
[[ $healthy == true ]]

cors_origin=$(curl --fail --silent --show-error --connect-timeout 5 --max-time 15 \
    -X OPTIONS "https://$domain/api/auth" -H "Origin: $frontend" \
    -H 'Access-Control-Request-Method: POST' -H 'Access-Control-Request-Headers: content-type,authorization' \
    --dump-header - --output /dev/null | tr -d '\r' \
    | awk 'tolower($1)=="access-control-allow-origin:" {print $2}')
[[ $cors_origin == "$frontend" ]]
curl --fail --silent --show-error --connect-timeout 5 --max-time 15 \
    https://tesistool.duckdns.org/api >/dev/null
trap - ERR
echo "HTTPS y CORS verificados: https://$domain/api"
echo "Revision: $expected_revision"
echo "Configuracion anterior respaldada en: $backup"

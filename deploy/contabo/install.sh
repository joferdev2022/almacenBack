#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077

[[ $EUID -eq 0 && $# -eq 1 ]] || {
    echo 'Uso: sudo bash deploy/contabo/install.sh /ruta/almacen-actions.pub' >&2; exit 64;
}
readonly source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly app=/home/fernando/apps/almacenVilagro
readonly state=/var/lib/almacen-deploy
readonly account=almacen-deploy
readonly account_home=$state/user
readonly key_file=$1

for file in deploy.sh ssh-command.sh buildkitd.toml; do
    [[ -f $source_dir/$file ]] || { echo "Falta $file" >&2; exit 1; }
done
bash -n "$source_dir/deploy.sh"
bash -n "$source_dir/ssh-command.sh"
[[ -f $key_file && $(awk 'END {print NR}' "$key_file") -eq 1 ]] || exit 1
read -r key_type key_body _ < "$key_file"
[[ $key_type == ssh-ed25519 && $key_body =~ ^[A-Za-z0-9+/=]+$ ]] || exit 1
ssh-keygen -lf "$key_file"
docker info >/dev/null
docker compose version
docker buildx version
command -v flock >/dev/null
command -v visudo >/dev/null
command -v python3 >/dev/null
python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 8001)); s.close()' || {
    # Permite repetir la instalacion si Almacen ya usa su propio puerto.
    [[ -f $state/revisions ]] || { echo 'El puerto 8001 esta ocupado.' >&2; exit 1; }
}

install -d -o root -g root -m 0755 "$app" "$app/releases" "$state" "$account_home" "$account_home/.ssh"
install -d -o root -g root -m 0700 "$app/config"
install -d -o root -g root -m 0700 "$app/backups"
if id "$account" >/dev/null 2>&1; then
    [[ $(getent passwd "$account" | cut -d: -f6) == "$account_home" ]] || exit 1
    [[ $(id -nG "$account") == "$account" ]] || exit 1
else
    useradd --home-dir "$account_home" --shell /bin/bash --user-group --no-create-home --password '*' "$account"
fi
install -o root -g root -m 0755 "$source_dir/deploy.sh" /usr/local/sbin/almacen-deploy
install -o root -g root -m 0755 "$source_dir/ssh-command.sh" /usr/local/bin/almacen-ssh
install -o root -g root -m 0600 "$source_dir/buildkitd.toml" "$state/buildkitd.toml"
printf 'restrict,command="/usr/local/bin/almacen-ssh" %s %s github-actions-almacen\n' \
    "$key_type" "$key_body" > "$account_home/.ssh/authorized_keys"
chown root:root "$account_home/.ssh/authorized_keys"
chmod 0644 "$account_home/.ssh/authorized_keys"
sudoers_file=$(mktemp)
trap 'rm -f -- "$sudoers_file"' EXIT
printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/almacen-deploy\n' "$account" > "$sudoers_file"
visudo -cf "$sudoers_file"
install -o root -g root -m 0440 "$sudoers_file" /etc/sudoers.d/almacen-deploy
sshd -t

docker network inspect almacen_proxy >/dev/null 2>&1 || docker network create almacen_proxy
if ! docker buildx inspect almacen-builder >/dev/null 2>&1; then
    docker buildx create --name almacen-builder --driver docker-container \
        --buildkitd-config "$state/buildkitd.toml"
fi
docker buildx inspect almacen-builder --bootstrap

cat > /etc/systemd/system/almacen-cleanup.service <<'UNIT'
[Unit]
Description=Limpieza de recursos Docker de Almacen
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/almacen-deploy --cleanup
UNIT
cat > /etc/systemd/system/almacen-cleanup.timer <<'UNIT'
[Unit]
Description=Limpieza diaria de Almacen

[Timer]
OnCalendar=daily
RandomizedDelaySec=30m
Persistent=true

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now almacen-cleanup.timer
echo 'Instalado. Completa config/backend.env antes del primer despliegue.'
echo 'Todavia no se ha cambiado Caddy ni reiniciado ninguna API.'

# Almacén: Render → Contabo con Docker y GitHub Actions

## Estado comprobado el 29 de noviembre de 2026

- Backend: `https://github.com/joferdev2022/almacenBack.git`, rama `master`.
- VPS: `92.242.190.26`, Ubuntu 24.04, acceso local con `ssh contabo`, usuario `fernando`.
- Docker, Compose y Caddy ya están instalados. `fernando` necesita contraseña para `sudo` y no tiene acceso directo al socket Docker.
- Existe otro proyecto, **tesistool**, en el puerto local 8000 y `tesistool.duckdns.org`. Almacén usa otro contenedor, la red `almacen_proxy` y el puerto **127.0.0.1:8001**.
- MongoDB permanece en Atlas, con las bases actuales `almacen` y `licoreria`.
- API pública: **`https://vilagro.duckdns.org/api`**, con HTTPS, acceso a Atlas y CORS verificados para **`https://almacen-front.vercel.app`**.
- El backend Docker está instalado en **`/home/fernando/apps/almacenVilagro`** y los pushes a **`master`** ya ejecutan pruebas, construyen la imagen y despliegan desde GitHub Actions.
- La limpieza diaria está habilitada; conserva la versión activa y la anterior. La configuración previa del proxy está respaldada dentro de `almacenVilagro/backups/`.

La instalación inicial ya está completada. Los pasos siguientes documentan cómo reproducirla desde cero; no es necesario repetirlos en el servidor actual. Después de cambiar la API del frontend, los usuarios deben cerrar la sesión anterior e iniciar sesión nuevamente para obtener un token firmado por Contabo.

## Estructura del VPS

Se mantiene la organización de proyectos dentro de `/home/fernando/apps`:

```text
/home/fernando/apps/
├── proxy/                    # Caddy compartido y certificados
├── tesistool/                # Proyecto existente
└── almacenVilagro/
    ├── actions-setup/        # Instalador y scripts preparados
    ├── repo/                 # Repositorio de GitHub y código de la versión activa
    ├── config/backend.env    # Secretos y CORS, fuera de Git
    ├── releases/<SHA>/        # Código de la versión activa y la anterior
    └── backups/              # Reservado para respaldos de configuración; la limpieza no lo toca
```

El nombre de carpeta es `almacenVilagro`; el proyecto Compose, la imagen y la red conservan los identificadores internos `almacen`, `almacen-backend` y `almacen_proxy`. MongoDB sigue en Atlas y no requiere un contenedor ni una carpeta de datos local. Los comandos privilegiados y el temporizador se instalan en las rutas habituales del sistema.

Si los archivos ya se transfirieron a `actions-setup/`, la preparación inicial se ejecuta desde PowerShell con:

```powershell
ssh -t contabo "sudo bash /home/fernando/apps/almacenVilagro/actions-setup/prepare.sh"
```

Este comando pide la contraseña de `fernando` en la terminal. Instala el acceso de despliegue, la red y el builder Docker, copia el entorno inicial a `config/backend.env` con permisos de root y clona GitHub en `repo/`. No cambia Caddy ni sustituye servicios en ejecución. Después se necesita publicar el código de despliegue en GitHub, ejecutar el primer despliegue y activar HTTPS.

## Cómo funciona

```text
push a master → GitHub Actions ejecuta pruebas
              → SSH con una llave exclusiva de Almacén
              → el VPS descarga de GitHub el commit probado
              → Docker construye la imagen antes de tocar el contenedor activo
              → Compose reemplaza el backend y espera su healthcheck
              → si falla, intenta restaurar la imagen anterior
              → si pasa, guarda el commit y limpia recursos antiguos

Vercel → HTTPS/Caddy existente → contenedor almacen-backend → MongoDB Atlas
```

Cada imagen se identifica por el SHA completo del commit. El despliegue está bloqueado frente a ejecuciones simultáneas y omite un commit si `master` ya avanzó. Hay una breve interrupción al reemplazar el único contenedor; esta configuración no promete despliegues sin cortes. Una caída externa de Atlas puede impedir tanto el arranque como la restauración.

## 1. Elegir el subdominio

Subdominio elegido: **`vilagro.duckdns.org`**. Se verificó que su registro A apunta a **`92.242.190.26`** y no publica AAAA. El usuario confirmó que la IP del VPS está autorizada en Atlas. Frontend confirmado: **`https://almacen-front.vercel.app`**.

Si después compras un dominio, puedes usar `api.tudominio.com` con un registro A a esa IP. Caddy obtiene y renueva el certificado HTTPS. Los puertos 80/443 ya los atiende el proxy existente; no iniciar otro proxy ni publicar el 8001 a Internet.

## 2. Preparar variables antes del primer push

El código ahora toma MongoDB de `MONGODB_URI` y la firma de tokens de `JWT_SECRET`, en lugar de credenciales escritas en Python. La configuración local de MongoDB se conservó en `.env`, que está ignorado por Git.

**Antes de desplegar este código nuevamente en Render**, agregar allí `MONGODB_URI` con la conexión actual de Atlas y comprobar `JWT_SECRET`/`JWT_ALGORITHM`. Esto permite mantener Render disponible durante la transición. Si cambia la clave JWT respecto de la usada anteriormente, los usuarios deben iniciar sesión otra vez.

En Atlas → Network Access, autorizar **92.242.190.26/32**. Conservar las IP necesarias para Render mientras dure la transición. Las credenciales que estuvieron en el código siguen presentes en el historial de Git; reemplazarlas en Atlas y actualizar ambos servicios de forma coordinada.

## 3. Crear una llave exclusiva para Actions

En PowerShell de tu PC:

```powershell
ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\almacen_actions" -C "github-actions-almacen"
```

Dejar vacía la frase de contraseña de esta llave de automatización. No usar tu llave personal `contabo_ed25519` para Actions. La llave pública termina en `.pub`; la privada no tiene extensión.

```powershell
scp "$env:USERPROFILE\.ssh\almacen_actions.pub" contabo:/home/fernando/almacen-actions.pub
ssh contabo
```

Los siguientes pasos se ejecutan en esa terminal SSH. `sudo` solicitará la contraseña de `fernando` en la terminal; no se guarda en GitHub ni se necesita enviarla por chat.

## 4. Subir los archivos e instalar el despliegue una vez

Primero revisar, confirmar y subir los cambios de este repositorio a `master`. El job de despliegue permanece desactivado hasta crear la variable indicada en el paso 7; las pruebas sí corren con cada push.

En Contabo:

```bash
git clone --branch master https://github.com/joferdev2022/almacenBack.git "$HOME/almacen-deployment-setup"
cd "$HOME/almacen-deployment-setup"
sudo bash deploy/contabo/install.sh /home/fernando/almacen-actions.pub
```

El instalador crea el usuario técnico `almacen-deploy`, una llave SSH restringida al comando `deploy SHA`, el constructor Docker `almacen-builder`, la red `almacen_proxy` y un temporizador diario de limpieza. No concede acceso al usuario técnico a una terminal ni al grupo Docker. El único comando sudo permitido es el script de despliegue instalado por root. Quien pueda modificar `master` puede cambiar el código ejecutado en producción; proteger esa rama y las credenciales de Actions.

El repositorio respondió a una descarga HTTPS sin credenciales durante la inspección. Si pasa a privado, será necesario adaptar el acceso de lectura del VPS con una deploy key; la llave Actions → VPS tiene otra función.

Copiar el ejemplo de entorno y completar valores reales:

```bash
sudo install -o root -g root -m 0600 deploy/contabo/backend.env.example /home/fernando/apps/almacenVilagro/config/backend.env
sudo nano /home/fernando/apps/almacenVilagro/config/backend.env
```

Variables que debes completar:

| Variable | Valor |
| --- | --- |
| `MONGODB_URI` | Conexión de Atlas; contraseñas con caracteres especiales deben estar codificadas para URL |
| `MONGODB_DATABASE` | `almacen` |
| `MONGODB_LIQUOR_DATABASE` | `licoreria` |
| `JWT_SECRET` | Secreto largo aleatorio, por ejemplo generado con `openssl rand -hex 32` |
| `JWT_ALGORITHM` | `HS256` |
| `CORS_ORIGINS` | URL exacta del frontend de Vercel, sin barra final; separar varios orígenes con coma |

El archivo de secretos queda fuera de Git y de las imágenes Docker. `DATABASE_URL`, que en tu `.env` local apuntaba a PostgreSQL, no se usa como conexión de MongoDB.

## 5. Primer despliegue y comprobación local

Desde el clon del paso anterior:

```bash
sudo /usr/local/sbin/almacen-deploy "$(git rev-parse HEAD)"
curl --fail http://127.0.0.1:8001/api/health
```

La respuesta debe tener `status: ok` y el SHA desplegado en `revision`. Este endpoint comprueba también el acceso a MongoDB. Todavía no cambiar el frontend si la prueba falla.

## 6. Enlazar con el Caddy existente y activar HTTPS

Una vez saludable el backend Docker, se puede ejecutar el procedimiento preparado desde PowerShell:

```powershell
ssh -t contabo "sudo bash /home/fernando/apps/almacenVilagro/actions-setup/activate-https.sh"
```

El script comprueba el DNS y la API local, valida Caddy, respalda la configuración, conecta la red de Almacén y comprueba HTTPS, la revisión, CORS y tesistool. Si falla después del cambio, intenta restaurar la configuración anterior del proxy. Requiere los archivos `activate-https.sh`, `proxy-almacen.yaml` y `vilagro.caddy` en `actions-setup/`.

Como alternativa, los pasos manuales equivalentes son:

Si no existe ya un `compose.override.yaml` en el directorio del proxy, instalar el archivo preparado:

```bash
sudo install -o root -g root -m 0644 deploy/contabo/proxy-almacen.yaml /home/fernando/apps/proxy/compose.override.yaml
sudo nano /home/fernando/apps/proxy/Caddyfile
```

Si ya existe un override, integrar su contenido en ese archivo en lugar de sobrescribirlo. Mantener el bloque actual de tesistool y **añadir**, sustituyendo el dominio de ejemplo:

```caddyfile
vilagro.duckdns.org {
    encode zstd gzip
    reverse_proxy almacen-backend:8000
}
```

Validar y conectar el proxy a la nueva red:

```bash
cd /home/fernando/apps/proxy
sudo docker compose config --quiet
sudo docker compose run --rm --no-deps caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo docker compose up -d caddy
curl --fail https://vilagro.duckdns.org/api/health
```

La primera conexión de Caddy a la red requiere recrear el contenedor del proxy y puede interrumpir brevemente ambos proyectos. Los certificados y datos del proxy permanecen en sus directorios actuales. Para cambios posteriores solo de Caddyfile se puede usar `sudo docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile`.

Comprobar CORS con el origen real de Vercel:

```bash
curl -i -X OPTIONS https://vilagro.duckdns.org/api/auth \
  -H 'Origin: https://almacen-front.vercel.app' \
  -H 'Access-Control-Request-Method: POST' \
  -H 'Access-Control-Request-Headers: content-type'
```

`Access-Control-Allow-Origin` debe coincidir con Vercel. Si existe un registro AAAA, también debe apuntar al IPv6 correcto del VPS; corregirlo o quitarlo si no vas a usar IPv6.

## 7. Activar GitHub Actions

En el repositorio **almacenBack** → Settings → Secrets and variables → Actions → Secrets, crear secretos de repositorio:

| Secret | Valor |
| --- | --- |
| `CONTABO_HOST` | `92.242.190.26` |
| `CONTABO_PORT` | `22` |
| `CONTABO_SSH_KEY` | Contenido completo de la privada `almacen_actions`, con encabezado y pie |
| `CONTABO_KNOWN_HOSTS` | Entrada de host verificada, como se explica debajo |

Para copiar la privada al portapapeles local, sin imprimirla en la consola:

```powershell
Get-Content -Raw "$env:USERPROFILE\.ssh\almacen_actions" | Set-Clipboard
```

Para obtener la clave pública del servidor a través de tu conexión SSH ya verificada y copiar la entrada de `known_hosts`:

```powershell
$serverPublicKey = ssh -o StrictHostKeyChecking=yes contabo "cat /etc/ssh/ssh_host_ed25519_key.pub"
("92.242.190.26 " + (($serverPublicKey -split '\s+')[0..1] -join ' ')) | Set-Clipboard
```

Esto no usa `StrictHostKeyChecking=no` ni acepta automáticamente una clave obtenida por la red sin verificarla. Si cambias el puerto, el primer campo debe ser `[92.242.190.26]:PUERTO`.

En la pestaña **Variables**, crear `CONTABO_DEPLOY_ENABLED` con valor **`true`**. Desde Actions puedes ejecutar el workflow manualmente sobre `master` para comprobar la primera conexión. Después de eso, los pushes a `master` despliegan automáticamente si pasan las pruebas; los pull requests ejecutan pruebas sin desplegar.

## 8. Cambiar Vercel al final

Cuando HTTPS, MongoDB y CORS estén verificados, reemplazar `https://almacenback.onrender.com/api` por la nueva URL HTTPS terminada en `/api` en el frontend:

- `src/app/services/auth.service.ts`
- `src/app/services/data.service.ts`

Subir ese cambio al repositorio del frontend para que Vercel publique su nueva versión. Probar inicio de sesión, productos, ventas, caja y reportes desde Vercel. Conservar Render hasta terminar estas pruebas; luego desactivar el backend de Render para no mantener dos despliegues involuntariamente.

## Limpieza automática y datos

- Conserva la imagen y el código de la versión activa y la anterior.
- Elimina otras imágenes etiquetadas `almacen-backend:SHA`, sin forzar la eliminación si siguen en uso.
- Elimina contenedores detenidos de Compose **solo del proyecto `almacen`**, con más de 24 horas.
- Elimina carpetas de versiones antiguas dentro de `almacenVilagro/releases`, comprobando el nombre SHA y su ubicación.
- Limpia caché del builder exclusivo `almacen-builder`; su recolector apunta a 2 GB y el mantenimiento considera caché sin uso en 7 días. Es un objetivo de GC, no un límite físico estricto.
- Limita los logs del backend a archivos rotados de aproximadamente 10 MB × 3.
- Ejecuta mantenimiento después de despliegues saludables y diariamente mediante `almacen-cleanup.timer`.

No se ejecuta `docker system prune`, `docker volume prune`, ni `compose down -v`. No se eliminan volúmenes, respaldos, secretos, datos de Atlas ni recursos de tesistool. La limpieza no reemplaza una política de respaldos de MongoDB; mantener los respaldos de Atlas según tu plan.

## Operación y recuperación

```bash
# Estado e historial de despliegues
sudo cat /var/lib/almacen-deploy/revisions
sudo docker ps --filter label=com.docker.compose.project=almacen
sudo docker logs --tail 100 almacen-backend-1

# Restaurar manualmente la version anterior conservada
sudo /usr/local/sbin/almacen-deploy --rollback

# Revisar limpieza diaria
systemctl list-timers almacen-cleanup.timer
sudo journalctl -u almacen-cleanup.service --no-pager -n 50
```

La restauración cambia el código y la imagen, no revierte datos ni deshace migraciones de base de datos. Si se modifica la lógica de persistencia en el futuro, garantizar compatibilidad con la versión anterior antes de desplegar. Los scripts de despliegue instalados por root no se reemplazan a sí mismos al hacer push; si se modifican, revisar los cambios y volver a ejecutar el instalador.

## Documentación oficial

- [Docker Compose: espera de servicios saludables](https://docs.docker.com/reference/cli/docker/compose/up/)
- [Docker Buildx: limpieza por builder](https://docs.docker.com/reference/cli/docker/buildx/prune/)
- [GitHub Actions: concurrencia](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency)
- [Caddy: HTTPS automático](https://caddyserver.com/docs/automatic-https)
- [MongoDB Atlas: acceso por IP](https://www.mongodb.com/docs/atlas/security/ip-access-list/)

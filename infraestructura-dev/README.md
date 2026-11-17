# Servidor de desarrollo SERLOGIN ERP (VPS liviano)

Stack: **Gitea** (SQLite) + **Postgres dev** + **Caddy** (HTTPS) + **runner CI** opcional.
Consumo aproximado: ~600 MB RAM sin CI.

## VPS recomendado
2 vCPU · 4 GB RAM · 40–80 GB SSD · Ubuntu 24.04 (Hetzner CX22, Contabo, DigitalOcean, etc.).
Si son 2 GB de RAM: funciona sin el runner (CI) y con swap de 2 GB.

## 1. Preparar el servidor (una sola vez)
```bash
# como root
adduser deploy && usermod -aG sudo deploy
# SSH solo con llave: PasswordAuthentication no en /etc/ssh/sshd_config
apt update && apt -y upgrade
apt -y install ufw fail2ban unattended-upgrades
ufw allow 22/tcp && ufw allow 80/tcp && ufw allow 443/tcp && ufw allow 2222/tcp
ufw enable
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
curl -fsSL https://get.docker.com | sh && usermod -aG docker deploy
```

## 2. DNS
Crea un registro **A**: `git.tudominio.com` → IP del VPS. (Sin dominio: usa Tailscale y acceso por IP/VPN.)

## 3. Levantar
```bash
sudo mkdir -p /opt/serlogin-dev && sudo chown deploy /opt/serlogin-dev
# copia esta carpeta (infraestructura-dev/*) a /opt/serlogin-dev
cd /opt/serlogin-dev
cp .env.example .env && nano .env        # dominio y clave de Postgres
docker compose up -d
docker compose exec -u git gitea gitea admin user create \
  --admin --username TU_USUARIO --email tu@correo --must-change-password=false --password 'CLAVE_LARGA'
```
Entra a `https://git.tudominio.com`, activa **2FA** en tu cuenta.

## 4. Crear repos y ramas
- Organización `segurimax`; repos privados: `serlogin-erp` (principal) y `flota-api-pasante001`.
- Sube el código: `git remote add origin https://git.tudominio.com/segurimax/serlogin-erp.git && git push -u origin main && git push origin main:develop`
- Settings → Branches → proteger `main` y `develop`: push directo prohibido, PR obligatorio, 1 aprobación, CI debe pasar.
- Usuario del pasante: rol **Write** solo en `flota-api-pasante001`.

## 5. CI (cuando quieras)
1. Gitea → Administración → Actions → Runners → copia el token a `.env` (`RUNNER_TOKEN`).
2. `docker compose --profile ci up -d`
3. Copia `workflows/ci.yml` a `.gitea/workflows/ci.yml` del repo.

## 6. Respaldos
```bash
chmod +x backup/backup.sh
( crontab -l; echo "0 3 * * * /opt/serlogin-dev/backup/backup.sh" ) | crontab -
```
Copia `/opt/backups` a otro sitio (otro disco o máquina). Un respaldo en el mismo servidor no cuenta.

## 7. Flujo de trabajo diario
```
main (producción, tags v0.1.0, v0.2.0…)
 └ develop (integración, se despliega a dev)
    └ feat/flota-vehiculo  → Pull Request → revisión tuya → merge
```
Commits: `feat:`, `fix:`, `chore:`, `docs:`. Releases: `git tag v0.1.0 && git push --tags`.
Conexión a la BD dev desde tu PC: `ssh -L 5433:127.0.0.1:5433 deploy@git.tudominio.com`.

## Reglas de seguridad
- Nunca datos reales en dev (conductores, CSV de Traccar): solo sintéticos.
- Nunca subir `.env`, `*.csv`, `*.xlsx`, credenciales.
- Registro de usuarios deshabilitado: las cuentas las creas tú.

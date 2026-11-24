# HTTPS para el API de pruebas (Punto 3.7)

**Actualizado:** 23 de noviembre de 2026.

## Estado actual observado

- El servicio de pruebas en `186.4.240.226:8083` (`uvicorn`) responde en **HTTP plano** (`http://186.4.240.226:8083/docs` → `200`).
- El mismo endpoint en HTTPS (`https://186.4.240.226:8083/docs`) falla sin TLS.
- La consulta DNS pública de `api-pruebas.tiendabolsillo.com` y `api-staging.tiendabolsillo.com` devuelve `NXDOMAIN`.
- Producción (`https://api.tiendabolsillo.com`) ya opera detrás de Caddy (`Via: 1.1 Caddy`).

Este directorio prepara el proxy inverso Caddy para habilitar HTTPS automático con Let's Encrypt en cuanto la persona responsable cree el DNS y reenvíe los puertos en la red del servidor de pruebas (`dockersrv` `192.168.1.11` detrás de `pve` `186.4.240.226`).

## Requisitos externos en infraestructura (no automatizables desde GitHub)

1. **DNS:** crear registro `A` para `api-pruebas.tiendabolsillo.com` apuntando a `186.4.240.226`.
2. **Router / Firewall en `pve` (`186.4.240.226`):** reenviar puertos TCP `80` (desafío ACME HTTP-01 y redirección a HTTPS) y `443` hacia `192.168.1.11` (`dockersrv`).
3. **Desplegar Caddy en `dockersrv`:**
   - Si `tdservice` escucha en `127.0.0.1:8083` en el host, usar `STAGING_UPSTREAM=host.docker.internal:8083`.
   - Si Caddy se conecta a la red Docker del Compose de `tdservice`, usar `STAGING_UPSTREAM=tdservice:8083`.
   ```sh
   STAGING_API_DOMAIN=api-pruebas.tiendabolsillo.com \
   ACME_EMAIL=infra@tiendabolsillo.com \
   STAGING_UPSTREAM=host.docker.internal:8083 \
   sh infra/staging-https/apply-staging-https.sh
   ```
4. **Cerrar exposición HTTP directa:** una vez validado HTTPS, enlazar `tdservice` en `127.0.0.1:8083:8083` y cerrar el puerto público `8083` en el router/firewall.
5. **Coordinación con frontend y CORS:**
   - En el backend de pruebas, actualizar `CORS_ALLOWED_ORIGINS=https://pruebas.tiendabolsillo.com,http://localhost:3000`.
   - En el frontend (`tiendabolsillo-frontend`), actualizar `.env.pruebas` a `https://api-pruebas.tiendabolsillo.com` tras comprobar el certificado en vivo.

## Verificación automática del endpoint TLS

```sh
python scripts/verify_staging_https.py \
  --url https://api-pruebas.tiendabolsillo.com \
  --origin https://pruebas.tiendabolsillo.com
```

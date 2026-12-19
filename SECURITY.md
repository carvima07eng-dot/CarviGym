# Política de seguridad

## Versiones soportadas

Las correcciones de seguridad se proporcionan para la línea de versión más reciente:

| Versión | Soportada |
| --- | --- |
| 4.0.x | Sí |
| < 4.0 | No |

## Reportar una vulnerabilidad

No abras un issue público en GitHub para una vulnerabilidad sospechada.

Envía un reporte privado con:

- versión/commit afectado y plataforma (Windows/Android/Web/API/Docker)
- impacto y componente afectado
- pasos de reproducción o prueba de concepto
- logs/capturas con secretos eliminados
- mitigación sugerida (si la hay)

Si no existe un canal privado de seguridad configurado para este repositorio, contacta directamente al propietario del proyecto antes de publicar detalles.

## Objetivos de respuesta

- Acuse de recibo: dentro de 3 días laborables
- Triaje inicial: dentro de 7 días laborables
- Corrección/publicación: según severidad y explotabilidad

## Alcance relevante

Los reportes son especialmente relevantes para:

- problemas de autenticación/sesión/tokens
- IDOR o bypass de autorización
- problemas de subida de archivos/path traversal/serving de archivos
- SSRF, inyección o ejecución remota de código
- exposición de datos sensibles (tokens, claves, datos personales, exportaciones)
- problemas de confianza en launcher/update/instalación local de escritorio

## Guía mínima de despliegue seguro

- **TLS obligatorio para exposición pública**: publica CarviGym detrás de un proxy inverso con HTTPS/TLS válido (Let's Encrypt, certificado corporativo, etc.). No expongas el puerto 8080 del contenedor directamente a Internet.
- **LAN/local**: en red local/Wi-Fi de confianza se puede usar HTTP, dejando claro que es solo para entorno local no público.
- **Proxy inverso y cabeceras forwarded**: en `prod` (`application-prod.yml`) el backend usa por defecto `server.forward-headers-strategy: ${SERVER_FORWARD_HEADERS_STRATEGY:none}` (valor por defecto `none`, no `framework`). Configura `framework` o `native` solo detrás de un proxy/LB TLS de confianza que sanee y reescriba `X-Forwarded-*`/`Forwarded`; si no hay proxy confiable o la app se expone directamente, mantén `none` y no confíes en forwarded headers.
- **`TRUSTED_PROXIES` (IP real de cliente)**: configura IPs/CIDR confiables para que `ClientIpResolver` (`backend/src/main/java/com/carvigym/api/config/ClientIpResolver.java`) resuelva la IP real del cliente (rate-limit/auditoría) solo cuando `remoteAddr` pertenece a un proxy confiable. `TRUSTED_PROXIES` no controla el procesado de forwarded headers de Spring.
- **HSTS**: configurable con `carvigym.security.hsts.enabled` (por defecto `false`). Habilítalo solo cuando todo el servicio sea HTTPS real de extremo a extremo detrás de un proxy TLS de confianza (y con `server.forward-headers-strategy` en `framework`/`native` según la plataforma, además de `TRUSTED_PROXIES` configurado). En HTTP local no aporta protección; no lo habilites en LAN.
- **CORS allowlist explícita**: define `CORS_ALLOWED_ORIGINS` con orígenes exactos (sin `*`). El perfil `prod` rechaza comodines.
- **Secretos**: `JWT_SECRET` debe ser aleatorio y de al menos 32 bytes (ej. `openssl rand -base64 48`). `POSTGRES_PASSWORD` no tiene valor por defecto seguro: cámbiala junto con cualquier credencial antes de cualquier despliegue compartido.
- **Swagger/OpenAPI**: deshabilitado en `prod` por defecto; úsalo solo en perfiles de desarrollo (`h2`/`local`).
- **Base de datos/migraciones**: Flyway aplica al arrancar las migraciones SQL versionadas presentes (`V1-V5, V8-V15`) en `h2`/`postgresql`. No uses `ddl-auto` permisivo en producción; revisa backups antes de actualizar.
- **Superficie de red**: limita puertos expuestos, usa firewall y mantén PostgreSQL/pgAdmin enlazados a loopback o red privada.

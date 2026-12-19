# CarviGym — Release Candidate Checklist (ejecutable)

> Alcance: checklist accionable para promover un Release Candidate (RC) público de CarviGym.
> Regla: **no marcar PASS sin evidencia** (comando, log, hash o captura). Si algo no se ejecutó, dejar `PENDIENTE` con responsable/fecha.
> Evidencia local confirmada (commit `e1550d5`, 2026-12-19): backend `mvnw -o test` 145 tests PASS; `flutter analyze --no-pub --fatal-infos --fatal-warnings` PASS; `flutter test --no-pub -j 1` 701 tests PASS; `flutter build web --release --no-pub` PASS; `scripts/test-release.ps1` PASS; `scripts/build-release.ps1` ejecutado sobre el árbol validado (ver §7). **Reejecutar y adjuntar evidencia nueva si cambia el commit/tag.**

## 0) Metadatos de release (rellenar)

- Fecha: `____-__-__`
- Responsable RC: `________________`
- Commit: `git rev-parse HEAD` => `________________________________________`
- Tag propuesto: `v____`
- Rama/worktree: `________________`
- Entorno validado (local/staging/prod-like): `________________`

**Criterio PASS:** commit/tag registrados y la evidencia adjunta corresponde exactamente a ese commit.

---

## 1) Higiene de repo

Comandos (PowerShell, desde raíz del repo):

```powershell
git status --short --branch
git fetch --tags --prune
git tag --list --sort=-v:refname | Select-Object -First 10
git rev-parse HEAD
# Confirmar que no se empaqueta estado interno del equipo
git ls-files -- '.team/*'
Get-ChildItem -Force -Name | Where-Object { $_ -eq '.team' }
```

Verificaciones manuales:
- [ ] Árbol limpio (sin cambios sin commit) antes de cortar tag RC.
- [ ] Tag RC creado/anotado y apunta al commit validado.
- [ ] No existe carpeta `.team/` en el artefacto de release ni en el commit/tag.
- [ ] Política `pubspec.lock` confirmada: si el proyecto decide lockfile reproducible, `frontend/pubspec.lock` debe existir, estar versionado y el build usar `--enforce-lockfile`; si no, documentar explícitamente la decisión. **Confirmado (commit `e1550d5`, 2026-12-19): `frontend/pubspec.lock` versionado; CI, `build-release.ps1` y `docs` usan `flutter pub get --enforce-lockfile`.**

**PASS:** `git status` limpio + tag correcto + sin `.team/` + política de lockfile confirmada/documentada.
**FAIL:** árbol sucio, tag apunta a otro commit, aparece `.team/`, o la política de lockfile es ambigua.

---

## 2) Backend (JDK 21)

Preflight:

```powershell
java -version   # debe ser JDK 21
cd backend
.\mvnw.cmd -v
```

Compilación / tests (PowerShell):

```powershell
cd backend
# Compilar (rápido)
.\mvnw.cmd -o -DskipTests clean package

# Wave8 (ajustar el patrón si el suite se renombra; confirmar nombre real antes de ejecutar)
.\mvnw.cmd -o test "-Dtest=*Wave8*"

# V12 + OneRM (ajustar patrón al nombre real del suite)
.\mvnw.cmd -o test "-Dtest=*V12*OneRm*Test,*V12*"

# Suite completa backend
.\mvnw.cmd -o test
```

**PASS:** exit code 0 en los comandos ejecutados; suite completa verde; JDK 21 en uso.
**FAIL:** cualquier test fallido, error de compilación, o ejecución con JDK distinto a 21.
**Evidencia local (commit `e1550d5`, 2026-12-19):** suite completa 145 PASS, 0 failures/errors/skipped; Wave8 PASS (16 tests); V12+OneRM PASS. Job CI `backend-postgres` valida Flyway + Hibernate validate contra PostgreSQL 16 limpio.

---

## 3) Frontend (Flutter)

Preflight:

```powershell
cd frontend
flutter --version
flutter pub get --enforce-lockfile
```

> Nota: `--enforce-lockfile` exige `pubspec.lock`. Si la política RC es sin lockfile, registrar excepción aprobada y usar `flutter pub get` (no marcar este paso como PASS sin decisión).

Analyze / tests / build web:

```powershell
cd frontend
flutter analyze --no-pub
flutter test --no-pub -j 1
flutter build web --release --no-pub
```

**PASS:** exit code 0 en analyze, tests y build web; sin warnings tratados como error pendientes.
**FAIL:** errores de analyze/test/build, o build sin lockfile cuando la política exige lockfile.
**Evidencia local (commit `e1550d5`, 2026-12-19):** `flutter analyze --no-pub --fatal-infos --fatal-warnings` PASS (No issues found); `flutter test --no-pub -j 1` 701 tests PASS; `flutter build web --release --no-pub` PASS (Built build/web).

---

## 4) Seguridad / configuración (release público)

Revisar `.env`/secret store (nunca commitear secretos). Comprobaciones:

```powershell
# Longitud JWT_SECRET (>= 32 bytes). Ejemplo seguro local (NO imprimir secreto real):
# $env:JWT_SECRET.Length  # caracteres; para bytes reales usar UTF8 byte count
python -c "import os; s=os.environ.get('JWT_SECRET',''); print(len(s.encode('utf-8')))"  # esperado >= 32

# POSTGRES_PASSWORD no debe ser default/placeholder
# Revisar .env / secret manager: no usar postgres, password, changeme, carvigym, admin.

# CORS allowlist explícita (sin wildcard)
Select-String -Path backend/src/main/resources/application*.yml -Pattern "cors|allowed-origins" -Context 0,5

# Proxy / forwarded headers
Select-String -Path backend/src/main/resources/application-prod.yml -Pattern "forward-headers-strategy|trusted|proxy" -Context 0,3

# Health endpoint
Invoke-WebRequest -Uri "http://localhost:8080/api/health" -Method GET | Select-Object StatusCode, Content
```

Criterios:
- [ ] `JWT_SECRET` >= 32 bytes (criptográficamente aleatorio). **PASS/FAIL:** longitud/entropía verificada en entorno destino.
- [ ] `POSTGRES_PASSWORD` no es valor por defecto/placeholder. **PASS/FAIL:** confirmado en secret store.
- [ ] CORS allowlist explícita, sin `*` en producción. **PASS/FAIL:** configuración efectiva revisada.
- [ ] `TRUSTED_PROXIES` configurado **solo** cuando hay proxy confiable delante; rango/red exacta. **PASS/FAIL:** coincide con topología real.
- [ ] `forward-headers-strategy: framework` solo si existe proxy TLS que sanea `X-Forwarded-*` (evita spoofing). **PASS/FAIL:** proxy sanea headers o estrategia deshabilitada.
- [ ] HSTS habilitado solo con HTTPS real extremo a extremo (cliente -> proxy/CDN -> app). **PASS/FAIL:** cadena TLS verificada.
- [ ] `GET/HEAD /api/health` responde 200 en entorno objetivo. **PASS/FAIL:** status 200.

---

## 5) GDPR / smoke funcional

Ejecutar en entorno de prueba (no producción real con datos vivos salvo ventana controlada):

```powershell
# Export de datos usuario (autenticado)
# Invoke-RestMethod -Method Get -Uri "https://<host>/api/users/me/export" -Headers @{ Authorization = "Bearer <TOKEN_TEST>" } -OutFile ./evidence/gdpr-export.json

# Smoke reportes duplicados OPEN => 409
# 1) Crear reporte OPEN
# 2) Repetir mismo reporte/clave -> esperar HTTP 409
```

Checklist:
- [ ] `GET /api/users/me/export` devuelve export completo para usuario de prueba (JSON/archivo esperado). **PASS:** 200 + contenido válido.
- [ ] Flujo de borrado de cuenta en entorno de prueba ejecutado y verificado (datos inaccesibles/anonimizados según política). **PASS:** flujo completo + evidencia.
- [ ] Reportes duplicados OPEN devuelven `409 Conflict`. **PASS:** segunda solicitud responde 409.

**No inventar resultados:** adjuntar request/response (sin tokens) o capturas.

---

## 6) Migraciones DB (Flyway)

Confirmar presencia de migraciones esperadas:

```powershell
Get-ChildItem backend/src/main/resources/db/migration/h2 -Name
Get-ChildItem backend/src/main/resources/db/migration/postgresql -Name
```

Criterios:
- [ ] H2 contiene: `V1__...` a `V5__...`, `V8__...` a `V15__...` (según estructura actual). **Confirmado (commit `e1550d5`, 2026-12-19): V1-V15 presentes y versionadas; validación Flyway H2 vía suite backend.**
- [ ] PostgreSQL contiene el mismo set esperado. **Confirmado (commit `e1550d5`, 2026-12-19): V1-V15 versionadas en `postgresql/`; CI `backend-postgres` ejecuta Flyway + Hibernate validate + smoke sobre PostgreSQL 16 limpio.**
- [ ] Validar que `V13-V15` se ejecutan en arranque/migración (H2 + PostgreSQL) en la rama/tag RC y que no hay drift de checksum Flyway. **Estado (2026-12-19): V13-V15 versionadas en ambos motores; V13-V14 workout receipts/single active session, V15 open-report guard único (parcial en PostgreSQL, equivalente funcional en H2).**
Smoke de migración (entorno limpio de prueba):

```powershell
# Ejemplo local (ajustar a perfil/DB real): levantar backend con DB vacía y observar Flyway migrate OK
# .\mvnw.cmd spring-boot:run -Dspring-boot.run.profiles=local
```

**PASS:** migraciones presentes y arranque/migración en DB limpia OK.
**FAIL:** falta migración esperada, drift H2/PostgreSQL, o fallo de Flyway.

---

## 7) Empaquetado / distribución

Precondición: firma Android configurada (`frontend/android/key.properties`) y keystore disponible.

Build release:

```powershell
# LAN (APK apunta a IP:puerto LAN)
powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1 -ApiHost <ip:puerto>

# Dominio TLS público (APK apunta a dominio HTTPS)
powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1 -ApiHost api.tu-dominio.com
```

Pruebas de artefacto:

```powershell
# Solo si scripts/test-release.ps1 existe en la rama de release
powershell -ExecutionPolicy Bypass -File scripts\test-release.ps1
```

Checksums:

```powershell
Get-FileHash .\dist\CarviGym.apk -Algorithm SHA256
Get-FileHash .\dist\CarviGym-Windows.zip -Algorithm SHA256
# Generar/actualizar SHA256SUMS (incluir todos los artefactos publicados)
Get-ChildItem .\dist -File | Where-Object { $_.Name -in @('CarviGym.apk','CarviGym-Windows.zip') } | ForEach-Object { "$( (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower() )  $($_.Name)" } | Set-Content .\dist\SHA256SUMS -Encoding ascii
Get-Content .\dist\SHA256SUMS
```

Criterios:
- [ ] `build-release.ps1` ejecutado sin `-SkipTests` y sin `-SkipWindowsBuild` en release final. **PASS/FAIL.**
- [ ] APK firmado con keystore de release (no debug). **PASS:** firma verificada.
- [ ] Windows ZIP contiene bundle esperado (`CarviGym.exe`, `server/carvigym-server.jar`, runtime Java si aplica). **PASS.**
- [ ] `scripts/test-release.ps1` existe y PASS. **Confirmado (commit `e1550d5`, 2026-12-19): `scripts/test-release.ps1` PASS (distribución, rechazo de paquetes incompletos, instalación, actualización y recuperación).**
- [ ] `SHA256SUMS` generado y coincide con artefactos. **PASS.**
- [ ] Símbolos Android (`dist/debug-symbols/android`) archivados de forma segura. **PASS.**

---

## 8) Backup / restore / rollback

Antes de desplegar RC/prod:

```powershell
# Backup Postgres (ejemplo; ajustar host/db/user)
$ts = Get-Date -Format "yyyyMMdd-HHmmss"
pg_dump -h <host> -U <user> -d <db> -Fc -f ".\evidence\backup-$ts.dump"
```

Restore de prueba (entorno aislado):

```powershell
# Restaurar en DB de prueba vacía
pg_restore --clean --if-exists -h <host> -U <user> -d <db_restore_test> ".\evidence\backup-$ts.dump"
```

Rollback artefacto:
- [ ] Conservar release anterior en `dist/.dist-history` o almacenamiento equivalente.
- [ ] Procedimiento de rollback documentado: restaurar binarios previos + (solo si compatible) restaurar DB backup.
- [ ] Validar que la versión anterior arranca y responde `/api/health`.

**PASS:** backup creado, restore probado en entorno aislado, rollback ensayado/documentado.
**FAIL:** no hay backup verificable, restore falla, o no existe ruta de rollback.

---

## 9) Evidencia a adjuntar al RC

- [ ] Commit SHA + tag.
- [ ] Salida/resumen de tests backend (total/pass/fail) y comandos exactos.
- [ ] Salida/resumen de `flutter analyze`, `flutter test`, `flutter build web`.
- [ ] `SHA256SUMS` y hashes individuales.
- [ ] Evidencia de firma Android (sin exponer keystore/contraseñas).
- [ ] Evidencia de smoke `/api/health`, GDPR export/delete (entorno prueba), 409 reportes duplicados.
- [ ] Evidencia de backup + restore probado.
- [ ] Fecha/hora y responsable.
- [ ] Nota de dirty-workspace: si la evidencia proviene de dirty main/worktree, marcar explícitamente y no tratar como evidencia del tag limpio.

## 10) Criterio final de salida RC

**GO (PASS):** secciones 1-8 en PASS con evidencia adjunta, sin secretos expuestos, sin `.team/`, artefactos reproducibles y rollback listo.
**NO-GO (FAIL):** cualquier FAIL en seguridad, migraciones, tests críticos, empaquetado firmado o backup/restore. 




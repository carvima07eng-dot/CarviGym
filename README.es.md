# CarviGym v4.0

[English](README.md) | **Español**

[![Tests](https://github.com/carvima07eng-dot/CarviGym/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/carvima07eng-dot/CarviGym/actions/workflows/tests.yml)
[![Licencia MIT](https://img.shields.io/badge/licencia-MIT-blue)](LICENSE)
![Windows | Android | Web](https://img.shields.io/badge/plataforma-Windows%20%7C%20Android%20%7C%20Web-0A7AFF)

CarviGym es una aplicación de entrenamiento de fuerza para deportistas y entrenadores. Combina planificación de rutinas, un mapa muscular en 3D y seguimiento del progreso con herramientas de gestión para gimnasios.

[Pruebas automatizadas](https://github.com/carvima07eng-dot/CarviGym/actions/workflows/tests.yml) · [Compilaciones para Windows y Android](https://github.com/carvima07eng-dot/CarviGym/actions/workflows/native-builds.yml)

Funciona en **Windows** (app de escritorio nativa con servidor Spring Boot y Java 21 integrados), **Android** y **Web**. Basta con abrir CarviGym en el PC para que los móviles de la misma red Wi-Fi lo descubran automáticamente con verificación criptográfica de instancia (`instanceId`).

## Funcionalidades (v4.0)

### Motor 3D v4.0, Entrenamiento Científico, IA y Rendimiento

- **3D Anatomical & Animated Exercise Engine v4.0**: visor anatómico 3D esculpido a 60 fps en Flutter puro con **27 ejercicios animados en 3D** y 4 sistemas modulares de equipamiento (bancos, mancuernas, poleas dinámicas con columna de placas viva y paralelas), **3 morfologías paramétricas** (*Atleta · Hipertrofia · Fitness*), **pins flotantes 3D interactivos**, esqueleto interior en modo **Rayos X** con anillos de torque articular en vivo, planos biomecánicos de profundidad y reloj de tempo `3·1·1·0`.
- **Workout Science Pro (V12)**: tipos de serie (*Warmup `W` · Dropset `D` · Fallo `F`*), RPE decimal (`0.5`), edición en vivo de series (*Tap-to-Edit*), **Overload Coach Banner**, historial comparativo de 3 sesiones, superseries con rail visual y auto-avance, cronómetro con presets y auto-arranque, sustitución instantánea con preview 3D, creador de ejercicios personalizados + favoritos con caché `ETag`/`304`, persistencia offline de borradores de sesión y Cockpit de escritorio en 2 columnas.
- **Spotter IA Camera v4.0 + Hands-Free Voice**: 11 perfiles cinemáticos con HUD biomecánico profesional (arcos goniómetro en articulaciones, píldora de tempo concéntrico/excéntrico, trayectoria de barra codificada por velocidad con fantasma de la Rep 1, barra de simetría bilateral L/R, tarjeta de informe post-serie), control bidireccional por voz (STT/TTS) y sistema anti-trampas estructural (`isSimulated`).
- **AI Coach v4.0 (SSE + `LocalAthleteCoach`)**: respuestas en tiempo real por **streaming SSE** con botón *Detener*, cerebro local sin configuración (`LocalAthleteCoach`) con contexto real de mesociclo, Big-6 y medidas corporales, tarjetas de acción interactivas inline (guardar rutina, generar mesociclo, aplicar objetivos), búsqueda y renombrado de conversaciones, tablas Markdown y lectura por voz.
- **Daily Wellness v4.0, TDEE & Smart Recovery**: **Meal Presets** de 1 toque + favoritos, **calculadora TDEE y macros Mifflin-St Jeor**, cuenta atrás inteligente de recuperación muscular (24h/48h/72h) y escudo automático de descarga (*deload*).
- **PR Trophy Room, Heatmap & 3× HD PNG Share**: sala de trofeos de récords personales con **sparklines de progresión 1RM**, mapa de consistencia de 16 semanas con puntuación de *readiness*, estándares Big-6 y exportación de tarjetas **PNG HD 3×** (*Athlete Card*, *Wrapped*, *PR Card*).

### Gamificación, funciones sociales y controles de cuenta

- **Controles de seguridad**: rotación de *Refresh Tokens* con detección de reutilización y revocación de familia, JWT de acceso de 15 min con `jti` + `tokenVersion` + `/logout-all` + `/change-password`, limitación de tasa (`RateLimitFilter`), cabeceras CSP/HSTS/COOP/CORP, STOMP 1.2 con cierre `4401` ante revocación, sanitización de imágenes (`ImageIO`/WebP sin EXIF ni políglotas), cifrado local AES-GCM, protección Android `FLAG_SECURE`, pin anti-secuestro en LAN y opciones de exportación y borrado de datos (`GET /api/users/me/export` y borrado verificado `DELETE /api/users/me`).
- **Social Safety & Rich Reactions**: sistema de bloqueos bidireccionales y reportes de contenido (`BlockService`), visibilidad de publicaciones (`PUBLIC` / `FRIENDS_ONLY`), reacciones emoji enriquecidas (`🔥 💪 👏 ⚡ ❤️`), comparativa 3D, chat paginado en tiempo real con estado online y recibos de lectura.
- **Weekly Boss Fight, Rangos, Ligas y Wrapped**: raid cooperativo semanal en tiempo real (excluyendo series de calentamiento), rangos de Bronce a Élite, ligas semanales, retos comunitarios e insignias.

### B2B Enterprise OS v4.0, Coaching CRM 360° & Corporate HR Wellness

- **Digital Waiver / PAR-Q+ & ICE**: firmas digitales versionadas, cuestionario PAR-Q+ de 7 puntos, contacto de emergencia (ICE), control de cumplimiento, alta médica en 1 toque y alerta/override auditado en Kiosco.
- **PT Session Packs & 90-Day Analytics**: gestión de bonos de entrenamiento personal, consumo/ajuste de créditos, previsión de ingresos diferidos vs. reconocidos, alertas de saldo bajo (`<= 2`) y línea temporal de asistencias de 90 días.
- **Retention Playbooks & `"MRR Rescatado (30d)"`**: motor de retención con ofertas `WIN-XXXXX` en 1 toque, campañas por lotes, canje en recepción y medición real de MRR rescatado frente a MRR en riesgo.
- **Immutable Staff Audit Log & Broadcast Announcements v2**: registro de auditoría inmutable con exportación CSV/JSON, anuncios segmentados (`ALL`, `DEPARTMENT`, `COACH_CLIENTS`, `AT_RISK`) con tasa de lectura y auto-rotación en **TV Wallboard** 16:9 sobre canal `/public` aislado.
- **White-Label Studio, Kiosk QR & Corporate HR (`k-anonymity`)**: marca blanca con contraste WCAG automático, terminal de recepción en directo (`EN SALA` sobre `/staff`), directorio HR con roles y privacidad matemática *k-anonymity* (`k >= 5`) con supresión complementaria.

## Tecnologías

| Parte | Stack |
|---|---|
| App | Flutter 3 (`4.0.0+7`) · Riverpod · GoRouter · Dio · Motor 3D v4.0 CustomPainter · fl_chart · flutter_animate · ML Kit Pose Detection · TTS/STT · STOMP 1.2 WebSocket |
| Servidor | Spring Boot 3.2 (`carvigym-api` `4.0.0`, Java 21) · Spring Security + JWT Rotation · JPA/Hibernate (`ddl-auto: validate`) · Flyway (`V1..V12`) · WebSocket STOMP 1.2 · OpenAPI/Swagger |
| Base de datos | PostgreSQL 16 (Docker / producción) o H2 en archivo con backups rotativos (app de escritorio Windows) |
| IA | Motor local integrado (`LocalAthleteCoach`) sin configuración + cualquier API compatible con OpenAI (por defecto Groq con `openai/gpt-oss-120b` y streaming SSE) |

## Puesta en marcha

### Con Docker (PostgreSQL 16 + servidor)

```bash
cp .env.example .env   # define JWT_SECRET y las contraseñas de la base de datos
docker compose up -d
```

El API queda en `http://localhost:8080` y la documentación Swagger en `http://localhost:8080/swagger-ui.html`.

> Para mantener las sesiones abiertas entre reinicios en Docker (o antes de desplegar), añade `JWT_SECRET` (mínimo 32 caracteres, p. ej. `openssl rand -base64 48`) en un archivo `.env` junto a `docker-compose.yml`. Si se deja vacío, el contenedor genera una clave temporal en cada arranque.

### Desarrollo sin Docker

```bash
cd backend
./mvnw spring-boot:run -Dspring-boot.run.profiles=h2
```

```bash
cd frontend
flutter run
```

El perfil `h2` usa una base de datos en memoria; `local` la guarda en `~/.carvigym`.

### App de escritorio (Windows) y APK (Android)

En Windows, `scripts/build-release.ps1` compila `carvigym-api-4.0.0.jar`, la app nativa de Windows y la APK de Android, generando en `dist/`:

- `CarviGym-Windows/CarviGym.exe`, con ventana nativa oscura, servidor Spring Boot integrado (`carvigym-server.jar`), runtime Java 21 recortado (con soporte de locales `en`/`es`) y DLLs de VC++ Runtime incluidos.
- `CarviGym-Windows.zip`, listo para distribuir.
- `CarviGym.apk` (optimizado para `android-arm64` y `android-arm`). El móvil descubre el PC automáticamente en la red local y la app de Windows muestra un código QR para descargar e instalar la APK desde `/download/android`.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1
```

Los requisitos de la máquina de compilación y la firma Android están en [docs/DISTRIBUCION.md](docs/DISTRIBUCION.md).

### Notas de Firewall en Windows (conexión desde el móvil en LAN)

Para que los teléfonos de la misma Wi-Fi descubran el PC y se conecten al servidor integrado de Windows, el Firewall de Windows debe permitir tráfico entrante en dos puertos de red privada:

- **TCP 8080**: API REST, WebSocket STOMP (`/ws`) y descarga de la APK (`/download/android`).
- **UDP 8089**: descubrimiento automático en red local (`CARVIGYM?`).

Si el móvil no detecta el PC o no carga el QR, abre una consola PowerShell como administrador y ejecuta:

```powershell
New-NetFirewallRule -DisplayName "CarviGym API (TCP 8080)" -Direction Inbound -Protocol TCP -LocalPort 8080 -Profile Private -Action Allow
New-NetFirewallRule -DisplayName "CarviGym LAN Discovery (UDP 8089)" -Direction Inbound -Protocol UDP -LocalPort 8089 -Profile Private -Action Allow
```

## Coach IA (gratis)

1. Crea una API key gratuita en [console.groq.com/keys](https://console.groq.com/keys) (sin tarjeta).
2. Abre CarviGym en el PC del servidor, entra en **Coach IA**, pega la clave y pulsa **Activar coach**.

También se puede configurar mediante la variable de entorno `GROQ_API_KEY` o en el archivo `~/.carvigym/coach-api-key.txt`. Con Docker, añade `GROQ_API_KEY=tu_clave` en el archivo `.env` junto a `docker-compose.yml` y ejecuta `docker compose up -d` de nuevo. Para usar otro proveedor compatible con OpenAI, ajusta `carvigym.coach.base-url` y `carvigym.coach.model`.

## Tests y Análisis Estático

Requiere **Java 21** (`JAVA_HOME`) y **Flutter 3**:

```bash
# Desde la raíz del repositorio — Backend (Spring Boot / JUnit)
(cd backend && ./mvnw -B test)

# Desde la raíz del repositorio — Frontend (análisis estático estricto + suite completa de tests)
(cd frontend && flutter analyze --no-pub --fatal-infos --fatal-warnings && flutter test --no-pub -j 1)
```

En Windows (PowerShell, desde la raíz del repositorio):

```powershell
Push-Location backend; .\mvnw.cmd -B test; Pop-Location
Push-Location frontend; flutter analyze --no-pub --fatal-infos --fatal-warnings; flutter test --no-pub -j 1; Pop-Location
```

La integración continua (`.github/workflows/tests.yml`) ejecuta además:

- Validación de migraciones Flyway `postgresql/` + Hibernate `ddl-auto: validate` contra **PostgreSQL 16** con smoke test de API en vivo.
- Compilación de producción Web (`flutter build web --release`) para prevenir regresiones de imports condicionales (`dart:io` / stubs).

## Estructura

```text
backend/    API Spring Boot 3.2 (auth, workouts, programs, ranking, progress, stats, boss, wellness, organization B2B, coaching CRM, coach IA, social, chat...)
frontend/   App Flutter 3 (motor anatómico y animaciones 3D, Spotter IA, B2B Clubs OS, Windows, Android y Web)
scripts/    Script de empaquetado de release para Windows y Android
```

## Documentación

- [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [PRIVACY.md](PRIVACY.md) (borrador) · [TERMS.md](TERMS.md) (borrador)
- [docs/RELEASE_CHECKLIST.md](docs/RELEASE_CHECKLIST.md): checklist ejecutable de release candidate con evidencia.
- [REVISION_FINAL.md](REVISION_FINAL.md): revisión final de la entrega v4.0.

## Licencia

[MIT](LICENSE) © 2026 Carlos Vidal Marín.

Las fotos de ejercicios proceden de [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (dominio público, Unlicense); ver `frontend/assets/exercises/LICENSE.txt`. La tipografía Poppins se distribuye bajo la SIL Open Font License.

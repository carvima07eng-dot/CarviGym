# CarviGym v3.0

Plataforma integral de entrenamiento de fuerza, anatomía 3D interactiva, coaching inteligente y gestión B2B de gimnasios y bienestar corporativo. Convierte cada sesión en un videojuego con rangos por músculo en un motor anatómico 3D esculpido, planificación de mesociclos con IA, raids semanales, Spotter IA con cámara y voz manos libres, y un sistema operativo completo para clubes, entrenadores personales y empresas. Proyecto de fin de grado de 2º DAM.

Funciona en **Windows** (app de escritorio nativa con servidor Spring Boot y Java integrados), **Android** y **Web**. Basta con abrir CarviGym en el PC para que los móviles de la misma red Wi-Fi lo descubran automáticamente.

## Funcionalidades (v3.0)

### Motor 3D, Entrenamiento, IA y Rendimiento
- **3D Sculpted Anatomical & Animated Exercise Engine**: visor anatómico 3D esculpido a 60 fps en Flutter puro (órbita 360°, zoom, selección de músculos en espacio de pantalla, modo Rayos X, mapas de rangos/recuperación/objetivos) y demostraciones 3D animadas de ejercicios integradas en el Estudio Anatómico 3D, catálogo técnico y guía PiP del Spotter IA.
- **AI Mesocycle Periodization Planner**: generador y seguimiento de programas y mesociclos periodizados (acumulación, intensificación y descarga) con progresión semanal y lanzamiento directo a sesión activa.
- **Entreno guiado de precisión**: sobrecarga progresiva autorregulada según *readiness* y escudo de descarga, **calculadora piramidal de calentamiento**, calculadora de discos, temporizador de descanso con motor de audio y háptica silenciable, Ghost Mode, sustitución instantánea (*Máquina Ocupada*), detección de récords personales (1RM) y entrenos en directo para amigos.
- **Spotter IA Camera + Hands-Free Voice**: análisis postural en tiempo real con cámara y ML Kit Pose Detection, conteo de repeticiones, velocidad concéntrica (VBT), RIR, guía técnica 3D en PiP y control bidireccional por voz manos libres (STT/TTS).
- **Body Measurements & L/R Symmetry**: registro de medidas corporales, evolución de composición, galería de progreso y análisis automático de simetría izquierda/derecha (L/R).
- **16-Week Consistency Heatmap & Big-6 Strength Standards**: mapa de consistencia de 16 semanas con filtro interactivo de historial por fecha y estándares de fuerza en los 6 grandes levantamientos calibrados por peso corporal.
- **Daily Wellness, Biomechanics & Deload Shield**: check-in diario de sueño, energía, estrés, agua y proteína, ratios empuje/tirón y tren superior/inferior, fatiga por grupo muscular y escudo automático de descarga (*deload*).
- **Catálogo técnico & Coach IA**: 68 ejercicios con fotos reales, demostración 3D e historial de progresión de 1RM, más chat conversacional con Coach IA conectado a tus entrenos, récords, recuperación y bienestar.

### Gamificación y Social
- **Weekly Boss Fight**: raid cooperativo semanal en tiempo real (WebSocket STOMP) donde cada serie inflige daño al jefe de la semana, con críticos por récords personales y bonus ×1,25 por técnica verificada.
- **Rangos por músculo & 3D Athlete Card**: rangos de Bronce a Élite sobre el maniquí 3D interactivo, puntuación de simetría y tarjeta holográfica 3D del atleta.
- **XP, niveles y ligas semanales**: ascensos y descensos semanales, retos comunitarios e insignias.
- **CarviGym Wrapped**: resumen mensual en historias animadas (volumen, ejercicio estrella, mapa 3D, récords y perfil del mes) listo para compartir en el feed.
- **Social y chat en tiempo real**: feed, comentarios, comparativa 3D entre atletas, seguidores, amigos y mensajería instantánea sobre WebSocket STOMP con reconexión resiliente.

### B2B Clubs OS, Coaching CRM 360° & Corporate HR Wellness
- **White-Label Branding**: personalización de colores, logotipo y lema del club con contraste WCAG automático en toda la interfaz.
- **Kiosk QR & TV Wallboard en Directo**: terminal de recepción con lectura de Pase QR, control de aforo en tiempo real y protección *anti-passback*, más modo TV Wallboard 16:9 en directo sobre STOMP (sin exponer datos financieros ni PII).
- **Coaching CRM 360°**: dossier integral de cada atleta (adherencia, carga, bienestar, objetivos editables y notas privadas), alertas tempranas de riesgo de abandono (*churn*), envío directo de mensajes de rescate al chat y asignación de rutinas.
- **Corporate HR Wellness (k-anonymity)**: panel de bienestar corporativo, participación y retos por departamentos con protección de privacidad *k-anonymity* para evitar la re-identificación de empleados en equipos pequeños.
- **Recurring Classes, Attendance Roster & Printable A4 QR Poster**: programación de clases dirigidas recurrentes con promoción automática de lista de espera, lista de asistencia en sala, exportación de informes ejecutivos (HTML/CSV) y generador de póster A4 imprimible con código QR de incorporación al club.

## Tecnologías

| Parte | Stack |
|---|---|
| App | Flutter 3 (`3.0.0+6`) · Riverpod · GoRouter · Dio · Motor 3D CustomPainter · fl_chart · flutter_animate · ML Kit Pose Detection · TTS/STT · STOMP WebSocket |
| Servidor | Spring Boot 3.2 (`carvigym-api` `3.0.0`, Java 21) · Spring Security + JWT · JPA/Hibernate · Flyway · WebSocket STOMP · OpenAPI/Swagger |
| Base de datos | PostgreSQL 16 (Docker / producción) o H2 en archivo (app de escritorio Windows) |
| IA | Cualquier API compatible con OpenAI; por defecto Groq (gratis) con `openai/gpt-oss-120b` |

## Puesta en marcha

### Con Docker (PostgreSQL 16 + servidor)

```bash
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

En Windows, `scripts/build-release.ps1` compila `carvigym-api-3.0.0.jar`, la app nativa de Windows y la APK de Android, generando en `dist/`:

- `CarviGym-Windows/CarviGym.exe`, con ventana nativa oscura, servidor Spring Boot integrado (`carvigym-server.jar`), runtime Java 21 recortado (con soporte de locales `en`/`es`) y DLLs de VC++ Runtime incluidos.
- `CarviGym-Windows.zip`, listo para distribuir.
- `CarviGym.apk` (optimizado para `android-arm64` y `android-arm`). El móvil descubre el PC automáticamente en la red local y la app de Windows muestra un código QR para descargar e instalar la APK desde `/download/android`.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1
```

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

Las fotos de ejercicios proceden de [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (dominio público, Unlicense).

# CarviGym v2.0

Plataforma integral de entrenamiento de fuerza, coaching inteligente y gestión B2B de gimnasios y bienestar corporativo. Convierte el entrenamiento en un videojuego con rangos por músculo, raids semanales, biomecánica, Spotter IA con cámara y voz manos libres, y un panel completo para clubes y entrenadores personales. Proyecto de fin de grado de 2º DAM.

Funciona en **Windows** (app de escritorio nativa con servidor Spring Boot y Java integrados), **Android** y **Web**. Basta con abrir CarviGym en el PC para que los móviles de la misma red Wi-Fi lo descubran automáticamente.

## Funcionalidades (v2.0)

### Entrenamiento, IA y Rendimiento
- **Entreno guiado**: registro de series con sugerencia automática de sobrecarga progresiva, calculadora de discos, temporizador de descanso, detección de récords personales (1RM) y entrenos en directo para amigos.
- **Spotter IA Camera + Hands-Free Voice**: análisis postural en tiempo real con cámara y ML Kit Pose Detection, conteo de repeticiones, velocidad concéntrica, detección de fallos técnicos y comunicación bidireccional por voz manos libres (STT/TTS).
- **Daily Wellness & Readiness**: check-in diario de sueño, energía, estrés y fatiga muscular para calcular tu índice de preparación (*readiness*) antes de entrenar.
- **Biomechanics & Deload Shield**: análisis de equilibrio muscular (ratios empuje/tirón y tren superior/inferior), fatiga por grupo muscular, entreno recomendado del día y escudo automático de descarga (*deload*).
- **Catálogo con fotos reales de técnica**: 68 ejercicios con claves de ejecución e historial gráfico de progresión de 1RM.
- **Coach IA**: chat conversacional con historial que conoce tus entrenos, récords, recuperación y bienestar para diseñar rutinas a medida.

### Gamificación y Social
- **Weekly Boss Fight**: raid cooperativo semanal en tiempo real (WebSocket STOMP) donde cada entreno daña al jefe de la semana, con críticos por récords personales y bonus ×1.25 por técnica verificada.
- **Rangos por músculo & 3D Athlete Card**: rangos de Bronce a Élite en un mapa corporal con puntuación de simetría y tarjeta holográfica 3D interactiva del atleta.
- **XP, niveles y ligas semanales**: ascensos y descensos semanales al estilo Duolingo, retos e insignias.
- **CarviGym Wrapped**: tu resumen mensual en historias animadas (volumen, ejercicio estrella, récords y perfil del mes) listo para compartir en el feed.
- **Social y chat en tiempo real**: feed, comentarios, seguidores, amigos y mensajería instantánea sobre WebSocket STOMP con reconexión resiliente.

### B2B Clubs OS, Enterprise Wellness & Personal Trainer CRM
- **B2B Clubs OS & Enterprise Wellness**: gestión de gimnasios, boutiques y programas de bienestar corporativo con acceso por pase QR, control de aforo, reserva de clases con promoción automática de lista de espera, anuncios del club y métricas ejecutivas.
- **Personal Trainer CRM**: seguimiento de socios, alertas tempranas de riesgo de abandono (*churn*), envío directo de mensajes de rescate al chat, asignación de rutinas personalizadas y exportación de informes ejecutivos (HTML/CSV).

## Tecnologías

| Parte | Stack |
|---|---|
| App | Flutter 3 · Riverpod · GoRouter · Dio · fl_chart · flutter_animate · ML Kit Pose Detection · TTS/STT · STOMP WebSocket |
| Servidor | Spring Boot 3.2 (Java 21) · Spring Security + JWT · JPA/Hibernate · Flyway · WebSocket STOMP |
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

En Windows, `scripts/build-release.ps1` genera en `dist/`:

- `CarviGym-Windows/CarviGym.exe`, con ventana nativa oscura, servidor Spring Boot, runtime Java recortado (con soporte de locales `en`/`es`) y DLLs de VC++ Runtime incluidos.
- `CarviGym-Windows.zip`, listo para distribuir.
- `CarviGym.apk` (optimizado para `android-arm64` y `android-arm`). El móvil descubre el PC automáticamente en la red local y la app de Windows muestra un código QR para descargar e instalar la APK desde `/download/android`.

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

```bash
cd backend && ./mvnw test
cd frontend && flutter analyze && flutter test
```

La integración continua (`.github/workflows/tests.yml`) ejecuta además:
- Validación de migraciones Flyway `postgresql/` + Hibernate `ddl-auto: validate` contra **PostgreSQL 16**.
- Compilación de producción Web (`flutter build web --release`) para prevenir regresiones de imports condicionales (`dart:io` / stubs).

## Estructura

```
backend/    API Spring Boot (auth, workouts, ranking, progress, stats, boss, wellness, organization B2B, coach, social, chat...)
frontend/   App Flutter (Windows, Android y Web)
scripts/    Script de empaquetado de release para Windows y Android
```

Las fotos de ejercicios proceden de [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (dominio público, Unlicense).

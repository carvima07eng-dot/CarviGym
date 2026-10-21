# CarviGym

Aplicación de entrenamiento de fuerza que convierte el gimnasio en un videojuego: rangos por músculo, ligas semanales, recuperación muscular, resumen mensual en historias y un coach con IA. Proyecto de fin de grado de 2º DAM.

Funciona en **Android**, **Windows** y **web**. Un servidor Spring Boot guarda los datos y la app del PC lo trae incorporado, así que basta con abrirla para usarla también desde el móvil en la misma Wi-Fi.

## Funcionalidades

- **Entreno guiado**: registro de series con sugerencia de sobrecarga progresiva, temporizador de descanso, detección de récords personales y entrenos en directo para los amigos.
- **Fotos reales de técnica** de los 68 ejercicios, con claves de ejecución y la progresión de tu 1RM.
- **Rangos por músculo** (Bronce → Élite) en un mapa corporal, con puntuación de simetría.
- **XP, niveles y ligas semanales** al estilo Duolingo: los primeros de cada liga suben y quien no entrena baja.
- **Recuperación muscular**: fatiga por músculo según lo entrenado en los últimos días y un entreno recomendado para hoy que se empieza con un toque.
- **CarviGym Wrapped**: tu mes en historias animadas (volumen, ejercicio estrella, récords y tu perfil del mes), para compartir en el feed.
- **Coach IA**: chat que conoce tus entrenos, récords y recuperación, y que diseña rutinas a medida.
- **Social**: feed, comentarios, seguidores, amigos, chat en tiempo real, retos e insignias.

## Tecnologías

| Parte | Stack |
|---|---|
| App | Flutter 3 · Riverpod · GoRouter · Dio · fl_chart · flutter_animate |
| Servidor | Spring Boot 3.2 (Java 21) · Spring Security + JWT · JPA/Hibernate · Flyway · WebSocket STOMP |
| Base de datos | PostgreSQL (Docker) o H2 en archivo (app de escritorio) |
| IA | Cualquier API compatible con OpenAI; por defecto Groq (gratis) con `openai/gpt-oss-120b` |

## Puesta en marcha

### Con Docker (PostgreSQL + servidor)

```bash
docker compose up -d
```

El API queda en `http://localhost:8080` y la documentación Swagger en `http://localhost:8080/swagger-ui.html`.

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

### App de escritorio y APK

En Windows, `scripts/build-release.ps1` genera en `dist/`:

- `CarviGym-Windows/CarviGym.exe`, con el servidor y un Java mínimo incluidos.
- `CarviGym.apk`. El móvil encuentra el PC solo en la red local y la app del PC muestra un QR para instalarla.

## Coach IA (gratis)

1. Crea una API key gratuita en [console.groq.com/keys](https://console.groq.com/keys) (sin tarjeta).
2. Abre CarviGym en el PC del servidor, entra en **Coach IA**, pega la clave y pulsa **Activar coach**.

También se puede dar con la variable de entorno `GROQ_API_KEY` o en el archivo `~/.carvigym/coach-api-key.txt`. Con Docker, el botón no sirve porque el servidor no ve la petición como hecha desde el propio PC: pon `GROQ_API_KEY=tu_clave` en el archivo `.env`, junto a `docker-compose.yml`, y ejecuta `docker compose up -d` otra vez. Para usar otro proveedor compatible, cambia `carvigym.coach.base-url` y `carvigym.coach.model`.

## Tests

```bash
cd backend && ./mvnw test
cd frontend && flutter test
```

## Estructura

```
backend/    API Spring Boot (auth, workouts, ranking, progress, stats, coach, social, chat...)
frontend/   App Flutter (Android, Windows y web)
scripts/    Script de empaquetado para Windows y Android
```

Las fotos de ejercicios proceden de [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (dominio público, Unlicense).

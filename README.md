# CarviGym v4.0

**English** | [Español](README.es.md)

[![Tests](https://github.com/carvima07eng-dot/CarviGym/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/carvima07eng-dot/CarviGym/actions/workflows/tests.yml)
[![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![Windows | Android | Web](https://img.shields.io/badge/platform-Windows%20%7C%20Android%20%7C%20Web-0A7AFF)

An all-in-one strength-training platform: interactive 3D anatomy, intelligent coaching and a B2B operating system for gyms, personal trainers and corporate wellness. It turns every session into an elite experience with per-muscle ranks on a sculpted 3D anatomical engine, AI mesocycle planning, weekly raids, an AI Spotter with camera and hands-free voice, production-grade security and full GDPR compliance.

It runs on **Windows** (a native desktop app with an embedded Spring Boot server and Java 21), **Android** and **Web**. Just open CarviGym on the PC and phones on the same Wi-Fi network discover it automatically with cryptographic instance verification (`instanceId`).

## Features (v4.0)

### 3D engine v4.0, training science, AI and performance

- **3D Anatomical & Animated Exercise Engine v4.0**: sculpted 3D anatomy viewer at 60 fps in pure Flutter with **27 animated 3D exercises** and 4 modular equipment systems (benches, dumbbells, dynamic cable stacks with a live weight-stack column, parallel bars), **3 parametric morphologies** (*Athlete · Hypertrophy · Fitness*), **interactive 3D floating pins**, an inner skeleton in **X-ray mode** with live joint-torque rings, biomechanical depth planes and a `3·1·1·0` tempo clock.
- **Workout Science Pro (V12)**: set types (*Warmup `W` · Dropset `D` · Failure `F`*), decimal RPE (`0.5`), live set editing (*Tap-to-Edit*), **Overload Coach banner**, 3-session comparison history, supersets with a visual rail and auto-advance, stopwatch with presets and auto-start, instant substitution with 3D preview, custom exercise builder + favourites with `ETag`/`304` caching, offline persistence of session drafts and a two-column desktop cockpit.
- **Spotter AI Camera v4.0 + hands-free voice**: 11 cinematic profiles with a professional biomechanical HUD (goniometer arcs on joints, concentric/eccentric tempo pill, velocity-coded bar path with a Rep-1 ghost, left/right symmetry bar, post-set report card), two-way voice control (STT/TTS) and a structural anti-cheat system (`isSimulated`).
- **AI Coach v4.0 (SSE + `LocalAthleteCoach`)**: real-time **SSE streaming** answers with a *Stop* button, a zero-config local brain (`LocalAthleteCoach`) with real context from your mesocycle, Big-6 and body measurements, inline interactive action cards (save routine, generate mesocycle, apply goals), conversation search and rename, Markdown tables and read-aloud.
- **Daily Wellness v4.0, TDEE & Smart Recovery**: one-tap **Meal Presets** + favourites, **TDEE and macro calculator (Mifflin-St Jeor)**, smart muscle recovery countdown (24h/48h/72h) and an automatic deload shield.
- **PR Trophy Room, Heatmap & 3× HD PNG sharing**: personal-record trophy room with **1RM progression sparklines**, 16-week consistency heatmap with a *readiness* score, Big-6 standards and **3× HD PNG** card export (*Athlete Card*, *Wrapped*, *PR Card*).

### Gamification, social and security (GDPR)

- **Production-hardened security**: *refresh token* rotation with reuse detection and family revocation, 15-minute JWT access tokens with `jti` + `tokenVersion` + `/logout-all` + `/change-password`, rate limiting (`RateLimitFilter`), CSP/HSTS/COOP/CORP headers, STOMP 1.2 with close code `4401` on revocation, image sanitisation (`ImageIO`/WebP without EXIF or polyglots), local AES-GCM encryption, Android `FLAG_SECURE`, LAN anti-hijack pin and a complete GDPR portal (`GET /api/users/me/export` and verified deletion `DELETE /api/users/me`).
- **Social Safety & Rich Reactions**: two-way blocking and content reports (`BlockService`), post visibility (`PUBLIC` / `FRIENDS_ONLY`), rich emoji reactions (`🔥 💪 👏 ⚡ ❤️`), 3D comparison, paginated real-time chat with online status and read receipts.
- **Weekly Boss Fight, ranks, leagues and Wrapped**: real-time cooperative weekly raid (warm-up sets excluded), Bronze-to-Elite ranks, weekly leagues, community challenges and badges.

### B2B Enterprise OS v4.0, 360° Coaching CRM & Corporate HR Wellness

- **Digital Waiver / PAR-Q+ & ICE**: versioned digital signatures, 7-point PAR-Q+ questionnaire, emergency contact (ICE), compliance tracking, one-tap medical clearance and audited alert/override at the kiosk.
- **PT Session Packs & 90-Day Analytics**: personal-training pack management, credit consumption/adjustment, deferred vs. recognised revenue forecasting, low-balance alerts (`<= 2`) and a 90-day attendance timeline.
- **Retention Playbooks & "MRR Rescatado (30d)"**: retention engine with one-tap `WIN-XXXXX` offers, batch campaigns, reception redemption and real measurement of rescued MRR vs. at-risk MRR.
- **Immutable Staff Audit Log & Broadcast Announcements v2**: immutable audit log with CSV/JSON export, segmented announcements (`ALL`, `DEPARTMENT`, `COACH_CLIENTS`, `AT_RISK`) with read rates and auto-rotation on a 16:9 **TV Wallboard** over an isolated `/public` channel.
- **White-Label Studio, Kiosk QR & Corporate HR (`k-anonymity`)**: white-label branding with automatic WCAG contrast, live reception terminal (`EN SALA` over `/staff`), HR directory with roles and mathematical *k-anonymity* privacy (`k >= 5`) with complementary suppression.

## Technologies

| Part | Stack |
|---|---|
| App | Flutter 3 (`4.0.0+7`) · Riverpod · GoRouter · Dio · 3D engine v4.0 CustomPainter · fl_chart · flutter_animate · ML Kit Pose Detection · TTS/STT · STOMP 1.2 WebSocket |
| Server | Spring Boot 3.2 (`carvigym-api` `4.0.0`, Java 21) · Spring Security + JWT rotation · JPA/Hibernate (`ddl-auto: validate`) · Flyway (`V1..V12`) · WebSocket STOMP 1.2 · OpenAPI/Swagger |
| Database | PostgreSQL 16 (Docker / production) or H2 in a file with rotating backups (Windows desktop app) |
| AI | Built-in local engine (`LocalAthleteCoach`), no configuration + any OpenAI-compatible API (Groq with `openai/gpt-oss-120b` and SSE streaming by default) |

## Getting started

### With Docker (PostgreSQL 16 + server)

```bash
cp .env.example .env   # set JWT_SECRET and the database passwords
docker compose up -d
```

The API is served at `http://localhost:8080` and the Swagger docs at `http://localhost:8080/swagger-ui.html`.

> To keep sessions alive across restarts in Docker (or before deploying), set `JWT_SECRET` (at least 32 characters, e.g. `openssl rand -base64 48`) in a `.env` file next to `docker-compose.yml`. If left empty, the container generates a temporary key on every start.

### Development without Docker

```bash
cd backend
./mvnw spring-boot:run -Dspring-boot.run.profiles=h2
```

```bash
cd frontend
flutter run
```

The `h2` profile uses an in-memory database; `local` stores it in `~/.carvigym`.

### Desktop app (Windows) and APK (Android)

On Windows, `scripts/build-release.ps1` builds `carvigym-api-4.0.0.jar`, the native Windows app and the Android APK, producing in `dist/`:

- `CarviGym-Windows/CarviGym.exe`, with a native dark window, embedded Spring Boot server (`carvigym-server.jar`), trimmed Java 21 runtime (`en`/`es` locales) and bundled VC++ runtime DLLs.
- `CarviGym-Windows.zip`, ready to distribute.
- `CarviGym.apk` (optimised for `android-arm64` and `android-arm`). The phone discovers the PC automatically on the local network and the Windows app shows a QR code to download and install the APK from `/download/android`.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1
```

See [docs/DISTRIBUCION.md](docs/DISTRIBUCION.md) (Spanish) for the build machine requirements and Android signing.

### Windows Firewall notes (connecting from a phone on the LAN)

For phones on the same Wi-Fi to discover the PC and connect to the embedded Windows server, Windows Firewall must allow inbound traffic on two private-network ports:

- **TCP 8080**: REST API, STOMP WebSocket (`/ws`) and APK download (`/download/android`).
- **UDP 8089**: automatic local-network discovery (`CARVIGYM?`).

If the phone does not detect the PC or the QR code does not load, open a PowerShell console as administrator and run:

```powershell
New-NetFirewallRule -DisplayName "CarviGym API (TCP 8080)" -Direction Inbound -Protocol TCP -LocalPort 8080 -Profile Private -Action Allow
New-NetFirewallRule -DisplayName "CarviGym LAN Discovery (UDP 8089)" -Direction Inbound -Protocol UDP -LocalPort 8089 -Profile Private -Action Allow
```

## AI Coach (free)

1. Create a free API key at [console.groq.com/keys](https://console.groq.com/keys) (no card required).
2. Open CarviGym on the server PC, go to **Coach IA**, paste the key and press **Activar coach**.

It can also be configured through the `GROQ_API_KEY` environment variable or the `~/.carvigym/coach-api-key.txt` file. With Docker, add `GROQ_API_KEY=your_key` to the `.env` file next to `docker-compose.yml` and run `docker compose up -d` again. To use another OpenAI-compatible provider, adjust `carvigym.coach.base-url` and `carvigym.coach.model`.

## Tests and static analysis

Requires **Java 21** (`JAVA_HOME`) and **Flutter 3**:

```bash
# From the repository root — backend (Spring Boot / JUnit)
(cd backend && ./mvnw -B test)

# From the repository root — frontend (strict static analysis + full test suite)
(cd frontend && flutter analyze --no-pub --fatal-infos --fatal-warnings && flutter test --no-pub -j 1)
```

On Windows (PowerShell, from the repository root):

```powershell
Push-Location backend; .\mvnw.cmd -B test; Pop-Location
Push-Location frontend; flutter analyze --no-pub --fatal-infos --fatal-warnings; flutter test --no-pub -j 1; Pop-Location
```

Continuous integration (`.github/workflows/tests.yml`) also runs:

- Flyway `postgresql/` migrations validation + Hibernate `ddl-auto: validate` against **PostgreSQL 16** with a live API smoke test.
- Production Web build (`flutter build web --release`) to catch conditional-import regressions (`dart:io` / stubs).

## Structure

```text
backend/    Spring Boot 3.2 API (auth, workouts, programs, ranking, progress, stats, boss, wellness, B2B organization, coaching CRM, AI coach, social, chat...)
frontend/   Flutter 3 app (anatomical and 3D animation engine, AI Spotter, B2B Clubs OS, Windows, Android and Web)
scripts/    Release packaging scripts for Windows and Android
```

## Documentation

- [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) (Spanish) · [PRIVACY.md](PRIVACY.md) (draft) · [TERMS.md](TERMS.md) (draft)
- [docs/RELEASE_CHECKLIST.md](docs/RELEASE_CHECKLIST.md) (Spanish): executable release-candidate checklist with evidence.
- [REVISION_FINAL.md](REVISION_FINAL.md) (Spanish): final review of the v4.0 delivery.

## License

[MIT](LICENSE) © 2026 Carlos Vidal Marín.

Exercise photos come from [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (public domain, Unlicense); see `frontend/assets/exercises/LICENSE.txt`. The Poppins typeface is distributed under the SIL Open Font License.

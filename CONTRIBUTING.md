# Contributing

Thanks for contributing to CarviGym.

## Before opening a change

- Use a clean branch/worktree for each change.
- Do not commit secrets, signing keys, `.env` files, local databases, uploads, or build outputs.
- Keep changes focused; avoid unrelated refactors in the same PR.

## Local setup

Requirements:

- Java 21 (with `JAVA_HOME` set for backend/packaging)
- Flutter 3.47.7 (stable)
- Docker Desktop (optional, for PostgreSQL flow)
- Visual Studio 2022 C++ desktop workload (Windows packaging)

## Development checks

Backend:

```bash
cd backend
./mvnw -B test
```

Frontend:

```bash
cd frontend
flutter pub get --enforce-lockfile
flutter analyze --no-pub --fatal-infos --fatal-warnings
flutter test --no-pub -j 1
```

## Pull requests

Include:

- problem and root cause
- exact files/areas changed
- risk notes (security/data migration/UX/build)
- commands run and results
- screenshots/video for UI changes

For bug fixes, add or update a regression test when practical.

## Release-sensitive areas

Changes touching auth, uploads, GDPR export/delete, workouts/stats, migrations, packaging, or Docker config require extra verification and must not weaken existing tests.

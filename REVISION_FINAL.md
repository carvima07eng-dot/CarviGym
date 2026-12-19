# CarviGym 4.0 · Revisión para la entrega

13 de diciembre de 2026

> **Estado de resolución (RC, 19 de diciembre de 2026):** los cuatro puntos de «Antes de entregar» y las filas de rendimiento/mantenimiento quedaron atendidos en el commit de RC: `.env.example` + Compose endurecido y documentado; `build-release.ps1` con staging atómico, verificación, hashes y rollback (`RestorePrevious`) más `scripts/test-release.ps1`; `ProgressionData.workoutId` y `ghostTarget` agrupados por sesión (con test de medianoche/día); exportación RGPD ampliada con todos los campos V12 y validación de borrado; historial por lotes con reintento y consulta acotada por sesiones; `pubspec.lock` versionado + Flutter fijado en CI; pantallas B2B/coach/3D divididas en `part` files; CI con builds nativos y job PostgreSQL 16 con Flyway/Hibernate/smoke. La evidencia vigente está en `docs/RELEASE_CHECKLIST.md` y en los workflows de GitHub Actions.

## Alcance y resultados

Revisión de la estructura del repositorio, lectura dirigida de flujos de entrenamiento, estadísticas, exportación, configuración, migraciones, CI y empaquetado. Los resultados corresponden al entorno local con dependencias ya instaladas.

- Maven con Java 21 · 136 pruebas superadas, ninguna omitida.
- Flutter · 696 pruebas superadas con `flutter test --no-pub -j 1`. Análisis con `--fatal-infos --fatal-warnings` sin incidencias.
- Compose · validación de configuración con y sin JWT_SECRET. Motor Docker inactivo, sin ejecución local de PostgreSQL 16.
- Los hallazgos de Ghost, exportación y empaquetado provienen de la lectura del código. No se recompilaron los paquetes de distribución ni se probaron dispositivos físicos. El informe no certifica seguridad, cumplimiento normativo ni rendimiento.

## Antes de entregar

1. **Arranque desde una copia limpia.** Reproduje el fallo de `docker compose config --quiet` sin JWT_SECRET. Al suministrar un valor temporal válido la configuración se valida. El [README](README.md#L40) indica que la clave es opcional, pero [Compose](docker-compose.yml#L49) exige un valor antes de crear contenedores. Documentar la creación de .env antes de arrancar y proporcionar .env.example sin claves reales. El perfil predeterminado de Compose es prod y [desactiva Swagger](backend/src/main/resources/application-prod.yml#L12). Usar /api/health para comprobar el arranque y reservar Swagger para desarrollo. Para el coach en Docker, indicar GROQ_API_KEY. La escritura desde la interfaz está desactivada en prod.

2. **Conservar la última entrega válida.** [build-release.ps1](scripts/build-release.ps1#L80) borra dist antes de compilar Windows y Android. Si falla la firma, se pierde el paquete anterior y sus símbolos. Construir en una carpeta temporal, verificar JAR, APK, ejecutable y símbolos y solo entonces sustituir la distribución, conservando una copia anterior. Ensayar el fallo de compilación en una copia desechable y comprobar que el paquete anterior conserva su hash. Documentar android/key.properties y el almacén de firma que exige [Gradle](frontend/android/app/build.gradle.kts#L116). Mantenerlos fuera del repositorio.

3. **Récord de Ghost por entrenamiento.** [ghostTarget](frontend/lib/providers/workout_provider.dart#L302) usa el día de cada serie como identificador de sesión. [StatsService](backend/src/main/java/com/carvigym/api/stats/service/StatsService.java#L59) devuelve la hora de la serie sin workoutId. Dos sesiones del mismo ejercicio de 500 y 600 kg en un día generan un objetivo de 1.100 kg cuando debería ser 600. Una sesión que cruza medianoche se divide. El historial por sesiones solo se usa como alternativa si la progresión no proporciona un resultado. Calcular el máximo agrupado por workoutId en servidor, excluyendo calentamientos. Añadir ambos casos a [innovation_test.dart](frontend/test/innovation_test.dart#L138) y comprobar que un récord anterior a las tres últimas sesiones sigue disponible.

4. **Exportación incompleta.** [exportWorkouts](backend/src/main/java/com/carvigym/api/user/service/UserGdprService.java#L429) omite setType, supersetGroup y notes incorporados en [V12](backend/src/main/resources/db/migration/postgresql/V12__workout_science_pro.sql#L6). También faltan la puntuación técnica, verificación, velocidad y comentarios que contiene WorkoutSetDTO. La consulta de rutinas tampoco incluye el grupo de superserie. Ampliar SELECT y claves de salida conjuntamente. Crear una serie de calentamiento y una efectiva con RPE 8,5, grupo y nota, exportar y comparar campo a campo en H2 y PostgreSQL. Evitar afirmar cumplimiento legal completo basándose en la existencia de dos endpoints.

## Rendimiento y mantenimiento

| Prioridad | Evidencia | Cambio y comprobación |
|---|---|---|
| Alta | [Flutter](frontend/lib/providers/workout_provider.dart#L791) solicita toda la progresión por cada ejercicio distinto en paralelo. A los tres segundos un error se transforma en lista vacía. | Incluir marcas y última sesión en la consulta agrupada. Diferenciar historial vacío de fallo de conexión y permitir reintentar. Medir peticiones con una rutina de diez ejercicios. |
| Alta | [La consulta](backend/src/main/java/com/carvigym/api/workout/repository/WorkoutSetRepository.java#L24) recupera todas las series finalizadas. [El servicio](backend/src/main/java/com/carvigym/api/workout/service/WorkoutService.java#L464) aplica el límite después de cargarlas. | Seleccionar primero los últimos N entrenamientos por ejercicio y después sus series completas. Probar empates de fecha y medir filas leídas con varios años de historial. |
| Media | [.gitignore](.gitignore#L31) excluye pubspec.lock y [CI](.github/workflows/tests.yml) sigue el canal stable. | Versionar el archivo de bloqueo de la aplicación, fijar la versión de Flutter probada y verificar desde un clon limpio. |
| Media | La pantalla B2B supera 400 KB de código fuente y OrganizationService supera 150 KB. | Extraer una función cada vez, empezando por reservas o asistencia. Cubrir permisos, cupos y cancelaciones antes de mover lógica. |
| Media | CI comprueba Web y la API. Windows y Android son entregables del script local. | Añadir compilaciones de comprobación en CI y una prueba manual de instalación en un equipo limpio. Mantener la firma de distribución separada. |

## Implementaciones que aportan valor a la defensa

- **Modo demostración reproducible.** Preparar datos ficticios en un perfil aislado con dos sesiones el mismo día, una rutina con superserie y un récord anterior. Permitir reiniciar solo los datos de demostración. Mostrar cómo se calcula el volumen y por qué se excluye el calentamiento.
- **Recuperación ante cortes.** Simular que la respuesta se pierde después de guardar una serie. Comprobar si aparece duplicada al reintentar. Si ocurre, asignar un identificador de operación persistente, deduplicar en servidor y mostrar el estado de sincronización.
- **Evidencia de rendimiento 3D.** Medir en modo profile en un móvil real, registrar dispositivo, escena, duración y percentil 95 del tiempo por fotograma. Sustituir la promesa general de 60 fps por resultados reproducibles.

## Ensayo final

Desde una copia limpia, arrancar el perfil elegido, registrar un usuario ficticio, crear una rutina, editar y borrar una serie, finalizar, comprobar volumen e historial, exportar datos y volver a entrar. Probar además una desconexión, cámara denegada y coach sin clave. Llevar un paquete ya verificado y una grabación breve como respaldo.

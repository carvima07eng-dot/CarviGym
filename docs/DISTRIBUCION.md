# Distribución de CarviGym

## Preparar el equipo de compilación

Usa Windows x64, Flutter 3.47.7, JDK 21 con `jlink`, el SDK de Android y Visual Studio 2022 con desarrollo de escritorio de C++. Habilita el modo de desarrollador de Windows para los enlaces simbólicos de Flutter. Ejecuta `flutter doctor -v` para comprobar los componentes.

Guarda el almacén de firma de Android fuera del repositorio. Antes de compilar, crea `frontend/android/key.properties` con los datos del almacén, por ejemplo con esta estructura y valores propios.

```properties
storeFile=C:/ruta/privada/carvigym.jks
keyAlias=alias_de_la_clave
storePassword=contraseña_del_almacen
keyPassword=contraseña_de_la_clave
```

Protege la clave y conserva una copia privada para futuras actualizaciones. El repositorio ignora este archivo. Cada actualización de Android requiere la misma firma y un código de versión superior al anterior. Ajusta el número que sigue a `+` en `frontend/pubspec.yaml` antes de distribuir una nueva versión.

## Construir y recuperar la entrega

Desde la raíz del proyecto, con CarviGym cerrado, ejecuta en PowerShell lo siguiente. El script exige que las dependencias coincidan con `pubspec.lock`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-release.ps1
```

El script detecta la dirección IPv4 privada del servidor local para la APK (incluye rangos `10.x`, `172.16-31.x` y `192.168.x`; excluye loopback, link-local, CGNAT y el bridge por defecto de Docker `172.17.x`). Se puede especificar manualmente mediante `-ApiHost 192.168.1.50:8080`. La opción `-SkipWindowsBuild` reutiliza los binarios previos de Windows y `-SkipTests` omite las pruebas Maven. Evita ambas opciones en la entrega final.

El empaquetado usa una carpeta temporal junto a `dist`. Comprueba los archivos principales de Windows, la JVM, el servidor, la igualdad de las dos copias de la APK, los tamaños de las entradas del ZIP, las sumas SHA-256 de la aplicación y los símbolos de ambas arquitecturas. Tras validarlos, mueve la distribución actual a `.dist-history` y activa la nueva. Si falla la activación, intenta volver a colocar la anterior. Cada copia conserva sus propios símbolos de Dart y el mapa de R8 en `debug-symbols/android`. Mantén estos símbolos en privado.

Para recuperar el paquete completo más reciente del historial, sin recompilar, ejecuta desde la raíz del proyecto lo siguiente.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-release.ps1 -RestorePrevious
```

El historial se conserva hasta que lo gestiones manualmente. Comprueba el espacio disponible. Cada carpeta fechada de `.dist-history` tiene un archivo `.sha256` adyacente que permite verificar la copia al restaurarla, incluso para las distribuciones anteriores al instalador. Conserva ambos juntos. En caso de interrupción entre movimientos, comprueba el historial antes de recompilar.

## Instalar y actualizar en Windows

Distribuye `dist/CarviGym-Windows.zip` y, si se necesita por separado, `dist/CarviGym.apk`. Extrae el ZIP en una carpeta nueva. Las sumas detectan copias incompletas o alteraciones accidentales. Verifica la procedencia del ZIP antes de ejecutar sus scripts.

Cierra la aplicación y abre PowerShell dentro de la carpeta extraída `CarviGym-Windows`. Para instalar o actualizar, ejecuta el siguiente comando.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-CarviGym.ps1
```

El instalador verifica la copia, guarda la instalación previa en `%LOCALAPPDATA%\Programs\.CarviGym-history`, activa la nueva en `%LOCALAPPDATA%\Programs\CarviGym` y crea un acceso directo en el menú Inicio. La opción `-NoShortcut` omite el acceso directo. También se puede ejecutar directamente el archivo `CarviGym.exe` de la carpeta extraída.

Para volver a la versión instalada anterior, cierra CarviGym y ejecuta desde la misma carpeta extraída lo siguiente.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-CarviGym.ps1 -RestorePrevious
```

La restauración cambia los binarios y conserva los datos de `%USERPROFILE%\.carvigym`. Haz una copia de ese directorio con la aplicación cerrada antes de actualizar. Si una versión nueva migra la base de datos, la versión anterior puede necesitar una copia de datos compatible.

## Comprobaciones automáticas

`powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test-release.ps1` simula dos versiones en una carpeta temporal. Verifica instalación, rechazo de un paquete sin mapa R8 y de un ejecutable alterado, actualización y recuperación tanto de la aplicación como de sus símbolos. Usa archivos ficticios y omite el acceso directo.

El [flujo de compilaciones nativas](../.github/workflows/native-builds.yml) comprueba Windows y Android por separado. Utiliza Flutter 3.47.7 y el bloqueo de dependencias del repositorio. La APK de CI usa una firma temporal de depuración y se descarta al terminar. La distribución final se firma localmente.

# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**Mapa de la documentación:** `README.md` = qué es la app y cómo compilarla (para
personas); **este fichero** = decisiones de diseño y trampas de cada feature (la
referencia de fondo); `AGENTS.md` = arranque rápido, reglas de trabajo y pendientes
para cualquier agente de IA (Codex, Claude Code…) que retome el proyecto. Si cambias
el comportamiento de una feature, actualiza aquí su sección **en el mismo commit**.

## Project overview

Flutter personal finance app targeting Android. Uses Isar (community fork) as local DB, Riverpod for state/DI, and go_router for navigation.

## First-time setup

The `android/` platform folder **is versioned** (manifest, `build.gradle.kts`, all
Kotlin, resources — `git ls-files android/`); only `android/key.properties`,
`**/*.keystore`, `android/app/google-services.json`, `android/.gradle/` and
`android/local.properties` are git-ignored. All `*.g.dart` files are **not
versioned** and must be generated locally:

```bash
# 1. Install dependencies
flutter pub get

# 2. Generate Isar model code (*.g.dart)
dart run build_runner build --delete-conflicting-outputs
```

> **Application id is `com.example.finanzas`** (`android/app/build.gradle.kts`
> `namespace`/`applicationId`, and the Kotlin package). An earlier version of
> this doc said to regenerate `android/` with `flutter create . --org
> com.hectorruz` — **do not**: `android/` is committed, and regenerating it would
> flip the package id and break anything pinned to it (e.g. the Google Drive
> OAuth client, which is registered against `com.example.finanzas` + SHA-1).

`build.gradle.kts` config worth knowing (already set — no manual edit needed):
- `minSdk = flutter.minSdkVersion` (Flutter ≥ 3.24 → 24; satisfies ML Kit,
  dynamic color and `google_sign_in` 7.x, all of which want 21+).
- Core library desugaring (required by `flutter_local_notifications`, or the
  release build fails at `checkReleaseAarMetadata`):
  ```kotlin
  compileOptions {
      isCoreLibraryDesugaringEnabled = true
  }
  dependencies {
      coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
  }
  ```

And `android/app/src/main/AndroidManifest.xml`:
- Add `CAMERA` permission and `android.hardware.camera` feature (optional)
- Add `com.google.mlkit.vision.DEPENDENCIES` meta-data with value `ocr`
- Add `USE_BIOMETRIC` permission (required by `local_auth` for the app lock)
- Register `QuickAddActivity` with `android:theme="@style/QuickAddTheme"`, `excludeFromRecents`, `taskAffinity=""`, `launchMode="singleInstance"` (the quick-add popup)
- Add `INTERNET` and `ACCESS_NETWORK_STATE` permissions (required by the LAN sync server/client — the *release* manifest by default only has `INTERNET` in `debug`/`profile`, so add it to `main`). Without `INTERNET` the sync server silently fails in release builds.
- Add `POST_NOTIFICATIONS` and `RECEIVE_BOOT_COMPLETED` permissions and register the `flutter_local_notifications` boot receiver (`ScheduledNotificationBootReceiver` + `ScheduledNotificationReceiver`) so recurring-charge reminders survive a reboot. The app uses **inexact** scheduling, so `SCHEDULE_EXACT_ALARM` is NOT needed.
- Add `WRITE_EXTERNAL_STORAGE` with `android:maxSdkVersion="29"` (required by `gal` to copy receipt photos into a gallery album on Android ≤ 9; API 30+ writes via MediaStore without any permission).
- Declare the payment-notification reader `PaymentNotificationListenerService` with `android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE"` and an `intent-filter` for `android.service.notification.NotificationListenerService` (`exported="true"`; the bind permission is held by the system, so no `uses-permission` is needed). The user grants access from the system "notification access" screen. See "Lectura de notificaciones de pago (fase 7)".
- Register `WearDataLayerService` for `/finanzas/wear/v1/commands/*` and
  `/finanzas/wear/v1/request-sync`. It persists commands before starting the
  `wearBridgeMain` headless engine; removing the service or changing those paths
  makes offline watch movements stop arriving.
- Add `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_DATA_SYNC` permissions and declare the `flutter_foreground_task` service (**do not rename it**) so the sync server can stay alive in the background. Include `android:stopWithTask="true"` so that swiping the app out of recents stops the service **and removes its persistent notification** (otherwise the notification is orphaned once the `HttpServer` — which lives in the main isolate — dies with the process). `stopWithTask` only fires on task removal, so the keep-alive still works for screen-off / background:
  ```xml
  <service
      android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
      android:foregroundServiceType="dataSync"
      android:stopWithTask="true"
      android:exported="false" />
  ```
- Set `android:allowBackup="false"` + `android:fullBackupContent="false"` on `<application>`. Without this, Android Auto Backup silently uploads the Isar DB — which holds the sync tokens and the Nextcloud app password used by cloud backups — to the *user's* Google Drive, unprompted. The cloud-backup feature is the deliberate, consented way to get data off the device. See "Copias de seguridad en la nube (fase 8)".

For the app lock (`local_auth`), `MainActivity` must extend `FlutterFragmentActivity` (not `FlutterActivity`); otherwise the biometric prompt crashes.

For the quick-add popup (Quick Settings tile), `res/values/styles.xml` (and `values-night`) need a translucent `QuickAddTheme` (`Theme.Translucent.NoTitleBar`, `windowIsTranslucent=true`, transparent `windowBackground`). `QuickAddActivity` extends `FlutterActivity`, overrides `getDartEntrypointFunctionName()` → `"quickAddMain"` and `getBackgroundMode()` → `transparent`. `QuickAddTileService.onClick()` launches `QuickAddActivity` (not `MainActivity`).

## Common commands

```bash
flutter analyze          # lint
flutter test             # all tests
flutter test test/money_test.dart  # single test file
flutter run              # run on connected device/emulator
flutter build apk --release
(cd android && ./gradlew :wear:testDebugUnitTest :wear:assembleRelease)
dart run build_runner build --delete-conflicting-outputs  # regenerate *.g.dart after model changes
```

## Building the APK

El workflow de publicación usa Flutter 3.47.4 y el wrapper Gradle 9.3.1.
Flutter 3.50.1 eleva los mínimos de AGP y Kotlin. Actualiza esas herramientas
juntas cuando cambies el SDK que se usa para firmar las releases.

Always commit first, then build the release APK and copy it to `~/Documentos/finanzas/`
named `finanzas-v<version>.apk`. `pubspec.yaml` is the source of truth:
`version: MAJOR.MINOR.PATCH+BUILD` or `MAJOR.MINOR.PATCH-beta.N+BUILD`, where BUILD increases on every release. To ship a
working desktop webapp (see "Webapp de escritorio" below), pack it
into `assets/webapp.zip` **before** building the APK — otherwise the phone serves the
"not built yet" placeholder page:

```bash
flutter build web -t lib/main_web.dart
dart run tool/pack_webapp.dart
flutter build apk --release
mkdir -p ~/Documentos/finanzas
cp build/app/outputs/flutter-apk/app-release.apk \
   ~/Documentos/finanzas/finanzas-v1.0.0.apk
(cd android && ./gradlew :wear:assembleRelease)
cp build/wear/outputs/apk/release/wear-release.apk \
   ~/Documentos/finanzas/finanzas-wear-v1.0.0.apk
```

`assets/webapp.zip` is checked in as a placeholder (a small "webapp not built" page) so
`flutter pub get`/`analyze`/`test` never break on a missing declared asset; running the
two commands above overwrites it in place with the real build — expect `git status` to
show it modified afterward, and don't commit that (same spirit as `build/`, which is
git-ignored). `.github/workflows/build-apk.yml` creates a temporary web platform on the
runner and runs the same build + pack steps, without regenerating or overwriting the
versioned Android platform.

El Excel del informe se genera con `syncfusion_flutter_xlsio` (≥ 28.2.9, requerido por
`intl 0.20`). Desde la v28 **no hace falta registrar ninguna clave de licencia**
(`SyncfusionLicense.registerLicense` está deprecada); XlsIO funciona sin configuración.

### Signing (release keystore)

The release build is signed with a **stable, persistent keystore** so that every
APK can update the previous install (same signing certificate) regardless of the
machine. Config in `android/app/build.gradle.kts` reads `android/key.properties`;
if that file is missing (e.g. CI without the keystore) it falls back to the debug
key. Both the keystore and `key.properties` are **git-ignored** (`**/*.keystore`,
`android/key.properties`) and must be kept out of the repo.

- Keystore: `android/app/finanzas.keystore` (alias `finanzas`).
- `android/key.properties`: `storePassword`, `keyPassword`, `keyAlias=finanzas`,
  `storeFile=finanzas.keystore`.

**Critical:** back up `finanzas.keystore` + `key.properties` somewhere safe. If they
are lost, no future build can update an installed app — users would have to uninstall
(losing local data) and reinstall. To sign with the same identity on another machine
or in CI, copy these two files (in CI, inject them from secrets).

If the keystore ever changes (or a build was made with the debug key), Android shows
"install" instead of "update": export a JSON backup from the app, uninstall, install
the new APK, then re-import.

## Architecture

**Feature-first** structure under `lib/`:

```
lib/
  main.dart          # init Isar → SeedService → RecurringRepository.materializeDue → ProviderScope → runApp
                     # + quickAddMain, paymentIngestMain and wearBridgeMain
                     #   (secondary/headless entrypoints with @pragma('vm:entry-point'))
  main_web.dart      # entrypoint of the desktop webapp (no Isar; talks HTTP to the phone)
  app.dart           # MaterialApp.router + DynamicColorBuilder + AMOLED dark theme
                     # + lifecycle hooks: linked auto-sync, backup runIfDue, payment drain
  core/
    db/              # IsarService (open + schemas), migration_service.dart, isarProvider
    money/           # Money value object (see below)
    sync/            # Syncable contract (uuid/updatedAt/deletedAt) + stampForSave
    planning/        # goal_planning.dart — pure goal math shared with the webapp
    notifications/   # single flutter_local_notifications init shared by all features
    platform/        # MethodChannel bridges: payments, quick tile, secure screen
    router/          # go_router config + Routes constants
    theme/           # ColorScheme light/dark + AMOLED override
    icons/           # app icon constants
  data/
    models/          # 9 Isar @collection classes + enums.dart
    repositories/    # one repo per model + Riverpod providers; lookups.dart for id→entity maps
    report_service.dart / report_config.dart / report_pdf.dart / report_excel.dart / report_cover_cards.dart
    backup_service.dart  # JSON import/export + wipeSyncableData
    seed_service.dart    # default data on first launch
  features/
    home_shell.dart  # data-driven bottom-nav (sections chosen/ordered in settings; labelBehavior from settings)
    dashboard/       # configurable card grid; AppBar eye toggles the privacy mode
    movements/       # transaction list, filters, batch edit, recurring rules; FAB + small scan-ticket FAB
    receipts/        # OCR scan via ML Kit (on-device)
    accounts/        # account CRUD with unlimited-depth subaccounts (Account.parentId) + deposit_math.dart
    categories/      # category CRUD with unlimited-depth subcategories (Category.parentId)
    reports/         # report screen → PDF/Excel export
    payments/        # payment-notification reader (parser, ingest, rules)
    notifications/   # recurring-charge reminders (planner + service)
    backup/          # cloud backup: planner, retention, scheduler, Nextcloud/Drive providers
    sync/            # LAN sync: engine, codec, transport (net/), review UI
    web/             # desktop webapp (own Flutter web app, no Isar)
    settings/        # app settings, goals (planning), dashboard config, nav config, server/payments/backup screens
    security/        # app lock gate + device-credential auth (local_auth) + secure screen
    quick_add/       # translucent popup for the Quick Settings tile (own entrypoint)
    wear/            # protocol + Isar command processor/snapshot for Wear OS
  shared/widgets/    # AmountField, AsyncValueView, IconColorPicker, MoneyText
  assets/fonts/      # Noto Sans (bundled so report PDFs render the € glyph)
```

### Quick-add popup (second Flutter entrypoint)

The Quick Settings tile opens a translucent popup to add only an income/expense, without launching the full app or passing the app lock. It runs a **separate Dart entrypoint** `quickAddMain` (`lib/main.dart`, annotated `@pragma('vm:entry-point')`) that opens Isar and runs `QuickAddPopupApp` (`lib/features/quick_add/`) — it does **not** mount `FinanzasApp`/`AppLockGate`. Android side: `QuickAddActivity` + `QuickAddTheme` (see setup). The popup reuses the app's theme via `DynamicColorBuilder` + `AppTheme`. Runs in its own engine/isolate; Isar supports multi-isolate access to the same instance.

### Aplicación Wear OS

`android/wear/` es un APK nativo Compose para Wear OS 3+. Usa el mismo
`applicationId` y certificado que `:app`, declara `android.hardware.type.watch`
y `standalone=false`; no contiene Isar ni una copia autoritativa de la BD.
DataStore guarda el último snapshot, la privacidad propia (visible por defecto)
y la representación optimista de los comandos pendientes.
La interfaz usa los scaffolds y listas escalables de Wear Material 3: respeta el
arco de relojes redondos (TicWatch/Galaxy Watch) y mantiene márgenes adaptativos
en los editores. El botón ancho de alta está justo encima de la lista de
movimientos; la cabecera conserva refresco y privacidad. El snapshot incluye
`appearance` (`seedColorValue`,
`dynamicColor`, `amoled`, `themeMode`), de modo que el acento y las superficies
del reloj siguen el tema configurado en el móvil.

El contrato versionado vive en `/finanzas/wear/v1/`: comandos `DataItem`
urgentes y persistentes (`commands/<commandId>`), resultados
(`results/<commandId>`), snapshot de catálogos + últimos 20 movimientos
(`snapshot`), actualizaciones como Asset (`updates/<version>`) y un
`MessageClient` no persistente solo para `request-sync`.
Las referencias siempre son UUID; los ids Isar no cruzan dispositivos.

En el móvil, `WearDataLayerService` vuelca cada comando a SharedPreferences
**antes** de arrancar `WearIngestEngine`. El entrypoint `wearBridgeMain` abre
Isar, llama a `WearCommandService` y devuelve resultados + snapshot. El comando
solo se elimina tras publicar un resultado definitivo; `retryable_error` queda
en cola. Las altas son idempotentes porque el UUID del reloj pasa a ser el UUID
del movimiento. Ediciones/borrados comparan `baseUpdatedAt`: si el móvil cambió
esa fila, responden `conflict` y no pisan nada. Los borrados siguen usando el
tombstone del repositorio.

La primera apertura del reloj necesita contactar una vez con el móvil para
obtener cuentas/categorías. Después puede crear, editar y borrar sin conexión.
La webapp no participa: es una integración exclusiva Android ↔ Wear Data Layer.

El reloj también declara su propio
`WearPaymentNotificationListenerService`. El móvil publica como `DataItem`
persistente `/finanzas/wear/v1/payment-reader-config` el gate del lector y los
paquetes derivados de sus reglas; Wear no recibe ni duplica las regex. Si el
lector está activo, la interfaz del reloj ofrece abrir el permiso de acceso a
notificaciones de Wear OS. Cada captura admitida viaja sin interpretar por
`payment-notifications/<uuid>` y queda encolada aunque el móvil esté
desconectado. `WearDataLayerService` la vuelve a validar y la inserta en el
buffer nativo del móvil, donde usa el parser, reglas, resolución de
cuenta/categoría y deduplicación habituales. Por eso una notificación reflejada
en ambos dispositivos no crea dos gastos.

### Actualizaciones desde GitHub Releases

El actualizador de móvil y Wear solo ofrece estables. `VersionSemantica.parse` descarta
tags preliminares. `VersionSemantica.instalada` reconoce también `X.Y.Z-beta.N` para
que una beta instalada manualmente pueda recibir la versión final con un `versionCode`
superior. Las betas comparten paquete, datos y firma con la estable.

El núcleo Kotlin compartido `android/update-core/` implementa comparación de versiones, selección
de releases, digest SHA-256, inspección del APK, comparación de certificado/form factor
y el salto controlado al instalador del sistema. El estado, las notas de la versión
disponible y el recordatorio viven en SharedPreferences locales. Flutter usa
`com.example.finanzas/updates` para consultar el estado, solicitar una búsqueda,
aceptar la descarga, posponer el aviso o abrir un APK ya verificado.

En móvil, `JobScheduler` hace una comprobación inexacta cada 24 h incluso sin interfaz
y la reanudación de la app cubre oportunistamente cualquier retraso del sistema. El job
programado consulta siempre: no vuelve a aplicar la cadencia porque Android puede
adelantarlo unos minutos y eso haría que se saltase un día. Tras `force-stop`, Android no
reanuda jobs hasta abrir la app. Los fallos de comprobación reintentan tras 6 h.
Al encontrar una versión posterior, Android notifica y el móvil muestra un aviso
con sus cambios. **Recordar más tarde** aplaza el aviso de esa versión 24 h.
**Actualizar** encola el APK móvil en `DownloadManager`, que admite Wi-Fi y datos móviles.
Para el APK Wear, tanto en la descarga inicial como al reintentar, el executor consulta
`NodeClient.connectedNodes` y, si no hay nodos conectados, la capacidad
`finanzas_actualizaciones_wear` con `FILTER_ALL`. Esto cubre relojes desconectados
que ya anunciaron la capacidad y versiones anteriores conectadas. Sin reloj detectado
se omite el APK Wear. Un error de detección queda en `error_wear` sin cancelar el móvil.

Tras instalar y al arrancar, `ArchivosActualizacion` limpia los instaladores de la
versión instalada y anteriores, incluso si se perdió la ruta en preferencias. Revisa
solo los directorios propios de actualizaciones y nombres SemVer del actualizador.
Conserva versiones futuras y el envío Wear pendiente de la misma versión hasta
publicar el Asset.
La descarga persiste entre procesos y reinicios, y el diálogo conserva las notas
desde la espera de conexión hasta que el APK móvil está verificado.
El receptor y la consulta de estado comparten el procesamiento en serie. Si se
pierde el aviso de fin de Android, la app consulta `DownloadManager` al abrirse
y durante la descarga, recupera el APK ya descargado y lo verifica. Si se perdió
el archivo o falló la descarga, Ajustes permite reintentar.
El estado y el acceso al diálogo también están en Ajustes. Solo se aceptan assets exactos
`finanzas-vX.Y.Z.apk`/`finanzas-wear-vX.Y.Z.apk` con digest de GitHub, paquete
`com.example.finanzas` y el certificado instalado. Cada dispositivo exige una versión
superior a la que tiene instalada. Notificaciones:
estado `820000000`, lista `820000001`, error `820000002`.

`CHANGELOG.md` es la fuente del Registro de cambios de Ajustes en el móvil y en
la webapp. Antes de publicar una versión, añade allí su sección `## vX.Y.Z` o `## vX.Y.Z-beta.N` con
viñetas. El workflow extrae esa sección para el cuerpo de la GitHub Release y
el actualizador lee ese cuerpo para mostrar los cambios antes de instalar.

El APK Wear se descarga como archivo de traslado en un directorio propio, fuera de
Descargas y del proveedor del instalador móvil. El teléfono lo valida en caché privada
y lo publica como Asset persistente en
`/finanzas/wear/v1/updates/<version>`. `ReceptorActualizacionWear` puede despertar con la
interfaz cerrada, lo copia a almacenamiento privado, repite todas las verificaciones y
avisa en el reloj. El envío puede continuar después de instalar la misma release en
el teléfono. Antes de abrir el instalador, cada dispositivo comprueba el tipo de APK.
Android/One UI siempre muestran su confirmación; si falta el permiso
de origen desconocido se abre su ajuste. La v1.0.0 es el bootstrap manual en ambos
dispositivos; el receptor permite el flujo automático desde v1.0.1.

### Sincronización LAN (admin/vinculado)

Sincroniza los datos entre dos dispositivos por Wi-Fi local, sin nube ni cuentas
(`lib/features/sync/`). Principio innegociable: **ningún cambio se sobrescribe ni
se descarta en silencio**; los timestamps solo *detectan* qué cambió, y los
conflictos los resuelve una persona en la pantalla de revisión.

Base de datos (fase 1): cada entidad sincronizable (`Account`, `Category`,
`TransactionModel`, `RecurringRule`, `Receipt`, `Goal`) implementa `Syncable`
(`lib/core/sync/`) con `uuid` (clave lógica estable entre dispositivos, los `Id`
autoincrement no sirven), `updatedAt` y `deletedAt` (tombstone: los borrados se
propagan como marca, nunca como DELETE). `MigrationService` hace el backfill
idempotente en `IsarService.open()`. Los repositorios sellan en cada `save`
(`stampForSave`) y convierten los borrados en soft-delete; toda lectura filtra
`deletedAt == null`.

Las ocurrencias materializadas por una `RecurringRule` usan un UUID v5
determinista derivado del UUID de la regla y del día
(`recurring_occurrence_identity.dart`). Si el admin y el vinculado abren la app
antes de sincronizar, ambos generan por tanto el mismo movimiento lógico y la
fusión conserva una sola copia. `materializeDue()` comprueba además ese UUID
antes de insertar para mantener la idempotencia ante llamadas solapadas.

**Protocolo móvil v2**. La migración local v3 conserva cada `SyncPeer` y
retira los cortes por fecha de v1. El primer intercambio compara todo lo
seleccionado y pide revisión si un mismo UUID tiene dos contenidos distintos.
Las utilidades de v1 para pruebas de convergencia no intervienen en el tráfico.
La API del navegador sigue en `/api/*` y Wear sigue en su protocolo v1.

`EstadoPar` guarda la referencia confirmada y los pasos pendientes en bloques
privados de Isar bajo `sync/<id del par>`. `referencia_sync.dart` compara por
colección y UUID las huellas SHA-256 de los campos, el borrado lógico y las
relaciones compartidas. Las fechas de edición no deciden qué versión se acepta.
No se incluyen estas referencias en las exportaciones.

1. `SesionVinculada` consulta `GET /sync/v2/selection` con token. Guarda una
   instantánea y la petición exacta con UUID antes de `POST /sync/v2/changelog`.
   Cada par admite un intercambio a la vez. La selección efectiva excluye lo
   que se haya pausado en cualquiera de los dos móviles.
2. El principal vuelve a leer las filas afectadas dentro de la transacción
   que fusiona. Si cambiaron, sustituye la revisión. Si puede aplicar las
   decisiones, guarda también el resultado de `GET /sync/v2/session/{id}`.
3. El vinculado comprueba el identificador, la selección y la huella de la
   petición. Conserva las altas y ediciones posteriores al envío, aplica lo demás
   y persiste el acuse. Si hubo dos cambios incompatibles, ambos retiran la
   referencia de esa fila para revisarla en el intercambio siguiente.
4. `POST /sync/v2/ack` confirma la referencia. Los reintentos recuperan el
   resultado o repiten el acuse sin duplicar la fusión. Restaurar cambia la
   generación local e invalida las sesiones. Para reanudar hace falta una
   comparación manual completa de los datos seleccionados.

Los móviles antiguos deben actualizarse antes de sincronizar. El transporte
sigue siendo HTTP local sin cifrar. Las rutas de datos requieren el token.
Los formularios web envían la revisión que leyeron mediante `X-Revision`, y
los lotes de movimientos envían una por fila. El repositorio las comprueba
dentro de la escritura y devuelve HTTP 409 si la versión ha cambiado.

**Qué sincronizar**. La selección local de `AppSettings.syncExclusions` no
se exporta. Las huellas de las colecciones pausadas se conservan.
Las referencias obligatorias a cuentas y categorías pausan las opciones dependientes.
Los vínculos opcionales entre movimientos, tickets y recurrentes se omiten cuando
el destino está en pausa y se conservan en el receptor. Al reactivar el destino se
vuelven a consultar también los registros que pudieron viajar sin el vínculo.

**Ajustes del principal:** cada sesión confirmada incluye las preferencias
seleccionadas por ambos, aunque no haya movimientos nuevos. `SyncSettingsCodec` convierte
las referencias de los subtotales, las tarjetas del panel, los filtros de
informes y las reglas de pago a UUID. El vinculado las resuelve tras aplicar
las entidades, en la misma transacción que el acuse pendiente. Solo se aplican claves
presentes, también dentro de `reportConfig`. Así los ajustes
hechos desde la webapp en el principal también llegan al otro móvil.
`themeMode` (claro, oscuro o sistema) se conserva en cada dispositivo.
El bloqueo solo se activa si el teléfono admite una credencial local.
La identidad, el servidor, los permisos Android y el estado de ejecución
pertenecen a cada dispositivo.

**Revisión solo si hay conflicto:** `LanSyncServer._handleChangelog` auto-finaliza
la sesión en el momento (con `SyncDecisions()` por defecto, que **acepta** todas
las altas y actualizaciones limpias — ver `SyncEngine._resolveApproved`) siempre
que `plan.conflicts` esté vacío. Solo abre una `ReviewSession` pendiente (que
exige un tap del admin) cuando hay un **conflicto real** (ambos lados tocaron la
misma entidad desde la última confirmación o difieren sin referencia común). Así los cambios que solo
existen en el admin —y las altas nuevas del vinculado— llegan con un único
"Sincronizar ahora", sin depender de que alguien confirme una sesión.

**Emparejar borrando este dispositivo (evita duplicados):** un móvil recién
instalado ya sembró sus categorías/cuentas por defecto (`SeedService`) con uuids
nuevos; al fusionar, el admin no las conoce → se añadirían en ambos lados
(duplicados). Por eso el panel del vinculado (`sync_screen.dart`) ofrece, bajo
los campos IP/puerto/PIN, un check **"Borrar datos de este dispositivo"**: al
confirmar, ambos móviles verifican que las seis colecciones estén activas.
El móvil usa `/pair/v2`. El principal comprueba el PIN, prepara una instantánea
con las seis colecciones por UUID y los ajustes permitidos y mantiene su huella
durante cinco minutos. Al confirmar comprueba de nuevo los datos y la selección.
El vinculado valida las relaciones y guarda respaldo, datos y vínculo en una
transacción. La web sigue usando `/pair`. Como defensa de raíz,
`SeedService.seedIfEmpty()` **no siembra** si ya existe un `SyncPeer`
`remoteIsAdmin==true` (este dispositivo es un vinculado que adopta del admin).

**Filtro de IP:** `localIpv4Addresses()` (`sync_identity.dart`) devuelve solo las
IPv4 del **mejor rango LAN presente** (`192.168/16` > `172.16/12` > `10/8` >
resto, descartando link-local `169.254`) vía `preferLanAddresses` (pura,
testeada). Así el emparejamiento y la dirección de la webapp muestran la IP de la
Wi-Fi buena y no la de datos móviles/VPN.

**Ajustes del servidor** (`server_settings_screen.dart`, Ajustes →
"Ajustes del servidor"): campos **locales** de `AppSettings` (no se sincronizan
ni se respaldan) — `syncPort`, `syncRequirePin` + `syncFixedPin` (PIN fijo o
aleatorio, o sin PIN), `syncKeepAliveInBackground`, `syncAutoStartServer`,
`syncLinkedAutoSyncEnabled`. `SyncServerController.start()` lee puerto/PIN al
arrancar; `restart()` los aplica en caliente. Extras: regenerar PIN, revocar
todos los vinculados (`revokeAllLinkedPeers`), registro de actividad.

**Dispositivos guardados y QR:** `SyncPeer` (vinculado: `remoteIsAdmin=true`;
admin: `remoteIsAdmin=false`) persiste el emparejamiento (token + `lastAddress`),
así que la pantalla de sync no vuelve a pedir IP/puerto/PIN — el vinculado ve
sus admins guardados (`savedAdminPeersProvider`) y el admin sus vinculados
(`linkedPeersProvider`), ambos con una acción "olvidar" (borra el `SyncPeer`;
en el admin revoca el token al instante). El QR del admin (`finanzas-sync:
host=..;port=..;pin=..`, `_PairingInfo`) se puede escanear desde el vinculado
(`qr_scan_screen.dart` + `mobile_scanner`, parseo puro en `net/sync_qr.dart`)
en vez de teclearlo.

**Recordatorio + auto-sync silencioso:** el admin puede programar un aviso
diario o en días concretos (`AppSettings.syncReminder*`, programado localmente
por `SyncReminderService` y `sync_reminder_planner.dart`) que al tocarlo abre la
pantalla de sync. La preferencia viaja por LAN y queda fuera del backup. El
vinculado intenta
sincronizar solo (silencioso, mejor esfuerzo) al abrir o reanudar la app
(`LinkedSyncService.tryBackgroundSyncAll`, `app.dart`), para no depender de que
la persona entre a propósito a la pantalla de sync cada vez. Ambas features de
notificación comparten un único plugin/inicialización
(`core/notifications/local_notifications.dart`): `RecurringNotificationService`
y `SyncReminderService` cancelan **solo sus propios ids** (nunca `cancelAll()`)
para no pisarse la programación entre sí.

**Servicio en primer plano (mantener el servidor vivo):** con
`syncKeepAliveInBackground` activo, `SyncServerController.start()/stop()` arranca
y para un servicio en primer plano (`sync_foreground_service.dart`, sobre
`flutter_foreground_task`) con notificación persistente. Su único fin es evitar
que Android mate el proceso: el `HttpServer` sigue en el isolate principal y el
task handler no hace trabajo. **Limitación:** con la app **cerrada del todo**
(deslizada de recientes) el servicio puede pararse según el fabricante; cubre
pantalla apagada / app en segundo plano. En iOS los servidores en segundo plano
están muy restringidos.

**Auto-sync del vinculado:** con `syncLinkedAutoSyncEnabled` (por defecto true),
`app.dart` intenta `tryBackgroundSyncAll()` al abrir/reanudar la app y, vía
`connectivity_plus`, **al conectarse a una Wi-Fi** (aproxima "ambos en la misma
red" por alcanzabilidad del admin guardado; sin descubrimiento mDNS). Con
`syncAutoStartServer`, el admin levanta el servidor solo al abrir la app.

### Webapp de escritorio (fase 4)

> **Regla: si una funcionalidad existe en móvil y en la webapp, se actualizan
> juntas.** La web ha tenido secciones que fueron a la zaga del móvil (p. ej.
> el informe: durante un tiempo el selector de tipo de movimiento de la web no
> ofrecía "Ambos" aunque el móvil sí, y las opciones no se guardaban). Cuando
> toques una feature compartida (informe, tarjetas del dashboard, ajustes que
> viajan por `/api/settings`, etc.), aplica el cambio en los dos sitios en el
> mismo commit — no lo dejes para "después". Si de verdad solo aplica a una
> plataforma, dilo explícitamente en el commit/PR para que quede claro que no
> es un olvido.

Usar la app desde el ordenador (`lib/features/web/`, entrypoint `lib/main_web.dart`).
Es una app Flutter **web aparte**: no abre Isar ni monta `FinanzasApp`; habla con
el móvil por HTTP con `WebApiClient`, reutilizando el emparejamiento por PIN del
sync para obtener el token. Está **desacoplada de Isar** (DTOs planos en
`web_models.dart`; solo reutiliza `enums.dart` y `Money`, que son Dart puro) para
poder compilar al target web.

La API de datos vive en el servidor del móvil bajo `/api/*` (`data_api.dart`,
protegida por token) y reutiliza los repositorios de la app, así que las altas y
borrados desde la web pasan por el **mismo camino de escritura** (sellado de sync,
soft-delete) que la UI del móvil.

Superficie actual de la API (toda con `Authorization: Bearer <token>`; los DTOs
se serializan en `api_serializer.dart` y se consumen con `WebApiClient`):

| Recurso | Endpoints |
| --- | --- |
| Cuentas | `GET/POST /api/accounts`, `PUT/DELETE /api/accounts/{id}` |
| Categorías | `GET/POST /api/categories`, `PUT/DELETE /api/categories/{id}` |
| Movimientos | `GET/POST /api/transactions`, `PUT/DELETE /api/transactions/{id}`, `POST /api/transactions/batch` (`setCategory` / `setAccount` / `delete`) |
| Recurrentes | `GET/POST /api/recurring`, `PUT/DELETE /api/recurring/{id}` |
| Objetivos | `GET/POST /api/goals`, `PUT/DELETE /api/goals/{id}` |
| Tickets | `GET/POST /api/receipts`, `DELETE /api/receipts/{id}`, `GET /api/receipts/{id}/image` |
| OCR | `POST /api/ocr` (la imagen la reconoce **el móvil**: ML Kit no existe en web) |
| Informes | `POST /api/report/pdf`, `POST /api/report/excel` (se generan en el móvil y el navegador descarga el binario) |
| Ajustes | `GET/PUT /api/settings` |

Al añadir un endpoint: DTO en `web_models.dart` + serialización en
`api_serializer.dart` + método en `WebApiClient` + caso en `data_api.dart`, y un
test en `web_api_test.dart` (levanta el servidor real contra una Isar temporal).

**Se sirve desde el propio móvil, no hace falta un PC aparte para usarla:**
`LanSyncServer` sirve el build estático (`_serveStatic`/`webRoot`) en cualquier ruta
que no sea `/pair`, `/api/*` ni `/sync/*` — cualquier navegador en la misma Wi-Fi que
abra `http://<ip-del-principal>:<puerto>` recibe la webapp entera; `WebConnectScreen`
autorrellena host/puerto desde `Uri.base` porque justo espera correr así. Ajustes →
apartado "Webapp de escritorio" muestra la dirección en vivo (con botón de copiar)
cuando el servidor está activo.

El build de `flutter build web` se empaqueta como **un solo fichero zip**
(`assets/webapp.zip`, asset declarado en `pubspec.yaml`) en vez de como carpeta: el
bundling de assets de Flutter **no es recursivo** (`_parseAssetsFromFolder` en
`flutter_tools` descarta subdirectorios en silencio), y un build web tiene carpetas
anidadas (`assets/`, `canvaskit/`, `icons/`) — una carpeta declarada tal cual habría
dejado la webapp a medias (sin fuentes/canvaskit) de forma silenciosa y dependiente
de la versión del SDK. `WebappAssets.ensureExtracted()`
(`lib/features/sync/net/webapp_assets.dart`) descomprime ese zip con `package:archive`
a un directorio real (`path_provider`, cacheado por tamaño de fichero) la primera vez
que arranca el servidor, y ese directorio es el `webRoot` que se le pasa a
`LanSyncServer` — nunca lanza: si el asset falta o está roto, el servidor sigue
sirviendo solo la API con normalidad.

⚠️ **Recursión del zip:** como `assets/webapp.zip` está declarado en
`pubspec.yaml`, el build web lo incluye a su vez como asset
(`build/web/assets/assets/webapp.zip`) — sin remedio, cada ciclo build+pack
anidaría el zip del ciclo anterior y el fichero crecería sin límite (llegó a
190 MB). `tool/pack_webapp.dart` borra esa copia anidada del build antes de
comprimir (la webapp nunca la lee; solo la sirve el móvil), así que el tamaño
queda estable. No quites ese paso del tool.

`assets/webapp.zip` va commiteado como **placeholder** (una página "aún no
compilada"); generar el build real y empaquetarlo:
```bash
flutter create . --platforms=web           # genera web/ (no versionado), una vez
flutter run -d chrome -t lib/main_web.dart  # iterar en lib/features/web/ desde un PC
flutter build web -t lib/main_web.dart      # build real en build/web
dart run tool/pack_webapp.dart              # lo empaqueta en assets/webapp.zip
```
Ver "Building the APK" arriba: los dos últimos comandos van antes de compilar la APK
de release para que lleve la webapp de verdad.

### Calendario civil y paneles reactivos

- `core/planning/fechas_civiles.dart` recorre fechas por sus componentes y cuenta días con fechas UTC equivalentes. Los avisos se construyen a la hora local elegida. Depósitos, informes y gráfica web no dependen de si el día tiene 23, 24 o 25 horas. El cálculo de intereses redondea una vez con aritmética entera.
- `core/planning/calendario_recurrente.dart` gobierna materialización, avisos y previsión. El campo opcional `diaPreferido` de Isar, copia y sincronización conserva el día tras un febrero corto. Una regla anterior lo toma de su próxima fecha. Al cambiar esa fecha a otro día o cambiar la frecuencia, se vuelve a fijar el día preferido. Los movimientos ya generados conservan su fecha e identidad.
- El reloj civil del móvil actualiza las recurrentes al cambiar de fecha y los proveedores de saldo y comparativa vuelven a calcular. Las cuentas activas alimentan el total, los subtotales y la tarjeta por cuentas. El ranking deriva del flujo de tickets. El panel web usa la selección de cuentas de los ajustes y acota el mes hasta el primer día del siguiente.
- La web consulta cada cinco segundos `GET /api/changes` con su sesión autenticada. El servidor expone una revisión que cambia con las escrituras relevantes de Isar. La web vuelve a pedir los datos cuando cambia esa marca o la fecha civil.
- El filtro de importes conserva el límite que no se borra y la API usa los mismos nombres que el buscador móvil. El campo de importe acepta una sugerencia tardía antes de la primera edición. El escáner conserva también el valor corregido al guardar. En ancho estrecho, Objetivos usa un diálogo con la misma protección de privacidad que el panel lateral.

### Integridad de recurrentes y cuentas

El borrado o archivado pausa las reglas afectadas dentro de la escritura.
`revisarReglasEnTxn` también verifica el origen y destino tras aplicar sync,
restaurar y antes de generar cargos. El motivo opcional viaja en copia v3,
sync y API. Reactivar requiere cuenta válida y `fechaRevisada` en la edición.
El UUID de origen aún no resuelto se conserva localmente hasta que llegue la
cuenta, sin adelantar la regla. El exportador comunica el bloqueo temporal si
falta esa relación obligatoria. Los campos Isar nuevos son cadenas anulables.
El saldo de cuentas borradas es cero y los informes filtran también los
movimientos de cuentas eliminadas en ambos periodos.

### Notificaciones de recurrentes (fase 5)

`FinanzasApp` observa los cambios confirmados de Isar para reprogramar avisos tras una edición móvil, API web, sincronización o restauración. El servicio serializa los cambios de alarmas y cancela por id de regla, incluidos los anteriores que desaparezcan al reemplazar los datos. El cambio de día vuelve a materializar y planificar. Si la cuota de hoy ya se anotó y todavía no llegó la hora de su aviso, se usa su importe real para programarlo.

Avisos locales de próximos cargos/ingresos recurrentes (`lib/features/notifications/`).
Cada `RecurringRule` guarda `notifyEnabled`, `notifyDaysBefore` (0 = mismo día,
1 = día antes, N = personalizada) y `notifyHour`/`notifyMinute`, configurables en
el editor de recurrentes. El aviso es **pasivo** (solo informa): el cargo se
materializa siempre automáticamente vía `materializeDue`, sin confirmación.

La lógica de fechas es pura y testeable (`notification_planner.dart`:
`computeNotifyTime` + `planNotifications`, solo avisos futuros). El plugin
(`flutter_local_notifications` + `timezone`/`flutter_timezone`) vive en
`notification_service.dart`: `rescheduleAll()` cancela y reprograma el próximo
aviso de cada regla (id de notificación = id de regla, sin duplicados) con
programación **inexacta** (no requiere `SCHEDULE_EXACT_ALARM`). El observador
se conecta al arrancar `FinanzasApp` sin bloquear la interfaz.

### OCR de tickets (fase 6)

El OCR es **on-device** (ML Kit Text Recognition) y la pantalla de escaneo es la
**revisión pre-guardado**: nada se guarda a ciegas. Sobre eso:

- **Confianza por campo**: `ParsedReceipt` lleva `merchantConfident` /
  `totalConfident` (total etiquetado "TOTAL…" = alta; fallback por puntuación =
  baja) y la fecha nula = no detectada. La pantalla resalta los campos dudosos.
- **Memoria de correcciones** (`MerchantRule` + `merchant_rule_repository.dart`):
  al guardar un ticket con categoría se recuerda comercio → categoría; el próximo
  ticket del mismo comercio se categoriza solo (tiene prioridad sobre la
  sugerencia por palabras clave de `suggestCategory`). Es el enganche del futuro
  motor de reglas de auto-categorización. Estado local (no se sincroniza).
- **Detección de duplicados** (`duplicate_detector.dart`, puro): antes de crear
  el gasto se busca un movimiento con mismo importe, fecha a ±1 día y comercio
  relacionado (p. ej. el auto-creado por una recurrente) y se avisa con opción de
  guardar el ticket sin gasto.
- **Imágenes**: la foto se adjunta al ticket (copia persistente) pero **no se
  sincroniza** (`imagePath` no viaja en el codec); cada dispositivo guarda las
  suyas.
- **Álbum en la galería** (`gal`, `receipt_image_store.dart`
  `saveReceiptToGallery`): al guardar un ticket con foto nueva se copia también
  al álbum "Finanzas" de la galería del móvil, para poder verlo desde la app de
  Galería/Fotos. Es **mejor esfuerzo** (no lanza si no hay permiso ni interrumpe
  el guardado); la copia persistente de la app en `receipts/` sigue siendo la
  fuente de verdad. El detalle del ticket tiene además un botón "Guardar en
  galería" para volcar tickets antiguos al álbum bajo demanda.

### Lectura de notificaciones de pago (fase 7)

Lee las notificaciones de pago del móvil y **crea el gasto automáticamente**
(`lib/features/payments/`). Google Wallet
(`com.google.android.apps.walletnfcrel`) funciona sin configurar; además se
pueden añadir **otras apps** definiendo *dónde buscar* cada dato con regex por
campo. El principal sincroniza la activación, la cuenta por defecto y las
reglas de apps y tarjetas con el vinculado. Tras aplicar los ajustes, el
vinculado actualiza el filtro de su servicio nativo y del reloj asociado.
Cada teléfono concede su propio permiso Android y conserva sus huellas
`paymentProcessedHashes`. La copia JSON sigue excluyendo el lector de pagos.

**Nativo (Android):** `PaymentNotificationListenerService.kt` es un
`NotificationListenerService` que, para los paquetes configurados, bufferiza
`título/texto/postedAt/paquete` en `SharedPreferences` (lista JSON con identificador de captura).
Vive fuera del engine de Flutter → captura pagos **aunque la app esté cerrada**.
`MainActivity` expone el canal `com.example.finanzas/payments`
(`isPermissionGranted`, `openListenerSettings`, `pendingBuffer`, `peekBuffer`,
`setSourcePackages`); el puente Dart es
`lib/core/platform/payment_notifications.dart` (tolerante a
`MissingPluginException` en tests/no-Android). Los paquetes de origen se
**derivan** de las reglas (Wallet + `notificationAppRules`).

El mismo gate y esos paquetes se publican al reloj mediante
`WearPaymentConfigPublisher`; el listener de Wear manda la captura en bruto de
vuelta al móvil. `captureFromWear` entra por el mismo buffer y vuelve a validar
el paquete contra la configuración vigente antes de arrancar la ingesta. Las
reglas regex no se copian ni se interpretan en el reloj.

**Parser puro (`notification_parser.dart`, testeado):** `NotificationRule`
(paquete + regex opcionales `merchantRegex`/`amountRegex`/`cardRegex` +
`merchantFromTitle`) y `applyRule`/`parseWithRules` → `ParsedPayment`
(importe en céntimos, comercio, **tarjeta** `••NNNN`, fecha). Google Wallet es
una regla built-in implícita (`NotificationRule.wallet()`, tienda en el título +
heurísticas genéricas de importe/tarjeta), **no** se guarda en ajustes. Un regex
vacío o inválido degrada a la heurística; un `amountRegex` que no casa marca "no
es un pago". `known_supermarkets.dart` (Lidl/Mercadona/Dia → "Alimentación") es
solo un *fallback*.

**Ingesta (`payment_ingest_service.dart`):** `drainAndProcess()` drena el buffer,
compara una huella de paquete, instante, importe, comercio normalizado y tarjeta.
Cada captura se confirma con `ackPayment` tras persistir en una sola transacción
Isar la huella y el gasto o la revisión local en `AlmacenLocal`. Los reflejos con
la misma huella son idempotentes. Se revisan gastos de la misma cuenta con
importe y comercio compatibles en cinco minutos (±1 día civil para tickets o
fechas sin hora), salvo tarjetas distintas. Los avisos sin cuenta también
esperan revisión. Los pendientes no viajan por sync ni en copias JSON.
En Wear, `ColaWear` serializa altas y acuses hasta publicar la lista persistida. **Categoría** (prioridad):
1) `MerchantRule` de usuario (memoria **compartida con el OCR de tickets**);
2) supermercado conocido; 3) `ReceiptParser.suggestCategory`. **Cuenta**:
1) regla `cardAccountRules` que case la tarjeta; 2) `paymentDefaultAccountId`;
3) primera cuenta activa. La tarjeta se anota en `TransactionModel.note`. Avisa
con una notificación tocable (payload `payment:<txnId>` → abre el editor del
movimiento). Se llama desde el **engine headless** (ver abajo), en `main()`
(`_setUpPayments`, sin bloquear) y al reanudar la app (`app.dart`).

**Engine headless (el gasto se crea con la app cerrada):** el listener nativo
solo bufferiza, así que sin esto el gasto no existiría hasta que alguien abriera
la app. `PaymentIngestEngine.kt` arranca, desde `onNotificationPosted`, un
`FlutterEngine` **sin UI** que ejecuta el entrypoint `paymentIngestMain`
(`main.dart`, `@pragma('vm:entry-point')`, sin `runApp`) y lo destruye cuando
Dart avisa por el canal `com.example.finanzas/payment_ingest` (`finished`), con
timeout de 60 s de red de seguridad, debounce de 1,2 s (Wallet republica la misma
notificación) y un reintento si entró algo entre el drenado y el apagado. No
arranca ningún servicio: el sistema ya tiene enlazado el listener, así que las
restricciones de background-start de Android 12+ no aplican. Cuatro cosas que no
son obvias:

- **El canal se registra en los dos engines** (`PaymentsChannel.kt`, compartido
  con `MainActivity`). Si faltara en el headless, `pendingBuffer()` daría
  `MissingPluginException`, el puente Dart lo degradaría a lista vacía y no se
  procesaría nada **sin decirlo**.
- **`FlutterEngine(Context)` ya registra los plugins solo**: no hay que llamar a
  `GeneratedPluginRegistrant`. Isar no lo necesita (su plugin Android es un
  no-op); `path_provider` y `flutter_local_notifications` sí, y funcionan.
- **Pedir el permiso de notificaciones revienta sin Activity** (el plugin usa
  `mainActivity` sin comprobar null): por eso `local_notifications.dart` aísla esa
  llamada en su propio `try/catch`. Sin eso, el gasto se crearía sin avisar.
- **El listener debe seguir en el proceso principal**: nunca le pongas
  `android:process`. La ingesta abre la misma instancia de Isar que la UI, e Isar
  admite varios isolates pero **no** varios procesos (se corrompería).

**Pendientes vs. historial (dos buffers):** el nativo guarda cada captura en dos
listas. `KEY_BUFFER` son los **pendientes**, que el engine lee y confirma individualmente. `KEY_RECENT` (tope 50) es el **historial** que lee
`peekBuffer` para el visor y el probador de reglas de los ajustes: si el probador
leyera de los pendientes saldría **siempre vacío** —el engine ya los drenó— y no
habría forma de depurar una regla. Apagar el lector limpia los dos.

**Gate tri-estado:** `paymentReaderEnabled` vive en Isar, que Kotlin no ve con la
app cerrada, así que se **espeja** a `SharedPreferences` (`KEY_ENABLED`) desde
`syncPaymentReaderToNative` (`payment_reader_sync.dart`), único sitio que calcula
los paquetes y espeja el flag — llamado en `main()` y tras cada cambio de ajustes.
Ausente = versión recién actualizada que aún no se ha abierto: bufferiza pero no
arranca el engine (comportamiento de siempre, se autocura al abrir); `false` = ni
bufferiza, y limpia el buffer (si no, se llenaría hasta 200 y al reactivar
entrarían de golpe pagos viejos).

**Ajustes** (`payment_settings_screen.dart`, Ajustes → "Automatización"): toggle,
permiso de acceso a notificaciones, cuenta por defecto, editor de **apps y
reglas** (regex por campo + botón "Probar contra capturadas" que aplica la regla
en vivo sobre `peekBuffer`), editor **tienda → categoría** (sobre `MerchantRule`,
compartido con el OCR) y **tarjeta → cuenta** (`cardAccountRules`), más
"Procesar ahora" y el visor de capturadas.

**Tutorial de reglas** (`payment_rules_help_screen.dart`, enlazado desde los
ajustes, la lista de apps y el editor): guía con anatomía de una notificación,
recetario de patrones copiables y las trampas del parser. La lógica es pura y
está testeada (`regex_help.dart`: `regexError` + `kRegexRecipes`); el editor valida
el regex en vivo con `regexError` porque el parser **degrada un patrón inválido a
la heurística en silencio** (`_compile` se traga la `FormatException`), lo que lo
hace indistinguible de dejar el campo vacío.

⚠️ **Al probar en un móvil, no uses `am force-stop`**: deja el listener sin enlazar
hasta reiniciar o re-conceder el permiso, y parece un fallo de la feature. Usa
`am kill`. Los gestores de batería agresivos de algunos fabricantes pueden causar
lo mismo; es inherente a la plataforma.

### Copias de seguridad en la nube (fase 8)

Sube automáticamente el JSON de `BackupService.exportJson()` a **Nextcloud**
(WebDAV) o **Google Drive** (REST), con frecuencia configurable, y permite
restaurar desde una copia remota (`lib/features/backup/`). El principal comparte
la activación, el proveedor elegido, el horario, la retención y la preferencia
Wi-Fi. Cada dispositivo configura su conexión con el proveedor y conserva sus
credenciales, el ancla del calendario, el historial y el estado de los
reintentos. Las copias automáticas esperan a que la conexión local esté
configurada. El JSON de copia excluye estos ajustes y se puede restaurar a mano
aunque la app desaparezca.

**Frecuencia = enum + "cada N", como `RecurringRule`:** `BackupFrequency
{daily, weekly, monthly}` × `backupEvery`. **Trimestral = `monthly` × 3** — una
sola representación canónica; no hay valor `quarterly` (daría dos formas de decir
lo mismo). La UI ofrece presets (`kBackupPresets`) + personalizada, y
`frequencyLabel(freq, every)` los nombra.

**Planificador anclado, no por intervalo (`backup_planner.dart`, puro):** la
serie de ocurrencias se calcula **siempre desde `backupAnchorAt`**
(`occurrenceAt`/`nextOccurrenceAfter`/`isBackupDue`), nunca encadenando desde la
copia anterior. El motivo es un bug sutil: encadenar con recorte de fin de mes
(31 ene → 28 feb) haría que el día se **adelantara para siempre** (28 feb → 28 mar
→ 28 abr). Anclado, la serie es 31 ene → 28 feb → **31 mar** → 30 abr, sin deriva.
Los saltos usan el desbordamiento de `DateTime(y, m, d+k)` (no `add(Duration)`)
para que la hora de pared aguante los cambios de horario de verano. `isBackupDue`
sin `lastRun` → `true` (la primera copia se hace al activar, para validar la
config ya).

**Disparo oportunista (sin WorkManager):** `BackupSchedulerService.runIfDue()` se
llama, sin bloquear, desde `main()`, desde `app.dart` al reanudar
(`didChangeAppLifecycleState == resumed`) y al entrar en Wi-Fi
(`_onConnectivityChanged`) — el mismo patrón que `materializeDue` /
`tryBackgroundSyncAll` / `drainAndProcess`. **Limitación asumida:** con la app
cerrada mucho tiempo no hay copia; se hace visible mostrando la antigüedad de la
última copia en Ajustes **en rojo** cuando se pasa. No se usa WorkManager a
propósito: su residuo huérfano ya causó el crash de release de `3b1bdfa`, y como
el contenido de la copia es la propia BD, si no abres la app tampoco hay casi nada
nuevo que copiar.

**Tres modos de fallo silencioso, tapados en el orquestador:**
1. **Backoff.** Un fallo persistente (contraseña cambiada) no avanza
   `backupLastRunAt`, así que `isBackupDue` seguiría `true` y reintentaría
   —export completo + subida— en **cada** reanudación. `backupLastAttemptAt` +
   `backupConsecutiveFailures` frenan el reintento `min(2^fallos, 24) h`.
2. **Verificación y rotación.** `BackupSchedulerService` comprueba que la
   exportación es restaurable. `upload` devuelve el id de Drive o la ruta WebDAV
   para releer el archivo y comparar los bytes. Una verificación fallida impide
   la limpieza y deja el intento pendiente de reintento. Un fallo posterior al
   listar o borrar conserva el éxito de la subida y añade un aviso visible en
   `backupLastResult`. Si está activa la restricción de Wi-Fi y falla la consulta
   de conectividad, se informa del error y se aplaza la subida.
3. **Restaurar no borra los ajustes locales.** `BackupService.importJson` **muta
   la fila de `settings` existente** (`_applySettingsFromMap`, solo las claves de
   `_settingsToMap`) en vez de construir un `AppSettings()` nuevo. Antes, importar
   reseteaba `syncDeviceId` (¡la identidad frente a los peers!), el lector de
   pagos, las credenciales de backup… — y restaurar desde la nube llegaba a apagar
   las propias copias. Test de regresión en `backup_roundtrip_test.dart`.

**Retención**. `isBackupFilename` solo acepta
`finanzas_backup_YYYY-MM-DDTHH-MM-SSZ.json` con fecha y hora UTC válidas.
`entriesToDelete` deja fuera los nombres manuales y las fechas futuras. Antes
de borrar exige que el listado identifique la copia recién verificada y que
los identificadores y los nombres automáticos sean únicos. Con
`backupKeepLast == 0` se verifica la subida y se omite la rotación.
Drive recorre todas las páginas y excluye carpetas y documentos ajenos.
Nextcloud limita la rotación a hijos directos de la carpeta configurada y
pide crear el archivo con `If-None-Match: *` para evitar sobrescrituras.

**Id de notificación de fallo: `800000000`** (rango libre; pagos `810000000+`,
sync `900000000+`). Solo avisa a partir del 2.º fallo consecutivo. Payload
`backup` → abre `Routes.backup` (enrutado en `app.dart`).

**Proveedores (`http` plano, sin `googleapis`):** ambos con cliente inyectable
para tests contra un `HttpServer` local (como `lan_sync_test.dart`).
- Nextcloud (`nextcloud_provider.dart`): Basic auth con **contraseña de
  aplicación**, `remote.php/dav/files/<user>/<carpeta>`. MKCOL idempotente
  (**405 = ya existe, no es error**). Credenciales en Isar en claro, como
  `SyncPeer.token` (NO `flutter_secure_storage`: su `read()==null` al invalidarse
  el Keystore es indistinguible de "no configurado", justo el fallo silencioso que
  este repo evita).
- Google Drive (`google_drive_provider.dart` + `google_drive_auth.dart`): única
  dependencia nueva **`google_sign_in: ^7.2.0`**, solo para el token. En la v7
  `authenticate()` ya **no** da token: se pide aparte con
  `authorizationClient.authorizationForScopes` (silencioso) /
  `authorizeScopes`/`authorizationHeaders` (interactivo). Scope **solo
  `drive.file`** (no sensible → sin verificación de seguridad de Google; ve solo
  los ficheros que crea la app). El `folderId` se cachea en la config.
  **Limitación de `drive.file`:** la restauración no lista copias que la app no
  haya creado (subidas a mano, o tras revocar el acceso) — la UI lo avisa y queda
  "Importar datos" desde fichero como escape.

**OAuth de Google (una vez, en Google Cloud Console):** habilitar Drive API →
pantalla de consentimiento **Externo** y **PUBLICAR** (en *Testing* el refresh
token caduca a los 7 días) → una credencial **OAuth tipo Web**, cuyo Client ID
público se versiona como `kGoogleDriveServerClientId` y se pasa a
`GoogleSignIn.initialize(serverClientId: ...)`, más una credencial **OAuth tipo
Android por cada firma** con paquete `com.example.finanzas`: una para el SHA-1
de release y otra para el de debug (si falta una, Drive falla solo en ese tipo de
build). Solo `drive.file`. No hace falta `google-services.json` ni client secret.
Las releases de CI restauran el keystore estable y por tanto usan el mismo SHA-1
de release.

### Cuentas: depósitos a plazo y Letras del Tesoro

`AccountType` es `{bank, cash, investment, deposit, treasuryBill}`. Los dos
últimos son productos con **rendimiento estimado**, no movimientos reales: la
app no crea transacciones por los intereses, los **calcula** y los suma al saldo
del banco donde está el producto.

- **Depósito** (`deposit`): `depositRateBps` (TAE en **puntos básicos**, 3,75 % =
  375 — entero, nunca `double`), `depositStartDate`/`depositEndDate`,
  `depositPayout` (`atMaturity|monthly|quarterly|yearly`) y `depositAutoRenew`.
- **Letra del Tesoro** (`treasuryBill`): va **a descuento**, así que reutiliza
  `initialBalanceCents` como precio de compra, `depositStartDate` como fecha de
  compra y `depositEndDate` como vencimiento; `nominalCents` es lo que se cobra
  al final. Ganancia bruta = `nominalCents - initialBalanceCents`.
- **Matemática pura** (`features/accounts/deposit_math.dart`, testeada en
  `deposit_math_test.dart`): interés **simple** `capital · bps/10000 · días/365`.
  El redondeo al céntimo se hace **una sola vez, al final**: el neto se calcula
  sobre el bruto *sin redondear* (`depositIrpfRateBps = 1900`, el 19 % de
  retención del primer tramo) para no encadenar dos redondeos. Es una
  **estimación orientativa**, no una liquidación fiscal.
- **Banco asociado** (`bankAccountId` → `holdingBankId`): se elige libremente,
  también en subcuentas (no tiene por qué ser el `parentId`); si no se elige y es
  subcuenta, recae en el padre. `AccountRepository.balanceCents` recorre los
  depósitos/letras cuyo `holdingBankId` sea esa cuenta y les suma el rendimiento
  estimado.

#### Gastos bancarios con cobro el siguiente día natural

Las cuentas `bank` pueden activar `chargeExpensesNextBusinessDay`. Solo afecta
a gastos creados mientras el ajuste está activo: se conserva `date` como fecha
del gasto y se guarda `TransactionModel.chargeDate`; `effectiveDate` devuelve
`chargeDate ?? date` y es la fecha usada por saldo, filtros, dashboard,
calendario, analítica e informes. Activar o desactivar la cuenta **no hace
backfill**. Al cambiar fecha, cuenta o tipo sí se recalcula; el resto de
ediciones conserva el cobro existente.

El cambio de cuenta por lote valida filas y revisiones dentro de la misma
transacción. La API devuelve 409 con `error` e `ids` para transferencias
circulares. Las filas que conservan cuenta no cambian de cobro ni de revisión.
Wear conserva el instante original en el borrador. Para órdenes v1 antiguas,
el móvil recupera la hora antes de comprobar reintentos y aplicar cambios.

La matemática vive en `core/planning/charge_date_planner.dart`: se usa el día
natural inmediatamente posterior, incluidos sábados, domingos y festivos. El
saldo ignora un gasto con `chargeDate` futura hasta el inicio de ese día. El
identificador persistido conserva el nombre histórico
`chargeExpensesNextBusinessDay` para que backup v3, sync, API web y snapshot
Wear sigan siendo compatibles con datos y dispositivos anteriores.

### Objetivos (planificación de ahorro)

La opción «Crear cuenta independiente» crea una cuenta con el ahorro inicial
en la misma transacción que la meta. El saldo inicial suma al patrimonio.
Sin `savingsAccountUuid` se mantiene el ahorro manual. Con vínculo,
`GoalRepository.all()` calcula el progreso con el saldo real para móvil y API.
Al borrar la meta se conservan la cuenta y sus movimientos.
Las reglas de tipo transferencia usan `destinationUuid` para localizar la
cuenta de destino y su objetivo. Al materializar cada cuota se limita al
pendiente dentro de la transacción y se pausa la regla al completar la meta
o si falta el destino. Ambos UUID opcionales viajan en sync y backup.
La planificación mensual por sí sola no programa movimientos.


`Goal` + `core/planning/goal_planning.dart` (**puro**, sin Isar, para que el
`GoalDto` de la webapp comparta exactamente la misma matemática; testeado en
`goal_planning_test.dart`). Dos modos en `planMode`:
`'contribution'` (aporto `monthlyContributionCents` al mes → `monthsToTarget` /
`projectedDate`) y `'deadline'` (fijo `deadline` → `requiredMonthlyCents`). Los
getters del modelo son `@ignore` y delegan en las funciones puras. Los objetivos
son un módulo opcional del dashboard/nav (`AppModule.goals`).

### Lista de categorías

En Android y en la webapp, `filasVisibles` de `data/repositories/tree.dart`
recorre el árbol ya ordenado. Cada lista guarda localmente los identificadores
de las ramas plegadas. Al reabrir una rama se respeta el plegado de sus hijas.
La selección y el plegado son estados de la vista, sin escrituras en Isar.

En escritorio, cada panel de gastos o ingresos muestra las principales a la
izquierda y la rama seleccionada a la derecha. Si desaparece la selección,
se muestra la primera principal. Con poco ancho se usa un solo árbol plegable.

### Informes (PDF y Excel)

`report_service.dart` calcula `ReportData` (evolución por semana/mes/año,
rankings por categoría/cuenta/concepto, uso de cuentas, medias, récords y
comparativa con el periodo anterior equivalente) y `report_pdf.dart` /
`report_excel.dart` lo renderizan. La pantalla es `features/reports/`; la webapp
llama a `POST /api/report/pdf|excel`, o sea que **el informe se genera siempre en
el móvil** y el navegador solo descarga el fichero.

- **`report_config.dart` está separado de `report_service.dart` a propósito**:
  `ReportConfig` (flujo, orden, granularidad, tarjetas de portada) es Dart puro y
  lo importa la webapp; `report_service.dart` importa Isar. Los `*.g.dart` de Isar
  llevan ids `int64` como literales que **`dart2js` no puede representar**, así
  que cualquier import transitivo de Isar rompe `flutter build web`. Si añades
  opciones al informe, van en `report_config.dart`.
- **Cuentas del informe**. `ReportService` parte del árbol de Cuentas con las
  archivadas solo si se solicitan. `CuentasInforme` aplica el mismo filtro a
  la vista previa web y a ambos periodos del informe. Una transferencia exige
  dos extremos visibles y, si hay filtro, al menos uno seleccionado. Si solo
  se seleccionó el destino, el uso se atribuye a este. Así los saldos, los
  rankings y la portada solo muestran cuentas disponibles. Los identificadores
  obsoletos aparecen en el selector como «Cuenta no disponible» para poder
  quitarlos sin ampliar automáticamente un filtro guardado a todas las cuentas.
- **Secciones de categorías**. `expenseByCategory` e `incomeByCategory` activan
  por separado las tablas en PDF y en la hoja Análisis de Excel. Al leer una
  configuración anterior, el gasto hereda el valor de `balance`. Tras guardar,
  tiene su propia clave de configuración y sincronización. El gráfico circular
  sin portada acompaña a la sección de gasto.
- **Desglose de categorías**: `CategoryReportView` se comparte entre móvil y
  webapp. Las tablas PDF/Excel pueden mostrar las categorías principales, cada
  categoría asignada con su ruta, solo las subcategorías (los importes directos
  aparecen como «Sin subcategoría») o el principal con sus hijas y subtotal.
  `report_category_breakdown.dart` agrupa en céntimos; la portada y la tarta
  usan solo totales principales. En Excel, el total de las tablas de categoría
  es el importe real del periodo, porque sumar padres e hijas lo duplicaría.
  El filtro de una categoría principal incluye sus descendientes.
- **Portada personalizable**: `kReportCoverCatalog` (`report_cover_cards.dart`)
  es el catálogo de tarjetas (kpi / chart / block) y `kDefaultReportCoverCards`
  (en `report_config.dart`, sin dependencia de Material) el valor por defecto —
  un único origen de verdad para editor y decodificador. **Excel ignora las
  `chart`** (XlsIO no dibuja gráficos aquí). La configuración se persiste
  serializada en `AppSettings.reportConfig`.
- El PDF empaqueta **Noto Sans** (`assets/fonts/`) porque las fuentes por defecto
  de `package:pdf` no traen el glifo `€`.
- Cuidado con la portada vacía: si las tarjetas elegidas no aplican al flujo o no
  hay datos, hay que degradar con gracia (fue el bug de `f398cb5`).
- **Dos trampas de render de `package:pdf` que dejaron páginas en blanco sin
  ningún error** (ambas con test de regresión en `report_generation_test.dart`):
  1. **Nada de `CrossAxisAlignment.stretch` en filas dentro de la `Column` de la
     portada**: los hijos de esa `Column` se miden con altura sin acotar, y con
     stretch el paquete impone a las celdas `minHeight = maxHeight = ∞` — la
     rejilla de KPIs y todo lo posterior dejaba de pintarse (portada solo con el
     banner). La portada se construye en `buildCoverWidgets` (expuesta
     `@visibleForTesting` justo para poder afirmar que sus cajas de layout son
     finitas tras `save()`).
  2. **`FixedAxis` con un solo valor divide por cero** (rango 0..0 → NaN): un
     informe de un solo periodo (p. ej. "Este mes" con granularidad mensual)
     reventaba la aserción de `PdfNum` en debug y en release escribía `NaN` en el
     flujo de contenido — el visor mostraba esa página en blanco. `_barBlock`
     centra el único periodo entre dos etiquetas vacías para dar anchura al eje.

### Bloqueo y privacidad de pantalla

`features/security/`: `AppLockGate` envuelve la app y exige autenticación
(`local_auth`, `biometricOnly: false` → vale la huella **o** el PIN/patrón del
teléfono; la app no guarda ninguna credencial) cuando `AppSettings.appLockEnabled`.
`privacy_screen_gate.dart` + `core/platform/secure_screen.dart` aplican
`FLAG_SECURE` para ocultar el contenido en el conmutador de tareas
(`secureScreenEnabled` es `bool?` **a propósito**: `null` = nunca configurado, se
distingue de un `false` explícito). El popup de alta rápida **no** pasa por el
gate (es un entrypoint aparte).

### Dashboard y navegación configurables

Ambas cosas son listas de nombres de enum en `AppSettings`, resueltas con
`enumByName` y con getters que filtran lo desconocido:
`dashboardCards`/`webDashboardCards` (`DashboardCardType`) y `navSections`
(`NavSection`), más `totalBalanceAccountIds`, `accountsCardIds` y
`balanceSubtotals` para acotar qué cuentas entran en cada tarjeta. `home_shell.dart`
construye la barra inferior desde esos datos (`alwaysShowNavLabels` decide el
`labelBehavior`). Al añadir un valor nuevo al enum, **añádelo también al orden por
defecto** y comprueba que un ajuste guardado con el valor viejo sigue decodificando.

### Privacy mode (hide amounts)

`AppSettings.hideAmounts` (toggled by the eye in the dashboard AppBar) masks every monetary value app-wide. Render amounts with `MoneyText` (`lib/shared/widgets/money_text.dart`), which watches `hideAmountsProvider` and shows `kHiddenAmount` when active — prefer it over `Text(Money(x).format())` for on-screen figures.

Los tickets y el ranking usan `MoneyText`. En Objetivos web, ocultar los
importes retira del árbol de widgets la cuota, el progreso y el simulador
(incluida la semántica del deslizador). La prueba de widgets conmuta el ojo
con el planificador abierto. El proveedor de AMOLED reside junto a
`WebSession` para aislar el acceso a localStorage de estas pantallas.

### State / data flow

Isar is opened once in `main()` and injected via `isarProvider.overrideWithValue(isar)`. Every repository receives `Isar` through its Riverpod provider watching `isarProvider`. Screens watch `FutureProvider`s (or `StreamProvider` wrappers around `watchLazy`) for reactive updates.

### Data migrations (Isar) — el centinela `Int.MIN`

`IsarService.open()` llama a `runMigrations(isar)` (`core/db/migration_service.dart`)
justo tras abrir la BD y antes de que ningún repositorio lea. El guard es
`AppSettings.dataVersion` **dentro del `writeTxn`**, así que es idempotente y
seguro con el acceso multi-isolate del quick-add.

⚠️ **Al añadir un campo `int` (o `bool`/`DateTime`) no-nullable a una colección
que ya tiene filas, Isar rellena esas filas con su centinela
`-9223372036854775808` (Int.MIN), NO con el valor por defecto del constructor
Dart.** Ya pasó: la UI llegó a mostrar "conservar las últimas
-9223372036854775808 copias" (v2 de las migraciones, `_sanitizeBackupFields`).
Cada vez que añadas un campo así:
1. sube `kCurrentDataVersion` y escribe el saneo (solo tocando lo que esté fuera
   de rango, para no pisar lo que el usuario sí configuró), y
2. si el campo tiene que distinguir "sin configurar" de un valor real, hazlo
   **nullable** (como `secureScreenEnabled`).

Historial: **v1** backfill de `uuid`/`updatedAt` en las colecciones sincronizables;
**v2** saneo de los `int` de las copias en la nube. La **v3** conserva los
vínculos y sustituye los cortes de sincronización por referencias de contenido.

### Validación de copias

`validarCopia` y `BackupService.preparar` comprueban las seis listas, identificadores, referencias obligatorias y tipos antes de escribir en Isar. La exportación usa una única lectura. El JSON v3 admite `accountId` en tickets. Si falta, se consulta el gasto vinculado. La versión de migraciones se conserva localmente.

### Recuperación local

`AlmacenLocal` guarda datos privados comprimidos en bloques de Isar. `BackupService.sustituir` compara la instantánea de la vista previa, escribe y relee el respaldo y sustituye los datos en una misma transacción. Si una escritura falla se conservan el estado original y el respaldo previo. La memoria de comercios solo viaja en el respaldo local. Las pantallas usan la misma confirmación, cancelan avisos anteriores y reprograman recurrentes.

### Adopción de datos

La confirmación de `DescargaInicial` caduca si cambia el principal. El vinculado usa `BackupService.adoptar`, conserva los ficheros de imagen y cancela la sustitución si hubo otra escritura durante la vista previa.

### Tests

~40 ficheros en `test/`, casi todos sobre **lógica pura** (money, planificadores,
parsers, retención, regex, codec de sync) más unos cuantos de integración con Isar
real y con un `HttpServer` local (`lan_sync_test.dart`, `web_api_test.dart`,
`nextcloud_provider_test.dart`, `google_drive_provider_test.dart`). Los que
necesitan la BD usan `test/support/test_isar.dart`, que descarga el binario nativo
(`Isar.initializeIsarCore(download: true)`, hace falta red la primera vez) y abre
una instancia temporal con nombre único — ciérrala siempre con
`isar.close(deleteFromDisk: true)`.

Regla práctica: cuando una feature tenga decisiones no triviales (fechas, dinero,
parseo, orden), **extrae la lógica a una función pura** en su propio fichero y
testéala ahí; es el patrón que sigue todo el repo (`backup_planner.dart`,
`notification_planner.dart`, `deposit_math.dart`, `sync_qr.dart`, `regex_help.dart`…).

### Entrada de importes

`Money.parseToCents` y `parseAmountToCents` de Wear convierten dígitos a
céntimos. Admiten coma o punto con uno o dos decimales. Los grupos de miles
deben ser de tres cifras con separador uniforme (punto, coma o espacio) y
decimales explícitos. El tope es 9 007 199 254 740 991 céntimos para conservar
la exactitud al cruzar la API web. Los formularios distinguen un campo
opcional vacío de una entrada inválida. El OCR y el lector de pagos conservan
la extracción específica de cada fuente y usan el mismo conversor.
La calculadora opera con fracciones de enteros y redondea una vez al confirmar
o pulsar igual. Las pruebas comunes de importes viven en `money_test.dart`
y `WearModelsTest.kt`.

### Money handling

All monetary amounts are stored and computed as **integer cents** (`amountCents`, `totalCents`, `buyPriceCents`, …). `Money` (`lib/core/money/money.dart`) is the value object for parsing user input (`Money.parseToCents`) and formatting output (`money.format()`). Never use `double` for money arithmetic.

Investment share quantities use `quantityScaled` (×10⁶ integer) to represent fractional shares without precision loss.

### Isar enums

All enums are persisted **by name** (`@Enumerated(EnumType.name)`). When adding or reordering enum values, never rely on index order. Use `enumByName()` from `lib/data/models/enums.dart` for safe parsing with a fallback instead of `.byName()` (which throws).

### Navigation

Routes are defined as constants in `Routes` (`lib/core/router/app_router.dart`). Extra data is passed via `context.go(Routes.xxx, extra: value)` and retrieved with `state.extra`. Use `_intExtra()` helper for optional int IDs.

## CI

Antes de cerrar cada fase, sube su rama `codex/fase-N-*` actualizada con `main` y
un tag `vX.Y.Z-beta.N`. `.github/workflows/build-apk.yml` publica una versión
preliminar que no sustituye a la última estable. Tras validar la beta, prepara una
compilación nueva sin sufijo, integra y prueba en `main` y sube el tag `vX.Y.Z`.
Incrementa BUILD en cada entrega, incluidas las betas. El workflow valida rama,
versión y notas, ejecuta las pruebas Flutter, Android y Wear, empaqueta la webapp
y publica `finanzas-<tag>.apk` y `finanzas-wear-<tag>.apk` con la misma firma.

CI restores `android/app/finanzas.keystore` and `android/key.properties` from
`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD`. All four secrets are mandatory: the job fails rather than
silently publishing debug-signed APKs. The temporary web platform is created outside
the checkout and only its `web/` directory is copied in, so the versioned Android
platform is never regenerated.

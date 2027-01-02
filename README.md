# Finanzas

Aplicación de **finanzas personales para Android y Wear OS**, hecha con **Flutter** en el móvil
y **Jetpack Compose** en el reloj, con todos los datos
**en el dispositivo** (sin backend, sin cuentas, sin telemetría) y un pequeño servidor HTTP
propio para sincronizar con otro móvil por Wi-Fi y para usar la app desde el navegador del PC.

- Material You con **color dinámico** y tema oscuro **AMOLED**.
- Base de datos local **Isar** (fork de comunidad `isar_community`), **Riverpod** para
  estado/DI y **go_router** para navegación.
- Dinero siempre en **enteros de céntimos** — nunca `double`.
- Interfaz en español (`es_ES`).

---

## ✨ Qué hace

| Área | Resumen |
| --- | --- |
| **Cuentas** | Banco, efectivo, inversión, **depósito a plazo** y **Letra del Tesoro**, con subcuentas de profundidad ilimitada, archivado y saldo inicial. Las cuentas bancarias pueden cobrar los gastos nuevos el siguiente día natural; los depósitos estiman el interés **neto** y las letras la ganancia al vencimiento. |
| **Movimientos** | Ingresos, gastos y transferencias, con filtros tipo Excel, búsqueda por texto, edición en lote y detalle en hoja inferior. Los gastos aplazados muestran por separado la fecha del gasto y la de cobro. Si un cambio en lote deja una transferencia en la misma cuenta, se cancela el lote y se indican los movimientos afectados. |
| **Categorías** | Categorías de ingreso/gasto con subcategorías de profundidad ilimitada, icono y color. Puedes plegar cada rama. En escritorio, al elegir una categoría principal se ven sus subcategorías a la derecha. |
| **Recurrentes** | Plantillas (nómina, suscripciones…) con frecuencia × intervalo; se materializan al abrir la app o cambiar de día, sin duplicarse aunque lo hagan dos móviles vinculados, y avisan con una **notificación local** configurable. Una regla mensual del 31 usa el último día de febrero y vuelve al 31 en marzo. Borrar o archivar la cuenta pausa la regla. Para reactivarla, elige una cuenta activa y confirma la próxima fecha. |
| **Tickets (OCR)** | Escaneo **on-device** con ML Kit: comercio, total y fecha con marca de confianza, memoria de correcciones comercio → categoría, detección de duplicados y copia de la foto al álbum "Finanzas" de la galería. |
| **Pagos automáticos** | Lee en el móvil o el reloj las notificaciones de pago (Google Wallet y **cualquier app** con reglas regex propias) y **crea el gasto aunque la app esté cerrada**. Las coincidencias dudosas quedan en Ajustes → Notificaciones de pago, sin modificar el saldo hasta que elijas conservar el gasto existente o crear otro. |
| **Dashboard** | Rejilla de tarjetas configurable (saldo total, saldos por cuenta, comparativa mensual, últimos movimientos, alta rápida, escanear ticket, objetivos) que se actualiza al cambiar de día, y **modo privacidad** (el ojo oculta los importes, incluido el ranking de tickets, y desactiva el simulador de objetivos web). |
| **Objetivos** | Activa **Crear cuenta independiente** para que el saldo marque el progreso. Usa **Movimientos → Transferencia** o **Recurrentes → Objetivo**. La última cuota se ajusta a lo pendiente y la regla se pausa. Metas de ahorro con dos modos de planificación: aporto X €/mes → fecha estimada, o fijo la fecha → aporte mensual necesario. En web, el planificador se abre en un diálogo si la ventana es estrecha. |
| **Informes** | Informe con portada de tarjetas personalizable, evolución temporal, rankings por categoría/cuenta/concepto y desglose de categorías principales y subcategorías configurable; incluye medias, récords y comparativa con el periodo anterior y se exporta a **PDF** y a **Excel**. Los gastos aplazados se imputan exclusivamente por su fecha de cobro. Puedes elegir por separado Balance, Gasto por categoría e Ingreso por categoría. Solo entran las cuentas del listado, con las archivadas si activas esa opción. |
| **Sincronización LAN** | Dos móviles (principal ↔ vinculado) se sincronizan por Wi-Fi con emparejamiento por PIN o QR. En **Sincronización Wi-Fi → Qué sincronizar** puedes marcar secciones completas u opciones individuales. Solo se comparte lo que permitan ambos móviles. Los datos viajan en ambos sentidos y los ajustes los envía el principal. El tema claro u oscuro sigue siendo local. Los conflictos en los datos se resuelven en una pantalla de revisión. |
| **Webapp de escritorio** | El propio móvil sirve una app web completa: abre `http://<ip-del-móvil>:<puerto>` desde cualquier navegador de la misma Wi-Fi. |
| **Copias de seguridad** | Export/import JSON manual y copias automáticas a **Nextcloud** (WebDAV) o **Google Drive**, con frecuencia, retención y aviso de fallo. |
| **Seguridad** | Bloqueo de la app con la credencial del dispositivo (huella/PIN) y ocultación del contenido en el conmutador de tareas. |
| **Alta rápida** | Tile de Ajustes rápidos que abre un popup translúcido para apuntar un gasto sin abrir la app ni pasar el bloqueo. |
| **Actualizaciones** | Busca nuevas versiones cada día. El aviso muestra los cambios y permite actualizar por Wi-Fi o datos móviles, o recordar en 24 horas. El historial de versiones está en Ajustes. |
| **Wear OS** | App de reloj emparejada automáticamente con el móvil: interfaz adaptativa para pantallas redondas, color y AMOLED sincronizados con el móvil, últimos 20 movimientos, alta rápida de gasto/ingreso/transferencia, captura de pagos hechos con el reloj usando las reglas del móvil, edición que respeta la hora y el cobro originales, borrado, cola sin conexión y privacidad propia. |

---

### Cómo introducir importes

En móvil, web y reloj puedes escribir `1234`, `12,3`, `12,34` o `12.34`. Si agrupas los miles, indica también los decimales, como en `1.234,50`, `1 234,50` o `1,234.50`. Las entradas ambiguas como `1.234` y `1,005` se rechazan para que puedas corregirlas antes de guardar. Se admiten saldos iniciales negativos en cuentas bancarias, efectivo e inversiones.

## ⚙️ Puesta en marcha

### Requisitos
- Flutter **3.24+** (Dart 3.5+)
- JDK 17 y Android SDK; dispositivo o emulador con **Android 7.0 (API 24)** o superior
- Para el reloj: Wear OS 3 (API 30) o superior con Google Play Services

### Pasos

La carpeta `android/` **sí está versionada** (manifest, Gradle, Kotlin, recursos). Lo único
que hay que generar es el código de Isar (`*.g.dart`, ignorado por git):

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

> ⚠️ **No ejecutes `flutter create .`** para "regenerar" `android/`: sobrescribiría los
> ficheros versionados y cambiaría el `applicationId` (`com.example.finanzas`), con lo que
> se rompería el cliente OAuth de Google Drive y la APK dejaría de poder actualizar una
> instalación existente.

### Comandos habituales

```bash
flutter analyze                                  # lint
flutter test                                     # toda la batería (≈40 ficheros)
flutter test test/money_test.dart                # un solo fichero
dart run build_runner build --delete-conflicting-outputs   # tras tocar modelos Isar
(cd android && ./gradlew :wear:testDebugUnitTest)  # tests Kotlin del reloj
```

Los tests que necesitan Isar descargan el binario nativo la primera vez
(`Isar.initializeIsarCore(download: true)` en `test/support/test_isar.dart`), así que la
primera ejecución requiere conexión.

---

## 📦 Compilar la APK

La webapp de escritorio viaja **dentro** de la APK como `assets/webapp.zip`; en el repo hay
un *placeholder*, así que hay que empaquetar el build web **antes** de compilar o el móvil
servirá una página de "aún no compilada":

```bash
flutter build web -t lib/main_web.dart      # build de la webapp
dart run tool/pack_webapp.dart              # → assets/webapp.zip
flutter build apk --release
(cd android && ./gradlew :wear:assembleRelease)
```

El APK del reloj queda en `build/wear/outputs/apk/release/wear-release.apk`. Debe
firmarse con el **mismo keystore** y usar el mismo `applicationId` que el móvil;
Android distingue ambos APK por el requisito `android.hardware.type.watch`.

La release se firma con un keystore persistente (`android/app/finanzas.keystore` +
`android/key.properties`, ambos **fuera del repo**). Si faltan, Gradle cae a la clave de
depuración y la APK resultante **no podrá actualizar** una instalación firmada con el
keystore bueno. Guarda copia de ambos ficheros en sitio seguro.

### Probar una fase antes de la versión estable

Cada fase se publica primero como **beta** en [GitHub Releases](https://github.com/hectorruz/finanzas/releases).
Haz una copia de seguridad antes de instalar. Descarga manualmente `finanzas-vX.Y.Z-beta.N.apk`
para el móvil y `finanzas-wear-vX.Y.Z-beta.N.apk` para el reloj. La webapp va incluida
en el móvil. Los APK actualizan la instalación actual y usan sus datos.

El actualizador automático solo ofrece versiones estables. Para volver a una estable
sin desinstalar y perder los datos locales, espera a la versión final correspondiente
o a una posterior con un número de compilación mayor.

### CI

1. En la rama `codex/fase-N-*` actualizada con `main`, declara `version: X.Y.Z-beta.1+BUILD`
   en `pubspec.yaml`. Añade `## vX.Y.Z-beta.1` y sus notas en [CHANGELOG.md](CHANGELOG.md).
   Sube la rama y el tag `vX.Y.Z-beta.1` para crear la publicación preliminar.
2. Para repetir las pruebas, incrementa el número de beta y el de compilación.
3. Tras validar la fase, usa `X.Y.Z+BUILD` con otro incremento de compilación, añade
   la sección `## vX.Y.Z`, integra y prueba en `main` y sube el tag `vX.Y.Z`.

`.github/workflows/build-apk.yml` comprueba la versión, la rama y las notas, ejecuta las
pruebas, empaqueta la webapp y publica ambos APK firmados. Solo una publicación estable
puede aparecer como última versión. Subir una rama sin tag no publica APK.

La compilación de releases usa Flutter 3.47.4 y el wrapper Gradle 9.3.1. El SDK
de Flutter se fija en el workflow para mantener la compatibilidad con AGP y Kotlin.

Los dos APK se firman con el mismo keystore persistente restaurado desde los secrets
`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS` y
`ANDROID_KEY_PASSWORD`. El workflow falla si falta alguno para evitar publicar por
accidente una APK con una identidad de depuración incompatible.

La app consulta las releases públicas sin guardar un token. Solo acepta tags
`vMAJOR.MINOR.PATCH`, nombres de APK exactos, digest SHA-256 de GitHub, el mismo
`applicationId`/certificado y una versión superior. Al pulsar **Actualizar** se
descarga el APK del móvil por Wi-Fi o datos móviles. Solo se descarga el de Wear OS
si se detecta un reloj vinculado. Si el reloj tiene una versión anterior, mantenlo
conectado durante la actualización. Cada dispositivo elimina los instaladores de
Finanzas ya instalados y los de versiones anteriores de su carpeta de actualizaciones. El diálogo conserva
los cambios durante la descarga y ofrece **Instalar** para el APK del teléfono verificado.
Si Android termina la descarga mientras la app está cerrada, Finanzas puede
verificar el archivo al volver a abrirse. El APK Wear se envía al reloj vinculado
para confirmar allí su instalación.
**Recordar más tarde** aplaza el aviso 24 horas. Puedes volver a abrirlo en
**Ajustes → Actualizaciones**. El **Registro de cambios** también está en los
ajustes de la webapp de escritorio. Android exige autorizar una vez la
instalación desde Finanzas y confirmar cada actualización. La v1.0.0 sirve como
instalación inicial manual en móvil y reloj.

---

## 🧱 Arquitectura

Estructura **feature-first**; la capa de datos son repositorios sobre Isar expuestos como
providers de Riverpod.

```
lib/
  main.dart      # main + quickAddMain + paymentIngestMain + wearBridgeMain
  main_web.dart  # entrypoint de la webapp de escritorio
  app.dart       # MaterialApp.router + color dinámico + ciclo de vida (sync/backup/pagos)
  core/
    db/          # IsarService (apertura + esquemas), migraciones, isarProvider
    money/       # Money: parseo y formateo sobre int de céntimos
    sync/        # contrato Syncable (uuid/updatedAt/deletedAt) + sellado
    planning/    # matemática pura de objetivos
    notifications/ router/ theme/ icons/ platform/
  data/
    models/      # 9 colecciones Isar + enums.dart
    repositories/# un repo por modelo + providers
    report_*.dart, backup_service.dart, seed_service.dart
  features/
    dashboard/ movements/ accounts/ categories/ receipts/ reports/ payments/
    notifications/ backup/ sync/ security/ settings/ quick_add/ wear/ web/
  shared/widgets/

android/
  app/            # APK móvil Flutter + receptor Data Layer/engine Wear headless
  wear/           # APK Wear OS nativo: Compose, DataStore y cliente Data Layer
```

### Invariantes del proyecto

1. **Dinero en enteros.** Todo importe es `int` de céntimos (`amountCents`, `totalCents`,
   `nominalCents`…). `Money` (`lib/core/money/money.dart`) centraliza parseo y formato.
   Los tipos de interés van en **puntos básicos** (`3,75 % → 375`).
2. **Enums por nombre.** Se persisten con `@Enumerated(EnumType.name)`; para leerlos usa
   `enumByName()` (con fallback) y nunca `.byName()`, que lanza.
3. **Borrado suave.** Las entidades sincronizables no se borran: se marcan con `deletedAt`
   y toda lectura filtra `deletedAt == null`.
4. **Nada se pierde en silencio.** Ni en la sincronización (los conflictos los decide una
   persona) ni en los errores: se propagan a la interfaz en vez de tragarse con `catch (_)`.
5. **Móvil y webapp van juntos.** Si una funcionalidad existe en los dos sitios, se
   actualiza en los dos en el mismo commit.

---

## 🔒 Datos y privacidad

- Todos los datos viven en el dispositivo (Isar). **No hay backend ni cuentas de usuario.**
- El OCR de tickets se ejecuta **on-device** (ML Kit): las fotos no salen del móvil.
- La copia de seguridad automática de Android está **desactivada** (`allowBackup="false"`)
  para que el sistema no suba la base de datos —con los tokens de sincronización— sin
  consentimiento. Sacar datos del móvil es siempre una acción explícita: export JSON,
  copia a Nextcloud/Drive o sincronización LAN.
- Para elegir qué sincronizar, actualiza ambos móviles. Por defecto está todo marcado.
  Desmarcar una opción conserva los datos locales. Al reactivarla se recuperan los
  cambios pendientes y se aplican los ajustes elegidos del principal. Si desactivas
  cuentas o categorías, también se pausan las opciones que las necesitan.
  Esta selección solo afecta al intercambio entre móviles. La web sigue accediendo
  a los datos del principal y el reloj mantiene su propia conexión.
- El tráfico de sincronización y de la webapp es **HTTP plano dentro de la red local**,
  protegido por token de emparejamiento (pendiente TLS autofirmado).
- Peticiones a internet: solo las que tú actives (Nextcloud / Google Drive).

---

### Validación de copias

Las copias de las versiones 1 a 3 se comprueban antes de importar. Una copia dañada o incompleta deja los datos actuales intactos.

### Historial de Drive y Nextcloud

En Ajustes → Copias de seguridad puedes elegir cuántas copias conservar. El valor **0** conserva todas. Cada subida se descarga una vez para comprobar que coincide con los datos exportados. Ten en cuenta este consumo adicional de red si desactivas la opción de usar solo Wi-Fi.

La limpieza automática respeta las exportaciones manuales y los archivos con fechas posteriores a la copia recién creada. Si no se puede verificar la subida o hay dudas sobre el listado, se conserva el historial y se indica el motivo en Ajustes.

### Recuperación local

Al restaurar desde un archivo, Drive o Nextcloud, compara los recuentos antes de confirmar. En Ajustes → Copias de seguridad → Recuperación local puedes tocar el último respaldo para restaurarlo o eliminarlo con la papelera. Solo se conserva uno. Las fotos permanecen en su ubicación original.

### Adopción de datos

Al borrar y emparejar, se descarga y valida primero el contenido del principal. Puedes comparar las cantidades y cancelar. Se conserva un respaldo local con la memoria de comercios.

### Sincronización después de actualizar

Actualiza ambos móviles. Se mantiene el emparejamiento y la primera sincronización compara todos los datos seleccionados. Si los dos móviles han editado un registro, el principal te pide elegir. Si la conexión se corta, vuelve a sincronizar para retomar la sesión. Los cambios hechos durante la revisión, incluidos los gastos de Wear, quedan pendientes para el siguiente intercambio.

Después de restaurar, sincroniza una vez a mano para reactivar los intentos automáticos. Si un formulario web quedó desactualizado, actualiza la lista y revisa los cambios antes de guardar.

## 📚 Más documentación

- **[CLAUDE.md](CLAUDE.md)** — guía técnica larga: decisiones de diseño, detalles de cada
  fase (sync, webapp, notificaciones, OCR, pagos, copias, informes) y las trampas de cada
  una. Es la referencia de fondo para tocar el código.
- **[AGENTS.md](AGENTS.md)** — arranque rápido para un agente de IA (Codex, Claude Code…)
  o una persona que retome el proyecto: estado actual, flujo de trabajo, invariantes,
  errores típicos y trabajo pendiente.

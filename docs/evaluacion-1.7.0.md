# Evaluación de Finanzas 1.7.0

**19 de diciembre de 2026 · Android, web y Wear OS · main · 2d5f8e8 · build 10013**

La prioridad es que cada apunte se conserve, se contabilice una vez y aparezca en el periodo correcto. Publicaría primero una corrección de restauración y sincronización. Después abordaría pagos, saldos y privacidad. La primera función nueva que añadiría sería una previsión de saldo disponible hasta la próxima nómina.

> Evaluación histórica de la versión 1.7.0. El estado actual de los hallazgos se recoge en la [hoja de ruta](fases.md).

## Qué hacer mientras se corrige

- Conservar una copia independiente antes de importar o emparejar con borrado. Comprobar que el fichero contiene las cuentas y los movimientos esperados. Una extensión JSON válida por sí sola no acredita una copia de Finanzas.
- Si hay una revisión de sincronización abierta, terminarla antes de editar en el vinculado. Comprobar los últimos movimientos en ambos móviles si entraron pagos automáticos durante la revisión.
- Revisar compras repetidas del mismo importe y comercio. Evitar por ahora la reasignación masiva de transferencias a su cuenta de destino.
- Para enseñar la app con el ojo cerrado, evitar Tickets en el móvil y Objetivos en la web. Ambas vistas revelaron cifras en pruebas.

## Alcance y resultados

| Comprobación | Resultado |
| --- | --- |
| Flutter 3.47.4 y Dart 3.13.3 | 337 pruebas existentes superadas en 47 archivos |
| Gradle con JDK 17 y ejecución forzada de los tests de depuración | 8 pruebas de Wear y 16 del actualizador superadas. El módulo Android del móvil informa `NO-SOURCE` |
| Compilación web con `lib/main_web.dart` | Correcta en una carpeta temporal. Sin sustituir el ZIP empaquetado |
| Análisis de Flutter sin descargar dependencias | 34 advertencias, 32 avisos informativos y 0 errores. El comando estricto termina con incidencias. La integración continua tolera advertencias y avisos |
| Diagnóstico adicional | 23 casos reproducidos. Comprueban el comportamiento actual, incluidos los defectos. Una corrección debería cambiar esas expectativas |

Revisé el código y los flujos principales, con datos ficticios, bases Isar temporales, dos instancias para sincronización, HTTP local y pruebas de widgets. Simulé el canal de notificaciones y el mensaje de edición del reloj. La prueba web en Brave quedó en la carga. Para medir Objetivos usé el motor de widgets de Flutter con el acceso a la preferencia AMOLED del navegador sustituido en una copia temporal.

No probé un móvil o reloj físicos, una cuenta real de Drive o Nextcloud, fotografías de cámara con ML Kit, una instalación de APK ni una actualización completa entre versiones. La revisión no mide la frecuencia de los fallos en producción. El análisis incluye el cambio local previo en `analysis_options.yaml`. No se modificó el código de la aplicación.

## P0 · Evitar pérdida de datos

### 01. Una importación vacía sustituye los datos

Con una cuenta y un gasto de 15 €, `importJson('{}')` terminó correctamente y dejó ambas colecciones a cero. La interfaz pide confirmación antes de elegir el fichero. El importador interpreta cada lista ausente como vacía. La misma función sirve para restaurar desde la nube. El problema afecta a objetos JSON sintácticamente válidos que no son copias completas.

**Corrección y prueba.** Validar versión, estructura mínima por versión, tipos, identificadores y referencias antes de sustituir datos. Conservar compatibilidad con las copias antiguas. Mostrar fecha y recuentos después de elegir el fichero, ofrecer una copia previa y exigir que una importación inválida deje la base intacta.

Código en `lib/data/backup_service.dart:65-96,131`, `lib/features/settings/settings_screen.dart:307-327` y `lib/features/backup/backup_scheduler_service.dart:191`.

### 02. La sincronización puede sobrescribir cambios y omitir altas

Con dos bases Isar, el vinculado envió una cuenta. Antes de concluir la sesión cambié el nombre y añadí un gasto de 7 € en el vinculado. Al aplicar la respuesta volvió el nombre anterior. El gasto siguió en el vinculado, faltaba en el principal y el siguiente envío incremental estaba vacío. Se reprodujo intercalando operaciones en el motor, sin depender de un desfase entre relojes.

**Corrección y prueba.** Guardar qué revisión local se envió por entidad. Verificarla de nuevo dentro de la transacción que aplica la respuesta. Retener los cambios posteriores y someter las colisiones a revisión. Avanzar solo hasta el último cambio local confirmado. Comprobar también la edición en el principal durante la revisión y las respuestas perdidas.

Código en `lib/features/sync/sync_service.dart:309-334`, `lib/features/sync/net/lan_sync_server.dart:115-130` y `lib/features/sync/sync_engine.dart:51-103,198-233`.

## P1 · Importes, privacidad e integridad

Los números identifican casos de diagnóstico. La última columna indica el resultado exigible al corregirlos. Las rutas parten de `lib/` salvo donde se indica Android.

| Caso | Resultado observado | Corrección verificable y ubicación |
| --- | --- | --- |
| 03 · Pagos automáticos | Dos compras de 23,45 € en el mismo comercio a las 08 y las 17 h con tarjetas distintas generaron un solo gasto. | Distinguir la repetición del mismo aviso de una segunda compra. Usar hora, tarjeta y cuenta, incluir revisión para coincidencias dudosas y conservar la deduplicación móvil/reloj. Revisar tanto la huella como el segundo detector en `features/payments/payment_ingest_service.dart:78-95,126-138,208` y `features/receipts/duplicate_detector.dart:9`. |
| 04 · Rotación de copias | Al conservar una copia, con una automática válida y `finanzas_backup_manual.json`, el algoritmo eligió borrar la automática. Se probó la selección, sin borrar archivos remotos. | Reconocer solo nombres automáticos con fecha UTC válida y separar las copias manuales. Probar también el caso de nombres ajenos que se ordenan antes. `features/backup/backup_retention.dart:30-45`. |
| 05 · Cuentas eliminadas | Una cuenta eliminada con 900 € iniciales volvió a aparecer con 900 € en los datos de saldos que usan PDF y Excel. | Filtrar `deletedAt` antes de listar y calcular saldos. Separar las búsquedas históricas de las cuentas mostrables. `data/report_service.dart:223-241,290-296` y `data/repositories/account_repository.dart:111`. |
| 06 · Recurrentes huérfanas | Tras eliminar la cuenta, una regla de luz generó un gasto de 30 € contra su identificador. | Pausar las reglas afectadas y mostrar el motivo. Validar el origen para gastos e ingresos y distinguir referencias pendientes de sincronización. `data/repositories/recurring_repository.dart:58-104`. |
| 07 · Fin de mes | Una mensualidad del 31 de enero de 2026 pasa al 3 de marzo en el móvil. La web prevé el 28 de febrero. | Compartir la regla de calendario entre generación, avisos y previsión. Recomiendo ajustar al último día válido y recuperar el día original en marzo. Incluir 29 de febrero. `data/models/recurring_rule.dart:71` y `features/web/analytics/recurring_timeline.dart:18`. |
| 08 · Saldo de Inicio | Al cambiar el saldo inicial de 0 a 450 €, la cuenta devolvió 450 € y el total almacenado por Riverpod siguió a cero hasta invalidarlo. | Observar las cuentas en total y subtotales. Probar altas, archivado, saldo inicial y nuevas cuentas de objetivos sin refrescar. `features/dashboard/dashboard_providers.dart:12-55`. |
| 09 · Transferencias en lote | Mover el origen de una transferencia A → B de 30 € a B creó B → B. El saldo de B perdió el incremento de 30 €. | Validar todo el lote antes de escribir y explicar qué filas impedirían el cambio. `data/repositories/transaction_repository.dart:159` y `features/movements/movements_screen.dart:302`. |
| 10 · Cobro aplazado en lote | Al elegir la misma cuenta tras activar el aplazamiento, un gasto histórico del 31 de enero pasó al 1 de febrero. | Si la cuenta no cambia, conservar la fecha de cobro. Aplicar la misma regla en la API web. `data/repositories/transaction_repository.dart:90-108,159-178`. |
| 11 · Edición desde Wear | Al editar el concepto de un gasto de las 17.45 h, la fecha enviada por el reloj lo situó a medianoche. Si se activó el aplazamiento después de crear el gasto, el cobro pasó al mes siguiente. | Conservar el instante original cuando el usuario no cambie el día. `android/wear/src/main/kotlin/com/example/finanzas/wear/WearModels.kt:147,263` y `features/wear/wear_command_service.dart:324-341`. |
| 12 · Cuenta de un ticket | Exportar y restaurar un ticket de la cuenta B dejó su `accountId` vacío. El editor usa entonces la primera cuenta disponible y puede reasignar el gasto al guardar. | Incluir la cuenta en ambos mapeos y, para copias antiguas, consultar el movimiento vinculado antes de proponer otra. `data/backup_service.dart:318-340` y `features/receipts/receipt_scan_screen.dart:93-101,262-274`. |
| 13 · Privacidad en Tickets | Con importes ocultos, el widget mostró 12,34 € dos veces, en el ticket y en el ranking de comercios. | Usar `MoneyText` y comprobar que la cifra tampoco aparezca en textos accesibles. `features/receipts/receipts_screen.dart:175,211`. |
| 14 · Privacidad en Objetivos web | Con el ojo cerrado y 1200 px, la tarjeta mostró la cuota necesaria y el simulador reveló el importe pendiente. | Ocultar también etiquetas, cuota, texto de planificación y valor del deslizador. `features/web/pages/web_goals_page.dart:188-190,263-297`. |
| 15 · Entrada de importes | `1.234` produjo 1,23 € y `1,005` produjo 1,00 €. El primer caso es ambiguo en español. El reloj rechaza más de dos cifras decimales. | Acordar un formato común. Rechazar o pedir aclaración en entradas ambiguas y convertir dígitos en céntimos sin pasar por `double`. `core/money/money.dart:32-61` y `WearModels.kt:350`. |

## P2 · Fechas, filtros y experiencia de uso

Los tres casos de cambio horario se ejecutaron con la zona Europe/Madrid. Para días de calendario conviene operar con año, mes y día, usando UTC para comparar las fechas civiles y hora local para programar avisos.

| Caso | Resultado observado | Corrección verificable y ubicación |
| --- | --- | --- |
| 16 · Depósitos | Del 29 al 30 de marzo de 2026 hay 23 horas. El cálculo contó cero días. Con 10.000 € y 365 puntos básicos, la fórmula de la app debería producir 1 € bruto en ese día. | Contar días naturales y redondear una vez. `features/accounts/deposit_math.dart:26`. |
| 17 · Informes | Para octubre de 2026 con 310 € de gasto, la media diaria resultó 9,68 € porque el cálculo dividió entre 32. | Verificar 10 €/día y comparar periodos de igual número de fechas civiles en web y exportaciones. `data/report_service.dart:352-377` y `features/web/pages/web_reports_page.dart:104-125`. |
| 18 · Gráfica de saldo web | En los cinco días hasta el 27 de octubre, la curva retrocedió a la 1 h en vez de medianoche. Con un gasto de 10 € el día 24 y saldo final de 90 €, mostró 90 € el 23, cuando correspondían 100 €. | Recorrer las fechas civiles y hacer coincidir las claves por día. `features/web/analytics/web_analytics.dart:225-246`. |
| 19 · Ranking de comercios | Tras registrar tickets de 10 y 20 € en el mismo comercio, el proveedor ya cargado siguió devolviendo 10 €. | Derivar el ranking del flujo de tickets. Probar altas, cambios y bajas. `data/repositories/receipt_repository.dart:68`. |
| 20 · Filtro móvil | Al borrar solo el mínimo de 3 € y conservar el máximo de 6 €, el filtro mantuvo el mínimo anterior. | Distinguir entre omitir un campo y asignarle un valor nulo, como en la web. `features/movements/movements_filter_sheet.dart:48-54` y `data/repositories/transaction_repository.dart:45-70`. |
| 21 · Campo de importe y OCR | Montar el campo vacío y actualizarlo con 23 € dejó el texto vacío. El formulario del escáner puede montarse mientras llega el OCR. Se comprobó el campo, sin ejecutar la cámara. | Reflejar el resultado tardío cuando el usuario aún no ha escrito, respetar sus correcciones y verificar que lo visible coincide con lo guardado. `shared/widgets/amount_field.dart:29-41` y `features/receipts/receipt_scan_screen.dart:113-127,317,388`. |
| 22 · Buscador web | El servidor encontró «Cena» por concepto. La búsqueda «Banco» por nombre de cuenta no devolvió nada, aunque la consulta móvil sí encontró el apunte. | Pasar los nombres de cuentas y categorías también desde la API. `features/sync/net/data_api.dart:229-245` y `data/repositories/transaction_repository.dart:193-214,272-290`. |
| 23 · Objetivos en ventana estrecha | A 960 px, pulsar la meta la seleccionó sin abrir el planificador. A 1200 px sí apareció. | Usar un panel inferior o diálogo cuando el contenido disponible tenga menos de 980 px. `features/web/pages/web_goals_page.dart:73-119`. |

## Otros hallazgos por lectura de código

Estos puntos requieren pruebas de integración adicionales. Quedan fuera del recuento de 23 casos.

- **Panel web.** El total utiliza `includeInTotal` y omite la selección explícita de cuentas del móvil. El mes en curso tiene límite inferior y carece de límite superior. Un cargo de fin de mes cobrado el día 1 siguiente puede entrar en el mes anterior. Compartir la selección y usar el intervalo desde el primer día incluido hasta el primer día del mes siguiente excluido. Ver `features/web/pages/web_dashboard_page.dart:44-84`.
- **Al volver a la app.** El arranque materializa recurrentes. La reanudación procesa sincronización, pagos y copias. Conviene actualizar recurrentes, saldos aplazados y periodos al cambiar el día, incluso sin escrituras. Ver `app.dart:98-109` y `main.dart:122-129`.
- **Avisos.** Las altas, ediciones y bajas de recurrentes desde la web no siguen el mismo flujo de reprogramación que el editor móvil. Comprobar también restauraciones y sincronización. Ver `features/sync/net/data_api.dart:299-320` y `features/movements/recurring_editor_screen.dart:109-118`.
- **Copias.** El JSON conserva la ruta de la foto, sin incluir la imagen, y omite preferencias como el diseño web. Explicar el alcance antes de restaurar en otro dispositivo. Exportar todas las colecciones desde una lectura coherente. Mostrar el último error si falla la preparación de una copia automática. Revisar `data/backup_service.dart:31-52,318-340,373-392` y `features/backup/backup_scheduler_service.dart:75-100`.
- **Cola de Wear.** Probar varios resultados que llegan juntos. Cada confirmación lee la lista, la modifica y espera al guardado. Serializar esta operación y comprobar que dos confirmaciones no dejan pendiente una orden ya resuelta. Ver `WearRepository.kt`, métodos `enqueue`, `onDataChanged` y `acceptResult`.
- **Rendimiento.** La lista de recientes y las consultas de movimientos cargan y ordenan el historial en memoria. Los saldos repiten consultas por cuenta. Medir con 10.000 y 100.000 movimientos antes de cambiar índices. Priorizar paginación, búsqueda tras una breve pausa de escritura y cálculo conjunto de saldos. Ver `data/repositories/transaction_repository.dart:180-244` y `features/sync/net/data_api.dart:165-171`.
- **Mantenimiento.** De las 34 advertencias, 32 son retornos de operaciones asíncronas dentro de un bloque de captura, 30 de ellas en la API. Revisar dónde debe atenderse cada error y probar respuestas fallidas. El servidor exterior también tiene manejo de errores. Las dos restantes son importaciones sin uso. Incorporar tests nativos del móvil para colas de pago, reintentos y actualización interrumpida.
- **Privacidad y documentación.** La documentación reconoce HTTP local sin cifrar. Priorizar transporte cifrado, sesiones web revocables por separado y cierre del servidor tras inactividad configurable. Aclarar en el README la consulta diaria de actualizaciones y qué ocurre al guardar fotos en la galería. Son recomendaciones de producto y arquitectura.

## Funciones nuevas, por orden de valor

| Prioridad | Función y primera entrega | Cómo comprobar su utilidad |
| --- | --- | --- |
| 1 | **Disponible hasta cobrar.** Mostrar saldo actual, cargos diferidos, recurrentes y saldo mínimo previsto antes del próximo ingreso. Elegir cuentas y fecha de nómina. | Al tocar la cifra se puede reconstruir el resultado apunte a apunte. No se cuenta dos veces una cuota ya generada ni se suma como efectivo un interés proyectado. |
| 2 | **Bandeja de revisión.** Reunir pagos dudosos, tickets sin vincular y reglas sin cuenta. Ofrecer conservar ambos, vincular, corregir o descartar con deshacer. | Dos cafés iguales pueden conservarse y una misma compra detectada por reloj, móvil y ticket puede quedar en un solo gasto. |
| 3 | **Presupuestos por categoría.** Límite mensual, aviso opcional al 80 % y al 100 %, desglose por subcategoría y arrastre opcional. | La suma coincide con el informe del mes y respeta la fecha de cobro. Cada gasto entra una vez aunque se seleccione la categoría padre. |
| 4 | **Conciliación bancaria por CSV.** Importación local con asignación de columnas, vista previa y sugerencias de coincidencia. | Reimportar el mismo archivo no duplica gastos. El usuario decide las diferencias y puede revertir el lote. |
| 5 | **Recuperación y papelera.** Historial de cambios por dispositivo, restauración de borrados y comprobación de copias sin reemplazar datos. | Se puede recuperar una cuenta con sus relaciones y ver qué se propagará al otro móvil antes de confirmar. |
| 6 | **Gasto dividido.** Un pago con varias categorías y un solo cargo bancario. | La suma de partes coincide al céntimo con el total, también en informes, copia, sincronización y web. |

## Orden de entrega propuesto

1. **Corrección urgente.** Validación y recuperación de copias, rotación y sincronización concurrente. Convertir los casos 01, 02 y 04 en pruebas de regresión que exijan conservar los datos.
2. **Integridad del libro de movimientos.** Detección de duplicados, borrado de cuentas, transferencias, cobros, tickets y privacidad. Probar el mismo historial desde móvil, web y reloj.
3. **Calendario y presentación.** Función común de fechas, pruebas en Madrid y UTC, saldos actualizados al reanudar, filtros y diseño adaptable.
4. **Producto.** Empezar por disponibilidad y revisión de pagos. Posponer las funciones que cambian el esquema de datos hasta comprobar sincronización y restauración en versiones compatibles.

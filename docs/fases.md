# Finanzas · Hoja de ruta

Estado registrado el 20 de diciembre de 2026. Los números de caso remiten a la [evaluación de Finanzas 1.7.0](evaluacion-1.7.0.md), realizada sobre `2d5f8e8`. Sus resultados y referencias de código describen esa versión.

| Fase | Alcance | Estado |
| --- | --- | --- |
| 1 | Protección y recuperación de datos | Implementada y probada localmente. Pendiente de comprobaciones físicas y cierre de versión |
| 2 | Integridad del libro de movimientos | Propuesta pendiente de iniciar |
| 3 | Calendario y presentación | Propuesta pendiente de iniciar |
| 4 | Funciones nuevas | Propuesta pendiente de iniciar |

## Fase 1 · Protección y recuperación de datos

Versión objetivo `1.7.1+10014`. La implementación está en `codex/fase-1-proteccion-datos`, con estos cinco commits.

| Commit | Resultado |
| --- | --- |
| `66dc1d6` | Validar copias v1–v3 y relaciones obligatorias antes de escribir en Isar. Conservar la cuenta del ticket y los ajustes locales. Casos 01 y 12 |
| `1896ac7` | Previsualizar recuentos en restauraciones manuales y en la nube, proteger el reemplazo con una transacción y permitir recuperar o borrar el último respaldo local |
| `95b02e1` | Validar y comparar los datos del principal antes de adoptar. Conservar el vínculo y el respaldo con la memoria de comercios |
| `46832d7` | Comparar contenido por UUID, revisar conflictos y reintentar sesiones con acuse persistido. Proteger formularios y lotes web frente a ediciones concurrentes. Caso 02 |
| `3c368ec` | Verificar subidas de Drive y Nextcloud, filtrar nombres automáticos válidos y conservar la opción de retención ilimitada. Caso 04 |

Pasaron 369 pruebas Flutter, incluidas las de HTTP local con dos bases Isar. También pasaron 8 pruebas nativas de Wear OS y 16 del actualizador. El módulo Android del móvil informa `NO-SOURCE`. Compiló la webapp. El analizador indicó 2 advertencias y 31 avisos informativos preexistentes.

Para cerrar la versión queda comprobar con dos móviles y un reloj físicos y con cuentas reales de Drive y Nextcloud. Incluir actualización desde v1, recuperación local y sincronización manual tras restaurar. La revisión de esta fase dejó la publicación, el tag y la distribución de APK para el cierre. El respaldo local reside en la misma base Isar y las fotos permanecen en su almacenamiento original.

## Fase 2 · Integridad del libro de movimientos

| Prioridad propuesta | Trabajo | Criterio de aceptación |
| --- | --- | --- |
| Alta | Detección de pagos duplicados entre móvil, reloj y tickets · caso 03 | Dos compras iguales e independientes se conservan. Un mismo aviso repetido genera un solo gasto. Las coincidencias dudosas se pueden revisar |
| Alta | Cuentas borradas en saldos e informes y recurrentes sin cuenta válida · casos 05 y 06 | Una cuenta eliminada queda fuera de totales e informes. Una regla sin origen válido se pausa con un motivo visible |
| Alta | Transferencias en lote, fecha de cobro y edición desde Wear · casos 09–11 | Rechazar el lote si crea una transferencia a la misma cuenta. Conservar día, hora y fecha de cobro si la edición no los afecta |
| Alta | Privacidad en Tickets y Objetivos web · casos 13 y 14 | El modo privacidad cubre cifras, cuotas, el simulador y sus textos accesibles |
| Por definir | Formato de entrada de dinero · caso 15 | Acordar cómo tratar entradas ambiguas y convertir dígitos en céntimos de forma coherente en móvil, web y reloj |

Usar un historial de prueba común y comparar resultados de móvil, web y Wear. Incorporar el caso de confirmaciones simultáneas de la cola de Wear cuando se trabaje en pagos y reintentos. La pérdida de la cuenta del ticket durante restauración, caso 12, ya está cubierta en la fase 1.

## Fase 3 · Calendario y presentación

| Trabajo | Criterio de aceptación |
| --- | --- |
| Calendario compartido en recurrentes, avisos y previsión web · caso 07 | Una regla del día 31 utiliza el último día de febrero y recupera el 31 en marzo. Incluir años bisiestos |
| Cómputo de fechas civiles en intereses, informes y gráfica web · casos 16–18 | El cambio de hora no altera el número de días. Cubrir Europe/Madrid y UTC |
| Totales, tarjetas y ranking reactivos · casos 08 y 19 | Los cambios en cuentas y tickets se ven sin recargar. Verificar los periodos del panel y el cambio de día al reanudar |
| Búsqueda, filtros y OCR · casos 20–22 | Quitar un límite conserva el otro. La búsqueda web coincide con el móvil. El OCR tardío actualiza el importe cuando el usuario aún no lo ha editado |
| Objetivos web adaptables · caso 23 | El planificador se abre y se puede usar también a 960 px |
| Reprogramación de avisos | Verificar altas, cambios y bajas de recurrentes desde web y sincronización, además del cambio de día |

## Fase 4 · Funciones nuevas

El orden procede de la evaluación. Empezar por disponibilidad y revisión de pagos. Antes de ampliar el esquema para otras funciones, verificar que sincronización y restauración soportan el cambio.

1. **Disponible hasta cobrar.** Previsión por cuentas y fecha de nómina. Desglosar cargos diferidos y recurrentes sin contar dos veces cuotas ya generadas.
2. **Bandeja de revisión.** Pagos dudosos, tickets sin vincular y reglas sin cuenta. Permitir conservar ambas compras, vincular, corregir y deshacer.
3. **Presupuestos por categoría.** Límites mensuales, avisos opcionales y desglose de subcategorías conciliado con informes.
4. **Conciliación bancaria por CSV.** Asignación de columnas, vista previa, sugerencias de coincidencia y reversión del lote. La reimportación conserva un solo ejemplar de cada movimiento.
5. **Papelera e historial de cambios.** Recuperar registros y sus relaciones y previsualizar la propagación. Amplía el respaldo único de la fase 1.
6. **Gasto dividido.** Varias categorías para un solo cargo bancario, conservando el total en céntimos en informes, copias, sincronización y web.

Los hallazgos transversales de rendimiento, transporte LAN, privacidad y mantenimiento siguen en la [evaluación original](evaluacion-1.7.0.md). Conviene abrirlos como trabajos independientes según el alcance que se acuerde.

## Continuar en otro chat

Abre el proyecto Finanzas y usa una indicación como «Lee `AGENTS.md` y `docs/fases.md` y prepara la fase 2». Comprueba la rama, el estado del árbol y qué commits están integrados antes de editar. La fase 1 dejó una modificación local del usuario en `analysis_options.yaml` fuera de sus commits. Actualiza esta hoja al iniciar o cerrar una fase, con los commits, resultados y comprobaciones pendientes.

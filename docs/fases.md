# Finanzas · Hoja de ruta

Estado registrado el 20 de diciembre de 2026. Los números de caso remiten a la [evaluación de Finanzas 1.7.0](evaluacion-1.7.0.md), realizada sobre `2d5f8e8`. Sus resultados y referencias de código describen esa versión.

| Fase | Alcance | Estado |
| --- | --- | --- |
| 1 | Protección y recuperación de datos | [Estable v1.7.1](https://github.com/hectorruz/finanzas/releases/tag/v1.7.1) publicada en GitHub |
| 2 | Integridad del libro de movimientos | [Beta v1.8.0-beta.1](https://github.com/hectorruz/finanzas/releases/tag/v1.8.0-beta.1) para pruebas físicas antes de integrar |
| 3 | Calendario y presentación | Propuesta pendiente de iniciar |
| 4 | Funciones nuevas | Propuesta pendiente de iniciar |

## Fase 1 · Protección y recuperación de datos

Versión estable `1.7.1+10014` integrada en `main` (`92cf7db`). Se han comprobado firma y SHA-256 de los dos APK publicados. La implementación incluye estos cinco commits.

| Commit | Resultado |
| --- | --- |
| `66dc1d6` | Validar copias v1–v3 y relaciones obligatorias antes de escribir en Isar. Conservar la cuenta del ticket y los ajustes locales. Casos 01 y 12 |
| `1896ac7` | Previsualizar recuentos en restauraciones manuales y en la nube, proteger el reemplazo con una transacción y permitir recuperar o borrar el último respaldo local |
| `95b02e1` | Validar y comparar los datos del principal antes de adoptar. Conservar el vínculo y el respaldo con la memoria de comercios |
| `46832d7` | Comparar contenido por UUID, revisar conflictos y reintentar sesiones con acuse persistido. Proteger formularios y lotes web frente a ediciones concurrentes. Caso 02 |
| `3c368ec` | Verificar subidas de Drive y Nextcloud, filtrar nombres automáticos válidos y conservar la opción de retención ilimitada. Caso 04 |

Pasaron 369 pruebas Flutter, incluidas las de HTTP local con dos bases Isar. También pasaron 8 pruebas nativas de Wear OS y 16 del actualizador. El módulo Android del móvil informa `NO-SOURCE`. Compiló la webapp. El analizador indicó 2 advertencias y 31 avisos informativos preexistentes.

Queda comprobar con dos móviles y un reloj físicos y con cuentas reales de Drive y Nextcloud. Incluir actualización desde v1, recuperación local y sincronización manual tras restaurar. El respaldo local reside en la misma base Isar y las fotos permanecen en su almacenamiento original.

## Fase 2 · Integridad del libro de movimientos

Implementación en `codex/fase-2-integridad-movimientos`, desde `92cf7db`. La beta `1.8.0-beta.1+10015` incluye la fase 1. Haz una copia antes de instalar manualmente los APK del móvil y el reloj.

Desde esta fase, publicar primero una beta numerada de cada fase y esperar la validación del autor antes de integrar en `main`. Cada beta y cada estable requieren un número de compilación nuevo. La estable `1.8.0` deberá superar el último número usado en pruebas. Ver [proceso de publicación](../README.md#ci).

| Commit | Resultado |
| --- | --- |
| `be61953` | Caso 03. Huella por aviso, revisión local sin mover el saldo, detector compartido de tickets, acuses persistentes y cola de Wear serializada |
| `d1cb498` | Casos 05 y 06. Saldos e informes sin cuentas eliminadas, pausa por borrado o archivo y confirmación de fecha al reactivar. Las referencias en tránsito esperan la cuenta por UUID |
| `b7ff56b` | Casos 09–11. Lotes atómicos con filas conflictivas, conservación del cobro y de la hora al editar desde Wear |
| `644333c` | Casos 13 y 14. Importes y textos accesibles protegidos en Tickets y Objetivos web. Simulador desactivado al ocultar importes |
| `1a6dd47` | Caso 15. Entrada exacta de céntimos en las tres plataformas, miles con decimales explícitos y rechazo de entradas ambiguas |

**Comprobaciones locales.** Pasaron 390 pruebas Flutter, 1 nativa del móvil, 11 de Wear y 18 del actualizador con JDK 17. Se regeneró Isar y compiló la webapp. El análisis conserva las 2 advertencias por importaciones sin uso y los 31 avisos informativos de partida. La prueba de historial común en `web_api_test.dart` contrasta el repositorio móvil, la API HTTP y los comandos y el snapshot de Wear. El caso 12 continúa cubierto por las pruebas de restauración.

**Comprobaciones pendientes.** En móvil y reloj físicos, repetir una notificación reflejada con el lector en segundo plano, hacer dos compras independientes, revisar una coincidencia tras reiniciar y confirmar varias órdenes tras recuperar la conexión. Verificar la pausa y reactivación con dos móviles vinculados, los informes exportados y la privacidad con TalkBack y lector de pantalla en el navegador. Si una regla espera su cuenta de origen, completar la sincronización antes de exportar una copia. La publicación estable de la fase 2 queda pendiente.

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

Abre el proyecto Finanzas y usa una indicación como «Lee `AGENTS.md` y `docs/fases.md` y prepara la fase 3». Comprueba la rama, el estado del árbol y qué commits están integrados antes de editar. El ajuste local de `analysis_options.yaml` quedó incorporado en `92cf7db`. Actualiza esta hoja al iniciar o cerrar una fase, con los commits, resultados y comprobaciones pendientes.

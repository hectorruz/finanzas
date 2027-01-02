# Registro de cambios

## v1.9.0

- En escritorio, elige una categoría principal para ver sus subcategorías a la derecha. Puedes plegar y desplegar ramas tanto en el móvil como en la web.
- En PDF y Excel puedes elegir «Gasto por categoría» por separado de «Balance». Tus informes guardados conservan la selección anterior.
- Los informes y la comparativa web usan las cuentas del listado. Las archivadas solo se incluyen si activas esa opción. Puedes quitar del filtro las cuentas que ya no están disponibles.
- Las recurrentes recuperan el día elegido después de los meses cortos. Los intereses, las medias diarias y la gráfica web cuentan días naturales incluso cuando cambia la hora. Actualiza ambos móviles vinculados para compartir el mismo calendario.
- Inicio actualiza saldos y periodos al cambiar el día. La web detecta cambios del móvil y permite buscar por cuenta o categoría. Los avisos se reprograman al editar por web o sincronizar.
- El lector de pagos distingue compras independientes de avisos repetidos y deja las coincidencias dudosas para revisión. Al archivar o eliminar una cuenta se pausan sus reglas recurrentes.
- Las ediciones conservan la hora y la fecha de cobro también desde Wear OS. El móvil, la web y el reloj avisan de importes ambiguos como 1.234. Puedes escribir 1234 o 1.234,00.
- El modo privacidad protege los importes de tickets, comercios y el simulador de objetivos web. El planificador se adapta a ventanas estrechas y el escáner de tickets respeta el importe que hayas escrito.

## v1.9.0-beta.1

- Las recurrentes mensuales y anuales se ajustan al último día del mes cuando falta el día elegido y lo recuperan cuando vuelve a existir. Móvil, avisos y previsión web usan la misma regla.
- El interés, las medias diarias de informes y la gráfica web cuentan días naturales, también al cambiar la hora.
- Inicio actualiza saldos y periodos al cambiar el día. El ranking sigue los cambios de tickets y la web detecta cambios del móvil mientras está conectada.
- La búsqueda web encuentra nombres de cuentas y categorías. En el móvil puedes quitar un límite de importe y conservar el otro. El OCR rellena el importe si todavía no lo has editado.
- El planificador de objetivos aparece en un diálogo cuando la ventana web es estrecha. Los avisos se reprograman tras editar por web o sincronizar.
- Beta acumulativa para probar móvil y reloj. Haz una copia y actualiza ambos móviles vinculados antes de probar el calendario compartido.

## v1.8.0-beta.1

- Beta de la fase 2. Haz una copia antes de instalar. Actualiza manualmente el móvil y el reloj con sus APK respectivos. Para volver al canal estable sin desinstalar tendrás que esperar a la versión 1.8.0 o posterior con un número de compilación mayor.
- El lector de pagos distingue compras independientes y avisos repetidos. Las coincidencias dudosas quedan en el móvil para revisar sin afectar al saldo.
- Las cuentas eliminadas dejan de aportar saldo a los informes. Al archivar o eliminar una cuenta se pausan sus reglas recurrentes hasta revisar la cuenta y la próxima fecha.
- Se rechazan los lotes con transferencias a la misma cuenta. Las ediciones conservan el cobro y la hora originales cuando corresponde, también desde Wear OS.
- El modo privacidad oculta importes en tickets y comercios del móvil y en el simulador de objetivos de la web.
- Móvil, web y reloj rechazan importes ambiguos como 1.234. Escribe 1234 o 1.234,00.

## v1.7.1

- Se rechazan copias incompletas antes de reemplazar datos y se conserva la cuenta del ticket al restaurar.
- La restauración muestra una comparación y conserva un respaldo local recuperable, independiente de la nube.
- El emparejamiento con borrado descarga y comprueba los datos antes de sustituirlos.
- El protocolo móvil v2 conserva las ediciones simultáneas y permite reanudar una sesión interrumpida. Actualiza ambos móviles. Tras restaurar, sincroniza manualmente.
- Los formularios y las ediciones en lote de la web avisan si han cambiado los registros.
- Drive y Nextcloud comprueban cada subida antes de borrar copias antiguas. Se conservan las exportaciones manuales. Elige 0 para mantener todo el historial.

## v1.7.0

- Los objetivos pueden tener una cuenta independiente cuyo saldo marca el progreso. Las transferencias recurrentes ajustan la última cuota y se pausan al completar el objetivo.
- Se corrigió un fallo que hacía que el móvil descargara la APK de Wear OS aunque no hubiera ningún reloj vinculado.
- Se corrigió un fallo que dejaba instaladores antiguos en el móvil y en el reloj después de actualizar Finanzas.

## v1.6.0

- En Sincronización Wi-Fi → Qué sincronizar puedes elegir secciones completas o ajustar 59 opciones por separado. Actualiza ambos móviles para usar esta función.
- Solo se comparte lo que permitan ambos móviles. Al desmarcar una opción conservas los datos locales y al reactivarla recuperas los cambios pendientes.
- Antes de borrar los datos al emparejar, Finanzas comprueba el PIN y que ambos móviles permitan sincronizar todas las colecciones.

## v1.5.0

- Se corrigió el aviso de actualización que podía quedarse en «Descargando». Finanzas recupera y verifica las descargas completadas aunque Android omita el aviso de fin.

## v1.4.0

- El móvil vinculado adopta los ajustes del principal, incluidos los subtotales y la detección de pagos. Cada móvil conserva su modo claro u oscuro.
- Se corrigió el actualizador de Android. El teléfono solo ofrece instalar su propio APK y envía el de Wear OS al reloj vinculado. Las actualizaciones se pueden descargar por Wi-Fi o datos móviles.

## v1.3.1

- Finanzas muestra un aviso con los cambios antes de descargar la actualización del móvil. Puedes actualizar por Wi-Fi o pedir otro aviso en 24 horas.
- Las notas siguen visibles durante la descarga. Puedes consultar todas las versiones desde Ajustes, también en la webapp de escritorio.

## v1.2.4

- Los informes muestran desgloses por categorías y subcategorías.

## v1.2.3

- Los gastos con cargo diferido se descuentan el día natural siguiente, incluidos los fines de semana.

## v1.2.2

- La sincronización evita duplicar los gastos generados por movimientos recurrentes.

## v1.2.1

- La comprobación diaria de actualizaciones se ejecuta aunque Android adelante unos minutos el trabajo programado.

## v1.2.0

- Las cuentas pueden descontar los gastos el siguiente día hábil.

## v1.1.1

- Se corrigió la configuración de Google Drive para conectar las copias de seguridad.

## v1.1.0

- La compañera de Wear OS puede capturar notificaciones de pago del reloj y enviarlas al móvil.

## v1.0.0

- Se añadió la app de Wear OS para registrar movimientos desde el reloj y la búsqueda de actualizaciones firmadas para ambos dispositivos.
- Se añadió la sincronización entre móviles por Wi-Fi local y una webapp de escritorio servida desde el teléfono.
- Se ampliaron los informes PDF y Excel y se añadió la automatización de movimientos recurrentes, la lectura de pagos y las copias en la nube.
- Se añadieron los depósitos y las Letras del Tesoro, además de mejoras en el escaneo de tickets y en el acceso rápido.

## v0.1.2

- Se corrigió la compilación en Android al actualizar el SDK del proyecto.

## v0.1.1

- Se añadieron las cuentas de inversión, el saldo inicial a cero, un inicio interactivo y la navegación por deslizamiento.

## v0.1.0

- Se añadieron subcuentas y subcategorías anidadas.
- La aplicación permite registrar ingresos, gastos y transferencias, gestionar tickets y generar informes PDF y Excel.
- Se incorporaron el bloqueo por credencial del dispositivo, la privacidad de importes, los objetivos y el alta rápida.

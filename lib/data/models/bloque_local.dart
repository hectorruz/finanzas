import 'package:isar_community/isar.dart';

part 'bloque_local.g.dart';

/// Solo en esta instalación. El respaldo y las sesiones pueden superar el
/// tamaño máximo de un objeto Isar y deben confirmarse junto con los datos.
@Collection(accessor: 'bloquesLocales')
class BloqueLocal {
  Id id = Isar.autoIncrement;

  @Index()
  late String clave;
  late int orden;
  late List<byte> contenido;
}

import '../model/entity_change.dart';

/// Contrato de red del sync LAN. El transporte es HTTP plano sobre la red local:
/// **no va cifrado**, así que toda petición (menos el emparejamiento) exige el
/// token de emparejamiento en la cabecera `Authorization: Bearer <token>`. En
/// una red doméstica es aceptable; queda la puerta abierta a TLS autofirmado.
class SyncProtocol {
  static const int defaultPort = 8422;

  /// Emparejamiento: sin token, autenticado por PIN de 6 dígitos.
  static const pairPath = '/pair';
  static const movilPath = '/pair/v2';
  static const version = 2;
  static const actualizar =
      'Actualiza Finanzas en ambos móviles para sincronizar.';

  static const seleccionPath = '/sync/v2/selection';
  static const acusePath = '/sync/v2/ack';

  /// El vinculado envía su changelog; el admin abre una sesión de revisión.
  static const changelogPath = '/sync/v2/changelog';

  /// El vinculado sondea el estado de la sesión hasta que el admin confirma.
  static String sessionPath(String id) => '/sync/v2/session/$id';

  static const authHeader = 'authorization';
  static String bearer(String token) => 'Bearer $token';
  static String? tokenFromHeader(String? header) {
    if (header == null) return null;
    const p = 'Bearer ';
    return header.startsWith(p) ? header.substring(p.length) : header;
  }
}

/// Estado de una sesión de sincronización vista por el vinculado.
enum SyncSessionStatus { pending, ready, rejected }

// --- Serialización de payloads ---

Map<String, dynamic> encodePairRequest({
  required String pin,
  required String deviceId,
  required String displayName,
}) =>
    {'pin': pin, 'deviceId': deviceId, 'displayName': displayName};

Map<String, dynamic> encodePairResponse({
  required String token,
  required String deviceId,
  required String displayName,
}) =>
    {'token': token, 'deviceId': deviceId, 'displayName': displayName};

Map<String, dynamic> encodeChangelogRequest({
  required String deviceId,
  required List<EntityChange> changes,
}) =>
    {
      'deviceId': deviceId,
      'changes': changes.map((c) => c.toJson()).toList(),
    };

List<EntityChange> decodeChanges(dynamic raw) => (raw as List).map((e) {
      final fila = (e as Map).cast<String, dynamic>();
      if (!SyncCollection.values.any((c) => c.name == fila['collection']) ||
          (fila['uuid'] as String).isEmpty) {
        throw const FormatException('Entidad de sincronización desconocida.');
      }
      return EntityChange.fromJson(fila);
    }).toList();

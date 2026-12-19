import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model/entity_change.dart';
import '../descarga_inicial.dart';
import 'sync_protocol.dart';

class PairResult {
  PairResult(
      {required this.token, required this.deviceId, required this.displayName});
  final String token;
  final String deviceId;
  final String displayName;
}

class ChangelogResult {
  ChangelogResult({required this.sessionId, required this.summary});
  final String sessionId;
  final Map<String, int> summary;
}

class SessionResult {
  SessionResult({
    required this.status,
    this.authoritative,
    this.newWatermark,
    this.settings,
  });
  final SyncSessionStatus status;
  final List<EntityChange>? authoritative;
  final DateTime? newWatermark;
  final Map<String, dynamic>? settings;
}

/// Cliente HTTP del vinculado hacia el servidor del admin en la LAN.
class LanSyncClient {
  LanSyncClient(
      {required this.host, required this.port, this.token, http.Client? client})
      : _client = client ?? http.Client();

  final String host;
  final int port;
  String? token;
  final http.Client _client;

  Uri _uri(String path) =>
      Uri(scheme: 'http', host: host, port: port, path: path);

  Map<String, String> get _authHeaders => {
        'content-type': 'application/json',
        if (token != null) SyncProtocol.authHeader: SyncProtocol.bearer(token!),
      };

  /// Empareja con el admin usando el PIN. Guarda y devuelve el token.
  Future<Map<String, dynamic>> _emparejar(Map<String, dynamic> cuerpo) async {
    final res = await _client
        .post(_uri(SyncProtocol.movilPath),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({'protocol': SyncProtocol.version, ...cuerpo}))
        .timeout(const Duration(seconds: 60));
    if (res.statusCode == 404 || res.statusCode == 401 || res.statusCode == 426) {
      throw StateError(SyncProtocol.actualizar);
    }
    _ensureOk(res);
    final datos =
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (datos['protocol'] != SyncProtocol.version) {
      throw StateError(SyncProtocol.actualizar);
    }
    return datos;
  }

  Future<DescargaInicial> descargar(
      {required String pin,
      required String deviceId,
      required String displayName,
      required List<String> excluidas}) async {
    final datos = await _emparejar({
      ...encodePairRequest(
          pin: pin, deviceId: deviceId, displayName: displayName),
      'fullDownload': true,
      'excluded': excluidas
    });
    return DescargaInicial.leer(datos);
  }

  Future<PairResult> pair(
      {required String pin,
      required String deviceId,
      required String displayName,
      DescargaInicial? descarga}) async {
    final m = await _emparejar({
      ...encodePairRequest(
          pin: pin, deviceId: deviceId, displayName: displayName),
      if (descarga != null) 'sessionId': descarga.sesion
    });
    if (descarga != null &&
        (m['sessionId'] != descarga.sesion ||
            m['deviceId'] != descarga.principal)) {
      throw StateError('La descarga ha caducado. Vuelve a emparejar.');
    }
    token = m['token'] as String;
    return PairResult(
        token: token!,
        deviceId: m['deviceId'] as String,
        displayName: m['displayName'] as String);
  }

  Future<Set<String>> exclusiones() async {
    final res = await _client.get(_uri(SyncProtocol.seleccionPath),
        headers: _authHeaders);
    if (res.statusCode == 404) {
      throw StateError(
          'Actualiza la app del principal para sincronizar por opciones.');
    }
    _ensureOk(res);
    return (jsonDecode(res.body)['excluded'] as List).cast<String>().toSet();
  }

  /// Envía el changelog propio y obtiene el id de la sesión de revisión abierta
  /// en el admin.
  Future<ChangelogResult> pushChangelog({
    required String deviceId,
    required List<EntityChange> changes,
    Set<String>? excluidas,
  }) async {
    final res = await _client.post(
      _uri(SyncProtocol.changelogPath),
      headers: _authHeaders,
      body: jsonEncode({
        ...encodeChangelogRequest(deviceId: deviceId, changes: changes),
        if (excluidas != null) 'excluded': excluidas.toList()
      }),
    );
    _ensureOk(res);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return ChangelogResult(
      sessionId: m['sessionId'] as String,
      summary:
          (m['summary'] as Map?)?.map((k, v) => MapEntry('$k', v as int)) ??
              const {},
    );
  }

  Future<SessionResult> pollSession(String sessionId) async {
    final res = await _client.get(_uri(SyncProtocol.sessionPath(sessionId)),
        headers: _authHeaders);
    _ensureOk(res);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    final status = SyncSessionStatus.values.firstWhere(
        (s) => s.name == m['status'],
        orElse: () => SyncSessionStatus.pending);
    return SessionResult(
      status: status,
      authoritative:
          m['authoritative'] == null ? null : decodeChanges(m['authoritative']),
      newWatermark: m['newWatermark'] == null
          ? null
          : DateTime.parse(m['newWatermark'] as String),
      settings: m['settings'] as Map<String, dynamic>?,
    );
  }

  void close() => _client.close();

  void _ensureOk(http.Response res) {
    if (res.statusCode == 200) return;
    throw LanSyncException(res.statusCode, res.body);
  }
}

class LanSyncException implements Exception {
  LanSyncException(this.statusCode, this.body);
  final int statusCode;
  final String body;
  @override
  String toString() => 'LanSyncException($statusCode): $body';
}

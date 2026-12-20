import 'dart:convert';

import 'package:http/http.dart' as http;

import '../referencia_sync.dart';
import '../descarga_inicial.dart';
import 'sync_protocol.dart';

class PairResult {
  PairResult(
      {required this.token, required this.deviceId, required this.displayName});
  final String token;
  final String deviceId;
  final String displayName;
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
    if (res.statusCode == 404 ||
        res.statusCode == 401 ||
        res.statusCode == 426) {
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

  Future<JsonSync> _peticion(String ruta,
      {JsonSync? cuerpo, String? sesion}) async {
    final url = _uri(ruta);
    final res = await (cuerpo == null
            ? _client.get(url, headers: _authHeaders)
            : _client.post(url,
                headers: _authHeaders, body: jsonEncode(cuerpo)))
        .timeout(const Duration(seconds: 60));
    if (res.statusCode == 404 || res.statusCode == 426) {
      throw StateError(SyncProtocol.actualizar);
    }
    _ensureOk(res);
    final respuesta = jsonDecode(utf8.decode(res.bodyBytes)) as JsonSync;
    if (sesion != null && respuesta['sessionId'] != sesion) {
      throw StateError('La respuesta pertenece a otra sesión.');
    }
    return respuesta;
  }

  Future<JsonSync> oferta() async {
    final datos = await _peticion(SyncProtocol.seleccionPath);
    if (datos['protocol'] != SyncProtocol.version) {
      throw StateError(SyncProtocol.actualizar);
    }
    return datos;
  }

  Future<JsonSync> enviar(JsonSync cuerpo) =>
      _peticion(SyncProtocol.changelogPath,
          cuerpo: cuerpo, sesion: cuerpo['sessionId'] as String?);

  Future<JsonSync> consultar(String id) =>
      _peticion(SyncProtocol.sessionPath(id), sesion: id);

  Future<void> confirmar(String id, List<String> revisar) async {
    await _peticion(SyncProtocol.acusePath,
        cuerpo: {'sessionId': id, 'review': revisar}, sesion: id);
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

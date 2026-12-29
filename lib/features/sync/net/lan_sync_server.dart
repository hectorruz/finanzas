import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:isar_community/isar.dart';
import 'package:uuid/uuid.dart';

import '../../../data/models/sync_peer.dart';
import '../seleccion_sync.dart';
import '../descarga_inicial.dart';
import '../../../data/models/app_settings.dart';
import '../model/entity_change.dart';
import '../model/sync_decisions.dart';
import '../model/sync_plan.dart';
import '../sync_engine.dart';
import '../referencia_sync.dart';
import '../../../data/almacen_local.dart';
import 'data_api.dart';
import 'sync_identity.dart';
import 'sync_protocol.dart';

class ReviewSession {
  ReviewSession(
      this.par, this.solicitud, this.incoming, this.plan, this.version);
  final SyncPeer par;
  final JsonSync solicitud;
  final List<EntityChange> incoming;
  final SyncPlan plan;
  final String version;
  String get id => solicitud['sessionId'] as String;
  int get peerId => par.id;
  String get peerName => par.displayName;
  bool get completa => solicitud['full'] == true;
  SeleccionSync get seleccion =>
      SeleccionSync((solicitud['excluded'] as List).cast<String>().toSet());
  SyncSessionStatus status = SyncSessionStatus.pending;
  JsonSync? settings;
}

/// Servidor HTTP del admin en la LAN. Sirve el emparejamiento (por PIN) y el
/// intercambio de cambios (con token). No decide nada por su cuenta: al recibir
/// un changelog abre una [ReviewSession] y avisa a la UI; el humano confirma y
/// entonces se aplica la fusión.
class LanSyncServer {
  LanSyncServer({
    required Isar isar,
    required SyncEngine engine,
    required this.identity,
    required this.pin,
    this.requirePin = true,
    this.onSession,
    this.alCerrar,
    this.webRoot,
  })  : _isar = isar,
        _engine = engine,
        _dataApi = DataApi(isar);

  final Isar _isar;
  final SyncEngine _engine;
  final DataApi _dataApi;
  final SyncIdentity identity;
  final String pin;

  /// Si es `false`, el emparejamiento **no exige PIN** (red de confianza): se
  /// acepta cualquier `POST /pair`. Solo se debería desactivar en una LAN
  /// doméstica de confianza (ver ajustes avanzados del servidor).
  final bool requirePin;

  /// Carpeta con el build de la webapp de escritorio (`build/web`) a servir. Si
  /// es null o no existe, el servidor solo ofrece la API (sin webapp embebida).
  final String? webRoot;

  /// Se invoca cuando llega un changelog nuevo (para que la UI muestre "revisar").
  final void Function(ReviewSession)? onSession;
  final void Function(int)? alCerrar;

  final Map<String, ReviewSession> _sessions = {};
  final _descargas = <String,
      ({
    String dispositivo,
    DateTime fecha,
    String huella,
    List<String> excluidas
  })>{};
  HttpServer? _server;

  bool get isRunning => _server != null;
  int? get port => _server?.port;

  /// Sesiones abiertas (solo para tests / diagnóstico).
  List<ReviewSession> get debugSessions => _sessions.values.toList();

  Future<int> start({int port = SyncProtocol.defaultPort}) async {
    if (_server != null) return _server!.port;
    // anyIPv4 para aceptar conexiones de otros dispositivos de la LAN.
    final server =
        await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    _server = server;
    _dataApi.observarDatos();
    server.listen(_handle, onError: (_) {});
    return server.port;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    await _dataApi.dejarDeObservarDatos();
    _server = null;
    _sessions.clear();
    _descargas.clear();
  }

  Future<void> finalizeSession(String sessionId, SyncDecisions decisions,
      {ReviewSession? revisada}) async {
    final s = _sessions[sessionId];
    if (s == null ||
        s.status != SyncSessionStatus.pending ||
        (revisada != null && !identical(s, revisada))) {
      throw StateError('La revisión ya no está vigente. Vuelve a abrirla.');
    }
    await _finalize(s, decisions);
  }

  /// Si se editó en el principal una fila revisada, la decisión anterior ya
  /// no describe lo que se va a aprobar. Se vuelve a mostrar el plan completo.
  Future<void> _finalize(ReviewSession s, SyncDecisions decisions) async {
    final resultado = await _isar.writeTxn(() async {
      final estado = await EstadoPar.leer(_isar, s.par);
      if (!identical(s, _sessions[s.id]) ||
          s.status != SyncSessionStatus.pending ||
          estado.resultado != null ||
          !_vigente(estado, s.solicitud)) {
        throw StateError('Sesión obsoleta. Vuelve a sincronizar.');
      }
      final base = s.completa ? <String, dynamic>{} : estado.base;
      final locales = await _engine.instantanea(s.seleccion);
      final actuales = _revisar(s.par, s.solicitud, s.incoming, locales, base);
      if (actuales.version != s.version) return (nueva: actuales, datos: null);
      await _engine.fusionarEnTxn(s.plan, decisions);
      final finales = await _engine.instantanea(s.seleccion);
      final recibidas = s.incoming.map(claveSync).toSet();
      final respuesta = <String, dynamic>{
        'sessionId': s.id,
        'request': huellaJson(s.solicitud),
        'full': s.completa,
        'reset': s.solicitud['reset'],
        'adminExcluded': estado.excluidas,
        'status': 'ready',
        'authoritative': [
          for (final c in finales)
            if (recibidas.contains(claveSync(c)) || !coincide(base, c))
              c.toJson()
        ],
        'settings': await _engine.ajustesEnTxn(s.seleccion),
      };
      estado.datos['resultado'] = respuesta;
      await estado.guardar();
      return (nueva: null, datos: respuesta);
    });
    final otra = resultado.nueva;
    if (otra != null) {
      _sessions[s.id] = otra;
      onSession?.call(otra);
      throw StateError(
          'Han cambiado datos del principal. Vuelve a abrir la revisión.');
    }
    s
      ..status = SyncSessionStatus.ready
      ..settings = resultado.datos!['settings'] as JsonSync;
  }

  bool _vigente(EstadoPar estado, JsonSync solicitud) =>
      solicitud['generation'] == estado.generacion &&
      solicitud['baseId'] == estado.confirmado &&
      jsonEncode(solicitud['adminExcluded']) == jsonEncode(estado.excluidas);

  ReviewSession _revisar(SyncPeer par, JsonSync cuerpo,
      List<EntityChange> entrantes, List<EntityChange> locales, JsonSync base) {
    final recibidas = entrantes.map(claveSync).toSet();
    return ReviewSession(
        par,
        cuerpo,
        entrantes,
        compararConReferencia(entrantes, locales, base),
        huellaJson(
            huellas(locales.where((c) => recibidas.contains(claveSync(c))))));
  }

  void invalidarRevisiones() {
    _sessions.clear();
    _descargas.clear();
  }

  void rejectSession(String sessionId) {
    _sessions[sessionId]?.status = SyncSessionStatus.rejected;
  }

  // --- Enrutado ---

  Future<void> _handle(HttpRequest req) async {
    try {
      _cors(req);
      if (req.method == 'OPTIONS') {
        req.response.statusCode = HttpStatus.noContent;
        return await req.response.close();
      }

      final path = req.uri.path;
      // Emparejamiento: sin token (autenticado por PIN).
      if (req.method == 'POST' &&
          (path == SyncProtocol.pairPath || path == SyncProtocol.movilPath)) {
        return await _handlePair(req);
      }

      // API de datos y sync: exigen token válido.
      if (DataApi.handles(path) || path.startsWith('/sync/')) {
        final peer = await _authenticate(req);
        if (peer == null) return _json(req, 401, {'error': 'unauthorized'});
        if (DataApi.handles(path)) return await _dataApi.handle(req);
        if (req.method == 'GET' && path == SyncProtocol.seleccionPath) {
          final estado = await _isar.txn(() => EstadoPar.leer(_isar, peer));
          final abierta = _sessions.values
              .where((s) =>
                  s.peerId == peer.id &&
                  _vigente(estado, s.solicitud) &&
                  s.status == SyncSessionStatus.pending)
              .firstOrNull;
          return _json(req, 200, {
            'protocol': 2,
            ...estado.oferta,
            if (abierta != null && estado.resultado == null)
              'pendingId': abierta.id
          });
        }
        if (req.method == 'POST' && path == SyncProtocol.changelogPath) {
          return await _handleChangelog(req, peer);
        }
        if (req.method == 'POST' && path == SyncProtocol.acusePath) {
          return await _acuse(req, peer);
        }
        if (req.method == 'GET' && path.startsWith('/sync/v2/session/')) {
          return await _handleSession(req, req.uri.pathSegments.last, peer);
        }
        if (path.startsWith('/sync/')) {
          return _json(req, 426, {'error': SyncProtocol.actualizar});
        }
        return _json(req, 404, {'error': 'not_found'});
      }

      // Resto: assets estáticos de la webapp (sin token: es solo la UI; los
      // datos siempre van por la API con token).
      await _serveStatic(req);
    } on StateError catch (e) {
      _json(req, 409, {'error': e.message});
    } catch (e) {
      _json(req, 500, {'error': '$e'});
    }
  }

  void _cors(HttpRequest req) {
    req.response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS')
      ..set('Access-Control-Allow-Headers',
          'authorization, content-type, x-revision');
  }

  Future<void> _serveStatic(HttpRequest req) async {
    final root = webRoot;
    if (root == null) return _json(req, 404, {'error': 'no_webapp'});
    var rel = req.uri.path == '/' ? 'index.html' : req.uri.path.substring(1);
    if (rel.contains('..')) return _json(req, 403, {'error': 'forbidden'});
    var file = File('$root/$rel');
    // Fallback SPA: cualquier ruta desconocida sirve index.html.
    if (!file.existsSync()) file = File('$root/index.html');
    if (!file.existsSync()) return _json(req, 404, {'error': 'not_found'});
    req.response.headers.contentType = _contentTypeFor(file.path);
    await req.response.addStream(file.openRead());
    await req.response.close();
  }

  ContentType _contentTypeFor(String path) {
    if (path.endsWith('.html')) return ContentType.html;
    if (path.endsWith('.js')) return ContentType('application', 'javascript');
    if (path.endsWith('.css')) return ContentType('text', 'css');
    if (path.endsWith('.json')) return ContentType.json;
    if (path.endsWith('.png')) return ContentType('image', 'png');
    if (path.endsWith('.svg')) return ContentType('image', 'svg+xml');
    if (path.endsWith('.wasm')) return ContentType('application', 'wasm');
    return ContentType.binary;
  }

  Future<SyncPeer?> _authenticate(HttpRequest req) async {
    final header = req.headers.value(SyncProtocol.authHeader);
    final token = SyncProtocol.tokenFromHeader(header);
    if (token == null || token.isEmpty) return null;
    return _isar.syncPeers.filter().pairTokenEqualTo(token).findFirst();
  }

  Future<void> _handlePair(HttpRequest req) async {
    final body = await _readJson(req);
    if (requirePin && body['pin'] != pin) {
      return _json(req, 403, {'error': 'bad_pin'});
    }
    final deviceId = body['deviceId'] as String? ?? '';
    if (deviceId.isEmpty) return _json(req, 400, {'error': 'no_device'});

    final movil = req.uri.path == SyncProtocol.movilPath;
    if ((movil && body['protocol'] != SyncProtocol.version) ||
        (!movil && body['fullDownload'] == true)) {
      return _json(req, 426, {'error': SyncProtocol.actualizar});
    }
    final ahora = DateTime.now();
    _descargas.removeWhere(
        (_, d) => ahora.difference(d.fecha) >= const Duration(minutes: 5));
    if (movil && body['fullDownload'] == true) {
      final excluidas = (body['excluded'] as List).cast<String>();
      final contenido = await _isar.txn(() => _datosParaAdoptar(excluidas));
      if (contenido == null) {
        return _json(
            req, 409, {'error': 'Activa todos los datos en ambos móviles.'});
      }
      final sesion = const Uuid().v4();
      _descargas[sesion] = (
        dispositivo: deviceId,
        fecha: ahora,
        huella: huellaJson(contenido),
        excluidas: excluidas
      );
      return _json(req, 200, {
        'protocol': SyncProtocol.version,
        'sessionId': sesion,
        'deviceId': identity.deviceId,
        'date': ahora.toIso8601String(),
        ...contenido
      });
    }
    final sesion = movil ? body['sessionId'] as String? : null;
    final token = await _isar.writeTxn(() async {
      if (sesion != null) {
        final descarga = _descargas.remove(sesion);
        if (descarga == null || descarga.dispositivo != deviceId) return null;
        final actuales = await _datosParaAdoptar(descarga.excluidas);
        if (actuales == null || huellaJson(actuales) != descarga.huella) {
          return null;
        }
      }
      final par = await _upsertPeer(
          deviceId, body['displayName'] as String? ?? 'Dispositivo',
          desdeCero: sesion != null,
          address: '${req.connectionInfo?.remoteAddress.address}');
      return par.pairToken;
    });
    if (token == null) {
      return _json(req, 409, {
        'error': 'Descarga caducada o datos cambiados. Vuelve a emparejar.'
      });
    }
    _json(req, 200, {
      ...encodePairResponse(
          token: token,
          deviceId: identity.deviceId,
          displayName: identity.displayName),
      if (movil) 'protocol': SyncProtocol.version,
      if (sesion != null) 'sessionId': sesion,
    });
  }

  Future<Map<String, dynamic>?> _datosParaAdoptar(
      List<String> excluidas) async {
    final locales =
        (await _isar.settings.get(0))?.syncExclusions ?? const <String>[];
    final seleccion = SeleccionSync({...locales, ...excluidas});
    if (seccionesSync['Datos']!.keys.any((k) => !seleccion.permite(k))) {
      return null;
    }
    final cambios = await _engine.instantanea(seleccion);
    return {
      'excluded': seleccion.excluidas.toList()..sort(),
      'settings': await _engine.ajustesEnTxn(seleccion),
      'groups': {
        for (final grupo in SyncCollection.values)
          grupo.name: [
            for (final c in cambios)
              if (c.collection == grupo) c.toJson()
          ]
      },
    };
  }

  Future<void> _handleChangelog(HttpRequest req, SyncPeer peer) async {
    final body = await _readJson(req);
    if (body['protocol'] != 2) {
      return _json(req, 426, {'error': SyncProtocol.actualizar});
    }
    final id = body['sessionId'] as String;
    if (!Uuid.isValidUUID(fromString: id) ||
        body['deviceId'] != peer.deviceId ||
        body['full'] is! bool ||
        body['reset'] is! bool ||
        (body['reset'] == true && body['full'] != true)) {
      return _json(req, 400, {'error': 'Sesión inválida.'});
    }
    final solicitadas = (body['excluded'] as List).cast<String>().toSet();
    final seleccion = SeleccionSync(solicitadas);
    final entrantes =
        decodeChanges(body['changes']).map(seleccion.proyectar).toList();
    if (entrantes.any((c) => !seleccion.permite(c.collection.name)) ||
        entrantes.map(claveSync).toSet().length != entrantes.length) {
      return _json(req, 400,
          {'error': 'Se han recibido registros excluidos o duplicados.'});
    }
    final nueva = await _isar.writeTxn(() async {
      final estado = await EstadoPar.leer(_isar, peer);
      if (!_vigente(estado, body) ||
          !solicitadas.containsAll(estado.excluidas) ||
          (estado.confirmado == null && body['full'] != true) ||
          id == estado.confirmado) {
        throw StateError(
            'La selección o la referencia ha cambiado. Vuelve a sincronizar.');
      }
      final pendiente = estado.resultado;
      if (pendiente != null) {
        if (pendiente['sessionId'] == id &&
            pendiente['request'] == huellaJson(body)) {
          return null;
        }
        if (body['replace'] != pendiente['sessionId'] || body['full'] != true) {
          throw StateError('Sincronización pendiente de confirmación.');
        }
        // El otro móvil restauró o cambió la selección. Los datos fusionados
        // siguen en la BD. La nueva comparación parte sin referencia común.
        estado.datos.remove('resultado');
        await estado.guardar();
      }
      final conocida = _sessions[id];
      if (conocida != null) {
        if (conocida.peerId != peer.id ||
            huellaJson(conocida.solicitud) != huellaJson(body)) {
          throw StateError('Sesión no válida.');
        }
        return null;
      }
      final abierta = _sessions.values
          .where((s) =>
              s.peerId == peer.id && s.status == SyncSessionStatus.pending)
          .firstOrNull;
      if (abierta != null &&
          _vigente(estado, abierta.solicitud) &&
          body['replace'] != abierta.id) {
        throw StateError('Ya hay una revisión abierta con este móvil.');
      }
      final locales = await _engine.instantanea(seleccion);
      final sesion = _revisar(peer, body, entrantes, locales,
          body['full'] == true ? {} : estado.base);
      _sessions.removeWhere((_, s) => s.peerId == peer.id);
      _sessions[id] = sesion;
      return sesion;
    });
    if (nueva != null) {
      alCerrar?.call(peer.id);
      if (nueva.plan.conflicts.isEmpty) {
        try {
          await _finalize(nueva, SyncDecisions());
        } catch (e) {
          if (identical(_sessions[id], nueva)) {
            _sessions.remove(id);
            rethrow;
          }
          // Una revisión actualizada ya está visible en el principal.
          if (_sessions[id] == null) rethrow;
        }
      } else {
        onSession?.call(nueva);
      }
    }
    _json(req, 200, {'sessionId': id});
  }

  Future<void> _handleSession(HttpRequest req, String id, SyncPeer peer) async {
    final estado = await _isar.txn(() => EstadoPar.leer(_isar, peer));
    final resultado = estado.resultado;
    if (resultado != null && resultado['sessionId'] == id) {
      if (jsonEncode(resultado['adminExcluded']) !=
          jsonEncode(estado.excluidas)) {
        throw StateError('La selección ha cambiado.');
      }
      return _json(req, 200, resultado);
    }
    final s = _sessions[id];
    if (s == null ||
        s.peerId != peer.id ||
        !_vigente(estado, s.solicitud) ||
        s.status == SyncSessionStatus.ready) {
      return _json(
          req, 409, {'error': 'Sesión caducada. Vuelve a sincronizar.'});
    }
    _json(req, 200, {'sessionId': id, 'status': s.status.name});
  }

  Future<void> _acuse(HttpRequest req, SyncPeer peer) async {
    final cuerpo = await _readJson(req);
    final id = cuerpo['sessionId'] as String;
    await _isar.writeTxn(() async {
      final estado = await EstadoPar.leer(_isar, peer);
      if (estado.confirmado == id) return;
      final r = estado.resultado;
      if (r == null || r['sessionId'] != id) {
        throw StateError('Confirmación obsoleta.');
      }
      await estado.confirmar(
          id,
          decodeChanges(r['authoritative']),
          (cuerpo['review'] as List).cast<String>().toSet(),
          r['reset'] == true);
    });
    _json(req, 200, {'sessionId': id});
  }

  // --- Utilidades ---

  Future<SyncPeer> _upsertPeer(String deviceId, String displayName,
      {String? address, bool desdeCero = false}) async {
    final existing =
        await _isar.syncPeers.filter().deviceIdEqualTo(deviceId).findFirst();
    final peer = existing ?? (SyncPeer()..deviceId = deviceId);
    peer
      ..displayName = displayName
      ..remoteIsAdmin = false;
    if (desdeCero) {
      peer.watermark = DateTime.fromMillisecondsSinceEpoch(0);
      peer.syncPausedAt = null;
    }
    if (!desdeCero || peer.pairToken.isEmpty) {
      peer.pairToken = generatePairToken();
    }
    if (address != null) peer.lastAddress = address;
    final id = await _isar.syncPeers.put(peer);
    peer.id = id;
    if (desdeCero) {
      await AlmacenLocal(_isar).borrar(EstadoPar.clave(id));
      _sessions.removeWhere((_, s) => s.peerId == id);
      alCerrar?.call(id);
    }
    return peer;
  }

  Future<Map<String, dynamic>> _readJson(HttpRequest req) async {
    final body = await utf8.decoder.bind(req).join();
    if (body.isEmpty) return {};
    return (jsonDecode(body) as Map).cast<String, dynamic>();
  }

  void _json(HttpRequest req, int status, Map<String, dynamic> body) {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    req.response.close();
  }
}

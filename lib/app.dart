import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/db/isar_provider.dart';
import 'core/notifications/local_notifications.dart';
import 'core/planning/dia_civil_provider.dart';
import 'core/platform/quick_tile.dart';
import 'core/platform/secure_screen.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/recurring_repository.dart';
import 'data/repositories/settings_repository.dart';
import 'features/backup/backup_scheduler_service.dart';
import 'features/notifications/notification_service.dart';
import 'features/payments/payment_ingest_service.dart';
import 'features/security/app_lock_gate.dart';
import 'features/security/privacy_screen_gate.dart';
import 'features/sync/net/sync_foreground_service.dart';
import 'features/sync/sync_service.dart';
import 'features/updates/aviso_actualizacion.dart';

class FinanzasApp extends ConsumerStatefulWidget {
  const FinanzasApp({super.key});

  @override
  ConsumerState<FinanzasApp> createState() => _FinanzasAppState();
}

class _FinanzasAppState extends ConsumerState<FinanzasApp>
    with WidgetsBindingObserver {
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  StreamSubscription<void>? _avisosRecurrentes;
  final _mensajes = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final avisos = ref.read(recurringNotificationServiceProvider);
    _avisosRecurrentes = avisos.observarCambios().listen(
          (_) {},
          onError: _mostrarErrorRecurrentes,
        );
    ref.listenManual(diaCivilProvider, (anterior, siguiente) {
      final hoy = siguiente.valueOrNull;
      if (hoy != null && anterior?.valueOrNull != null) {
        unawaited(_actualizarRecurrentes(avisos));
      }
    });
    // Auto-sync al detectar que este dispositivo (vinculado) entra en una Wi-Fi:
    // si el principal está en la misma red, se pone al día solo. Mejor esfuerzo.
    _connSub = Connectivity()
        .onConnectivityChanged
        .listen(_onConnectivityChanged);
    // Acciones recibidas con la app ya abierta (tile vía onNewIntent).
    QuickTile.setActionHandler(_handleQuickAction);
    // Toque de una notificación con la app ya abierta (recordatorio de sync).
    onNotificationTap = _handleNotificationPayload;
    // Señales del servicio en primer plano (botón "Detener servidor" / toque de
    // la notificación persistente del servidor). Corren en otro isolate, así que
    // el principal las recibe por este canal.
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback(_onForegroundTaskData);
    // Arranque en frío: acción del tile o notificación que lanzó la app, una
    // vez montado el router. Y, si este dispositivo es el vinculado, un
    // intento silencioso de ponerse al día con el admin sin que el usuario
    // tenga que entrar a propósito a la pantalla de sync.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Aplica el estado inicial de la pantalla segura (FLAG_SECURE) al arrancar.
      SecureScreen.setEnabled(ref.read(secureScreenEnabledProvider));
      final action = await QuickTile.getInitialAction();
      if (action != null) _handleQuickAction(action);
      await _checkNotificationLaunch();
      _tryBackgroundSync();
      await _maybeAutoStartServer();
    });
  }

  /// Si este dispositivo es el principal y tiene activado el auto-inicio, levanta
  /// el servidor al abrir la app sin que haya que pulsar "Activar servidor".
  Future<void> _maybeAutoStartServer() async {
    final s = await ref.read(settingsRepositoryProvider).getOrCreate();
    if (s.syncIsAdmin && s.syncAutoStartServer) {
      await ref.read(syncServerControllerProvider.notifier).start();
    }
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onForegroundTaskData);
    _connSub?.cancel();
    _avisosRecurrentes?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Señales que llegan desde el isolate del servicio en primer plano
  /// (notificación persistente del servidor).
  void _onForegroundTaskData(Object data) {
    if (data == kSyncStopSignal) {
      ref.read(syncServerControllerProvider.notifier).stop();
    } else if (data == kSyncOpenSettingsSignal) {
      ref.read(routerProvider).push(Routes.serverSettings);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _tryBackgroundSync();
      // Procesa los pagos capturados mientras la app estuvo en segundo plano.
      unawaited(
          PaymentIngestService(ref.read(isarProvider)).drainAndProcess());
      // Copia en la nube si toca (disparo oportunista al volver a la app).
      unawaited(
          BackupSchedulerService(ref.read(isarProvider)).runIfDue());
    }
  }

  Future<void> _actualizarRecurrentes(
      RecurringNotificationService avisos) async {
    try {
      await ref.read(recurringRepositoryProvider).materializeDue();
      await avisos.rescheduleAll();
    } catch (error) {
      _mostrarErrorRecurrentes(error);
    }
  }

  void _mostrarErrorRecurrentes(Object error) {
    if (_mensajes.currentState == null) {
      debugPrint('No se pudieron actualizar las recurrentes: $error');
      return;
    }
    _mensajes.currentState!.showSnackBar(
      SnackBar(
          content: Text('No se pudieron actualizar las recurrentes: $error')),
    );
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi)) {
      _tryBackgroundSync();
      // Cubre el caso "tocaba copia pero estabas en datos móviles": al entrar
      // en Wi-Fi se reintenta (runIfDue respeta la cadencia y el backoff).
      unawaited(
          BackupSchedulerService(ref.read(isarProvider)).runIfDue());
    }
  }

  void _handleQuickAction(String action) {
    if (action == QuickTile.newMovement) {
      ref.read(routerProvider).push(Routes.movementEditor);
    }
  }

  Future<void> _checkNotificationLaunch() async {
    if (!await ensureNotificationsInitialized()) return;
    final details =
        await localNotificationsPlugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp == true) {
      _handleNotificationPayload(details?.notificationResponse?.payload);
    }
  }

  void _handleNotificationPayload(String? payload) {
    if (payload == null) return;
    if (payload == 'sync') {
      ref.read(routerProvider).push(Routes.sync);
    } else if (payload == 'backup') {
      ref.read(routerProvider).push(Routes.backup);
    } else if (payload.startsWith('payment:')) {
      // Gasto detectado: abre su editor para revisar/editar/borrar.
      final id = int.tryParse(payload.substring('payment:'.length));
      if (id != null) {
        ref.read(routerProvider).push(Routes.movementEditor, extra: id);
      }
    }
  }

  /// Mejor esfuerzo, silencioso: si hay un admin guardado y estamos en su
  /// misma red, se sincroniza solo. Si no es alcanzable ahora mismo, no pasa
  /// nada — el usuario siempre puede entrar a Sincronización y hacerlo a mano.
  void _tryBackgroundSync() {
    if (!ref.read(currentSettingsProvider).syncLinkedAutoSyncEnabled) return;
    unawaited(ref.read(linkedSyncServiceProvider).tryBackgroundSyncAll());
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final settings = ref.watch(currentSettingsProvider);
    final themeMode = ref.watch(themeModeProvider);

    // Espeja el ajuste de pantalla segura al nativo (FLAG_SECURE) al togglearlo
    // en Ajustes (el valor inicial se aplica en initState, ver más abajo).
    ref.listen<bool>(secureScreenEnabledProvider, (_, next) {
      SecureScreen.setEnabled(next);
    });

    final fallbackSeed = Color(settings.seedColorValue);

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final useDynamic = settings.dynamicColor &&
            lightDynamic != null &&
            darkDynamic != null;

        final lightScheme = useDynamic
            ? lightDynamic
            : ColorScheme.fromSeed(seedColor: fallbackSeed);
        final darkScheme = useDynamic
            ? darkDynamic
            : ColorScheme.fromSeed(
                seedColor: fallbackSeed,
                brightness: Brightness.dark,
              );

        return MaterialApp.router(
          title: 'Finanzas',
          scaffoldMessengerKey: _mensajes,
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          builder: (context, child) => SafeArea(
            top: false,
            left: false,
            right: false,
            // Reserva la franja de la barra de navegación de Android para
            // toda la app (pantallas, diálogos, bottom sheets y el overlay
            // de los desplegables): en navegación por 3 botones esa franja
            // es opaca y tapa cualquier contenido que se dibuje ahí, y el
            // cálculo interno de Flutter para posicionar el menú de un
            // DropdownButton no la tiene en cuenta (usa el alto bruto de la
            // pantalla). En navegación por gestos el inset es pequeño y este
            // SafeArea no le resta espacio útil de forma perceptible.
            child: PrivacyScreenGate(
              child: AppLockGate(
                child: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                    ? AvisoActualizacion(
                        navegador: router.routerDelegate.navigatorKey,
                        child: child ?? const SizedBox.shrink(),
                      )
                    : child ?? const SizedBox.shrink(),
              ),
            ),
          ),
          themeMode: themeMode,
          theme: AppTheme.light(lightScheme),
          darkTheme: AppTheme.dark(darkScheme, amoled: settings.amoled),
          locale: const Locale('es', 'ES'),
          supportedLocales: const [Locale('es', 'ES'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        );
      },
    );
  }
}

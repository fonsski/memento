import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../../notes/data/file_system_note_repository.dart';
import '../domain/device_identity.dart';
import '../domain/discovered_peer.dart';
import '../domain/peer_info.dart';
import '../domain/sync_event.dart';
import '../domain/sync_progress.dart';
import '../domain/sync_result.dart';
import '../domain/trusted_peer.dart';
import 'pairing_store.dart';
import 'sync_baseline_store.dart';
import 'sync_discovery_service.dart';
import 'sync_session.dart';
import 'sync_wire.dart';

/// Ties discovery, pairing and syncing together: listens for incoming
/// connections, dispatches them to pairing or syncing depending on
/// whether a pairing code is currently being shown, and drives outbound
/// pairing/sync attempts against discovered peers.
///
/// [startListening] only opens a plain TCP listener (real dart:io,
/// testable via loopback). [startNetworkDiscovery] layers mDNS
/// broadcast/discovery on top via [SyncDiscoveryService] — that part
/// can't be exercised by `flutter test` (see its doc comment).
class SyncCoordinator {
  SyncCoordinator({
    required this.repository,
    required this.identity,
    required this.pairingStore,
    required this.baselineStore,
    this.connectTimeout = const Duration(seconds: 10),
    SyncDiscoveryService? discovery,
  }) : discovery = discovery ?? SyncDiscoveryService(ownDeviceId: identity.id);

  final FileSystemNoteRepository repository;
  final DeviceIdentity identity;
  final PairingStore pairingStore;
  final SyncBaselineStore baselineStore;

  final Duration connectTimeout;
  final SyncDiscoveryService discovery;
  final Set<Socket> _connections = {};
  Future<void>? _shutdown;
  ServerSocket? _serverSocket;
  String? _pendingPairingCode;

  final StreamController<SyncEvent> _events = StreamController.broadcast();

  Stream<SyncEvent> get events => _events.stream;

  int? get listeningPort => _serverSocket?.port;

  Future<void> start() async {
    try {
      await startListening();
      await startNetworkDiscovery();
    } catch (_) {
      await dispose();
      rethrow;
    }
  }

  Future<int> startListening() async {
    if (_shutdown != null) throw StateError('Sync stopped');
    final ServerSocket? active = _serverSocket;
    if (active != null) return active.port;
    final ServerSocket socket = await ServerSocket.bind(
      InternetAddress.anyIPv4,
      0,
    );
    if (_shutdown != null || _serverSocket != null) {
      await socket.close();
      throw StateError('Listener no longer needed');
    }
    _serverSocket = socket;
    socket.listen(
      _handleIncomingConnection,
      onError: (Object error) {
        if (_shutdown == null) _events.add(IncomingSyncFailed(error));
      },
    );
    return socket.port;
  }

  Future<void> stopListening() async {
    final ServerSocket? socket = _serverSocket;
    _serverSocket = null;
    await socket?.close();
  }

  Future<void> startNetworkDiscovery() async {
    final int? port = _serverSocket?.port;
    if (port == null) {
      throw StateError('Call startListening() before startNetworkDiscovery()');
    }
    await discovery.startBroadcasting(
      deviceId: identity.id,
      deviceName: identity.name,
      port: port,
    );
    await discovery.startDiscovery();
  }

  Future<void> dispose() => _shutdown ??= _close();

  Future<void> _close() async {
    cancelPairing();
    for (final Socket socket in _connections.toList()) {
      socket.destroy();
    }
    await Future.wait([stopListening(), discovery.dispose(), _events.close()]);
  }

  Timer? _pairingExpiryTimer;

  /// Shows a pairing code, accepting exactly one incoming pairing
  /// attempt with a matching code within [validFor]. Returns the code
  /// to display to the user.
  String beginPairingAsResponder({
    Duration validFor = const Duration(minutes: 2),
    void Function()? onExpired,
  }) {
    final String code = _generatePairingCode();
    _pendingPairingCode = code;
    _pairingExpiryTimer?.cancel();
    _pairingExpiryTimer = Timer(validFor, () {
      if (_pendingPairingCode != code) return;
      _pendingPairingCode = null;
      onExpired?.call();
    });
    return code;
  }

  void cancelPairing() {
    _pairingExpiryTimer?.cancel();
    _pendingPairingCode = null;
  }

  SyncSession get _session => SyncSession(
    repository: repository,
    localIdentity: identity,
    baselineStore: baselineStore,
  );

  Future<T> _withConnection<T>(
    Socket socket,
    Future<T> Function(MessageChannel channel) run,
  ) async {
    if (_shutdown != null) {
      socket.destroy();
      throw StateError('Sync stopped');
    }
    _connections.add(socket);
    try {
      return await run(MessageChannel(socket));
    } finally {
      _connections.remove(socket);
      socket.destroy();
    }
  }

  Future<Socket> _connect(DiscoveredPeer peer) {
    if (_shutdown != null) throw StateError('Sync stopped');
    return Socket.connect(peer.host, peer.port, timeout: connectTimeout);
  }

  Future<void> _trust(PeerInfo peer) => pairingStore.addTrustedPeer(
    TrustedPeer(deviceId: peer.deviceId, name: peer.name),
  );

  Future<PeerInfo> pairWithPeer(DiscoveredPeer peer, String code) async {
    final PeerInfo info = await _withConnection(
      await _connect(peer),
      (channel) => _session.pair(channel, code: code),
    );
    await _trust(info);
    return info;
  }

  Future<SyncResult> syncWithPeer(
    DiscoveredPeer peer, {
    void Function(SyncProgress progress)? onProgress,
  }) async {
    return _withConnection(
      await _connect(peer),
      (channel) => _session.sync(
        channel,
        isTrusted: pairingStore.isTrusted,
        onProgress: onProgress,
      ),
    );
  }

  Future<void> _handleIncomingConnection(Socket socket) async {
    final String? code = _pendingPairingCode;
    if (code != null) cancelPairing();
    final SyncEvent event;
    try {
      if (code != null) {
        final PeerInfo info = await _withConnection(
          socket,
          (channel) => _session.respondToPairing(channel, expectedCode: code),
        );
        await _trust(info);
        event = IncomingPairingAccepted(info.name);
      } else {
        final SyncResult result = await _withConnection(
          socket,
          (channel) =>
              _session.sync(channel, isTrusted: pairingStore.isTrusted),
        );
        event = IncomingSyncCompleted(
          result.peer.name,
          conflictPaths: result.conflictPaths,
        );
      }
    } catch (error) {
      if (_shutdown == null) {
        _events.add(
          code == null
              ? IncomingSyncFailed(error)
              : IncomingPairingFailed(error),
        );
      }
      return;
    }
    if (_shutdown == null) _events.add(event);
  }

  static String _generatePairingCode() {
    final Random random = Random.secure();
    return List.generate(6, (_) => random.nextInt(10)).join();
  }
}

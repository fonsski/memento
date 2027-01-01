import 'dart:async';

import 'package:flutter/material.dart';

import '../../notes/presentation/note_tree_dialogs.dart';
import '../data/sync_coordinator.dart';
import '../domain/discovered_peer.dart';
import '../domain/sync_event.dart';
import '../domain/sync_progress.dart';
import '../domain/sync_result.dart';
import '../domain/trusted_peer.dart';

/// Shows the sync panel: paired devices (with a sync action for
/// currently-online ones), nearby unpaired devices (with a pair
/// action), and a way to display this device's own pairing code.
Future<void> showSyncPanel(BuildContext context, SyncCoordinator coordinator) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => SyncPanel(coordinator: coordinator),
  );
}

class SyncPanel extends StatefulWidget {
  const SyncPanel({super.key, required this.coordinator});

  final SyncCoordinator coordinator;

  @override
  State<SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<SyncPanel> {
  List<TrustedPeer> _trustedPeers = [];
  List<DiscoveredPeer> _discoveredPeers = [];
  StreamSubscription<List<DiscoveredPeer>>? _peersSubscription;
  StreamSubscription<SyncEvent>? _eventsSubscription;
  String? _pairingCode;
  String? _syncingDeviceId;
  SyncProgress? _syncProgress;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    // Discovery has been running since app launch, and its stream
    // doesn't replay — without this snapshot the panel would only show
    // peers whose mDNS records happen to change *while* it's open,
    // i.e. usually nothing.
    _discoveredPeers = widget.coordinator.discovery.currentPeers;
    _peersSubscription = widget.coordinator.discovery.peers.listen((
      List<DiscoveredPeer> peers,
    ) {
      if (mounted) setState(() => _discoveredPeers = peers);
    });
    _eventsSubscription = widget.coordinator.events.listen(_handleSyncEvent);
    unawaited(_loadTrustedPeers());
  }

  @override
  void dispose() {
    if (_pairingCode != null) widget.coordinator.cancelPairing();
    unawaited(_peersSubscription?.cancel());
    unawaited(_eventsSubscription?.cancel());
    super.dispose();
  }

  /// Incoming pairing/sync activity — driven by a peer connecting to us,
  /// not by anything the user did in this dialog — reported the same way
  /// as this device's own pairing/sync attempts, so it isn't silently
  /// invisible while this panel happens to be open.
  void _handleSyncEvent(SyncEvent event) {
    if (!mounted) return;
    if (event is IncomingPairingAccepted || event is IncomingPairingFailed) {
      _pairingCode = null;
    }
    switch (event) {
      case IncomingPairingAccepted(:final peerName):
        unawaited(_loadTrustedPeers());
        setState(() => _statusMessage = 'Сопряжено с «$peerName»');
      case IncomingPairingFailed(:final error):
        setState(() => _statusMessage = 'Не удалось сопрячь: $error');
      case IncomingSyncCompleted(:final peerName, :final conflictPaths):
        setState(
          () => _statusMessage = _syncCompletedMessage(peerName, conflictPaths),
        );
      case IncomingSyncFailed(:final error):
        setState(() => _statusMessage = 'Ошибка синхронизации: $error');
    }
  }

  /// A conflict means this device's content lost to a newer edit made
  /// elsewhere and was preserved as a `.conflict-<timestamp>` copy rather
  /// than silently discarded — worth calling out, since that copy is
  /// otherwise easy to never notice sitting in the tree.
  static String _syncCompletedMessage(
    String peerName,
    List<String> conflictPaths,
  ) {
    final String base = 'Синхронизировано с «$peerName»';
    if (conflictPaths.isEmpty) return base;

    const int maxShown = 3;
    final String shown = conflictPaths.take(maxShown).join(', ');
    final int remaining = conflictPaths.length - maxShown;
    final String rest = remaining > 0 ? ' и ещё $remaining' : '';
    return '$base. Конфликт в: $shown$rest — прежняя версия сохранена рядом';
  }

  /// A plain "syncing…" label doesn't say much once a sync is moving
  /// more than a note or two — shows a running count once the total is
  /// known (it isn't yet for the very first frame after starting).
  String get _syncingLabel {
    final SyncProgress? progress = _syncProgress;
    if (progress == null || progress.total == 0) return 'Синхронизация…';
    return 'Синхронизация… ${progress.completed}/${progress.total}';
  }

  Future<void> _loadTrustedPeers() async {
    try {
      final List<TrustedPeer> peers = await widget.coordinator.pairingStore
          .loadTrustedPeers();
      if (mounted) setState(() => _trustedPeers = peers);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _statusMessage = 'Не удалось загрузить устройства: $error',
      );
    }
  }

  DiscoveredPeer? _discoveredFor(String deviceId) {
    for (final DiscoveredPeer peer in _discoveredPeers) {
      if (peer.deviceId == deviceId) return peer;
    }
    return null;
  }

  void _showMyPairingCode() {
    final String code = widget.coordinator.beginPairingAsResponder(
      onExpired: () {
        if (mounted) setState(() => _pairingCode = null);
      },
    );
    setState(() => _pairingCode = code);
  }

  Future<void> _pairWithDiscovered(DiscoveredPeer peer) async {
    final String? code = await promptForTitle(
      context,
      dialogTitle: 'Код с устройства «${peer.name}»',
    );
    if (code == null || !mounted) return;

    try {
      await widget.coordinator.pairWithPeer(peer, code);
      if (mounted) {
        setState(() => _statusMessage = 'Сопряжено с «${peer.name}»');
        await _loadTrustedPeers();
      }
    } catch (error) {
      if (mounted) {
        setState(() => _statusMessage = 'Не удалось сопрячь: $error');
      }
    }
  }

  Future<void> _syncWithTrusted(TrustedPeer trusted) async {
    final DiscoveredPeer? discovered = _discoveredFor(trusted.deviceId);
    if (discovered == null) return;

    setState(() {
      _syncingDeviceId = trusted.deviceId;
      _syncProgress = null;
      _statusMessage = null;
    });
    try {
      final SyncResult result = await widget.coordinator.syncWithPeer(
        discovered,
        onProgress: (progress) {
          if (mounted) setState(() => _syncProgress = progress);
        },
      );
      if (mounted) {
        setState(
          () => _statusMessage = _syncCompletedMessage(
            trusted.name,
            result.conflictPaths,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _statusMessage = 'Ошибка синхронизации: $error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _syncingDeviceId = null;
          _syncProgress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? pairingCode = _pairingCode;
    final List<TrustedPeer> untrustedDiscovered = [
      for (final DiscoveredPeer peer in _discoveredPeers)
        if (!_trustedPeers.any((t) => t.deviceId == peer.deviceId))
          TrustedPeer(deviceId: peer.deviceId, name: peer.name),
    ];

    return AlertDialog(
      title: const Text('Синхронизация'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pairingCode != null)
              _PairingCodeBanner(code: pairingCode)
            else
              OutlinedButton.icon(
                onPressed: _showMyPairingCode,
                icon: const Icon(Icons.qr_code, size: 18),
                label: const Text('Показать код для сопряжения'),
              ),
            const SizedBox(height: 16),
            Text('Устройства', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_trustedPeers.isEmpty && untrustedDiscovered.isEmpty)
              Text(
                'Пока ничего не найдено рядом',
                style: theme.textTheme.bodySmall,
              )
            else ...[
              for (final TrustedPeer trusted in _trustedPeers)
                _DeviceRow(
                  name: trusted.name,
                  online: _discoveredFor(trusted.deviceId) != null,
                  syncing: _syncingDeviceId == trusted.deviceId,
                  syncingLabel: _syncingDeviceId == trusted.deviceId
                      ? _syncingLabel
                      : null,
                  actionLabel: 'Синхронизировать',
                  onAction: _discoveredFor(trusted.deviceId) == null
                      ? null
                      : () => _syncWithTrusted(trusted),
                ),
              for (final TrustedPeer peer in untrustedDiscovered)
                _DeviceRow(
                  name: peer.name,
                  online: true,
                  syncing: false,
                  actionLabel: 'Сопряжить',
                  onAction: () =>
                      _pairWithDiscovered(_discoveredFor(peer.deviceId)!),
                ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(_statusMessage!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}

class _PairingCodeBanner extends StatelessWidget {
  const _PairingCodeBanner({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Введите этот код на другом устройстве',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            code,
            style: theme.textTheme.headlineMedium?.copyWith(letterSpacing: 4),
          ),
        ],
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.name,
    required this.online,
    required this.syncing,
    this.syncingLabel,
    required this.actionLabel,
    required this.onAction,
  });

  final String name;
  final bool online;
  final bool syncing;

  /// Shown instead of a bare "Синхронизация…" while [syncing] — e.g.
  /// with a running file count once it's known.
  final String? syncingLabel;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          _StatusDot(online: online, syncing: syncing),
          const SizedBox(width: 8),
          Expanded(child: Text(name, style: theme.textTheme.bodyMedium)),
          if (syncing)
            Text(
              syncingLabel ?? 'Синхронизация…',
              style: theme.textTheme.bodySmall,
            )
          else
            TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

/// A calm presence dot: solid while idle, breathing (fading in and out
/// over 2s) while syncing — never a spinning indicator.
class _StatusDot extends StatefulWidget {
  const _StatusDot({required this.online, required this.syncing});

  final bool online;
  final bool syncing;

  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot>
    with SingleTickerProviderStateMixin {
  // Created eagerly in initState (not as a lazy `late final` field
  // initializer): if this widget never actually renders the "syncing"
  // branch, a lazy controller would only ever get first-accessed from
  // dispose(), which tries to look up the ticker mode on an
  // already-deactivated element and crashes.
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    if (widget.syncing) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _StatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.syncing && !oldWidget.syncing) {
      _controller.repeat(reverse: true);
    } else if (!widget.syncing && oldWidget.syncing) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color color = widget.online
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).dividerColor;

    final Widget dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );

    if (!widget.syncing) return dot;
    return FadeTransition(
      opacity: _controller.drive(
        CurveTween(
          curve: Curves.easeInOut,
        ).chain(Tween<double>(begin: 0.5, end: 1)),
      ),
      child: dot,
    );
  }
}

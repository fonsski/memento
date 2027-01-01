import 'features/notes/data/mac_reminders.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_theme.dart';
import 'features/workspace/desk_store.dart';
import 'core/theme/custom_theme.dart';
import 'core/theme/theme_settings.dart';
import 'features/notes/data/file_system_note_repository.dart';
import 'features/notes/data/vault_settings.dart';
import 'features/notes/presentation/home_screen.dart';
import 'features/sync/data/sync_coordinator.dart';

class MementoApp extends StatefulWidget {
  const MementoApp({
    super.key,
    required this.repository,
    this.reminders,
    this.startSync,
    this.initialThemeId,
    this.support,
    this.initialTheme,
  });

  final Directory? support;
  final MacReminders? reminders;
  final FileSystemNoteRepository repository;
  final Future<SyncCoordinator> Function(FileSystemNoteRepository)? startSync;
  final String? initialThemeId;
  final CustomThemeDefinition? initialTheme;

  @override
  State<MementoApp> createState() => _MementoAppState();
}

class _MementoAppState extends State<MementoApp> {
  late FileSystemNoteRepository _repository = widget.repository;
  late String? _themeId = widget.initialThemeId;
  late CustomThemeDefinition? _customTheme = widget.initialTheme;
  SyncCoordinator? _syncCoordinator;
  ThemeMode _mode = ThemeMode.system;
  DeskStore? _store;
  DeskStore? _getStore() {
    final root = widget.support;
    if (root == null) return null;
    return _store ??= DeskStore(root, _repository.vaultRoot.path);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_setUpSync(_repository));
  }

  Future<void> _setUpSync(FileSystemNoteRepository repository) async {
    final start = widget.startSync;
    if (start == null || !mounted || repository != _repository) return;
    try {
      final SyncCoordinator coordinator = await start(repository);
      if (!mounted || repository != _repository) {
        await coordinator.dispose();
        return;
      }
      setState(() => _syncCoordinator = coordinator);
    } catch (error) {
      debugPrint('[sync] setup failed: $error');
    }
  }

  Future<void> _stopSync() async {
    final SyncCoordinator? coordinator = _syncCoordinator;
    _syncCoordinator = null;
    try {
      await coordinator?.dispose();
    } catch (error) {
      debugPrint('[sync] shutdown failed: $error');
    }
  }

  Future<void> _changeVault(String newPath) async {
    final FileSystemNoteRepository next = FileSystemNoteRepository(
      Directory(newPath),
    );
    await next.loadTree();
    final VaultSettings settings = await VaultSettings.create();
    await settings.writeVaultPath(newPath);
    if (!mounted) return;
    final Future<void> stopped = _stopSync();
    setState(() {
      _repository = next;
      _store = null;
      _mode = ThemeMode.system;
    });
    await stopped;
    await _setUpSync(next);
  }

  Future<void> _changeTheme(String? id, CustomThemeDefinition? theme) async {
    final ThemeSettings settings = await ThemeSettings.create();
    await settings.writeThemeId(id);
    if (!mounted) return;
    setState(() {
      _themeId = id;
      _customTheme = theme;
    });
  }

  @override
  void dispose() {
    unawaited(_stopSync());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CustomThemeDefinition? custom = _customTheme;
    return MaterialApp(
      title: 'Memento',
      debugShowCheckedModeBanner: false,
      theme: custom == null
          ? AppTheme.light
          : AppTheme.buildLight(custom.light),
      darkTheme: custom == null
          ? AppTheme.dark
          : AppTheme.buildDark(custom.dark),
      themeMode: _mode,
      // Keyed by the vault path so switching vaults remounts HomeScreen
      // fresh (new tree, no leftover tabs from the previous vault).
      home: HomeScreen(
        key: ValueKey(_repository.vaultRoot.path),
        repository: _repository,
        vaultPath: _repository.vaultRoot.path,
        store: _getStore(),
        onMode: (mode) {
          if (mode != _mode) setState(() => _mode = mode);
        },
        onChangeVault: _changeVault,
        reminders: widget.reminders,
        pickFolder: Platform.isMacOS
            ? () => const MethodChannel(
                'memento/vault',
              ).invokeMethod<String>('choose')
            : null,
        syncCoordinator: _syncCoordinator,
        currentThemeId: _themeId,
        onChangeTheme: _changeTheme,
      ),
    );
  }
}

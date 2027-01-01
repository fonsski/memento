import 'dart:io';
import 'features/notes/data/mac_reminders.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'features/workspace/desk_store.dart';
import 'core/theme/custom_theme.dart';
import 'core/theme/custom_theme_repository.dart';
import 'core/theme/theme_settings.dart';
import 'core/widgets/load_view.dart';
import 'features/notes/data/file_system_note_repository.dart';
import 'features/sync/data/device_identity_store.dart';
import 'features/sync/data/pairing_store.dart';
import 'features/sync/data/sync_baseline_store.dart';
import 'features/sync/data/sync_coordinator.dart';

export 'app.dart' show MementoApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final FileSystemNoteRepository repository;
  try {
    repository = await createDefaultNoteRepository();
  } catch (error) {
    debugPrint('[vault] startup failed: $error');
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: LoadFailure(
            message: 'Не удалось открыть хранилище',
            retry: main,
          ),
        ),
      ),
    );
    return;
  }

  final (
    String? themeId,
    CustomThemeDefinition? theme,
  ) = await _loadSelectedTheme().catchError((Object error) {
    debugPrint('[theme] using default: $error');
    return (null, null);
  });
  Directory? support;
  try {
    support = await DeskStore.directory();
  } catch (error) {
    debugPrint('[workspace] $error');
  }
  runApp(
    MementoApp(
      support: support,
      repository: repository,
      startSync: _startSync,
      reminders: Platform.isMacOS ? MacReminders() : null,
      initialThemeId: themeId,
      initialTheme: theme,
    ),
  );
}

Future<SyncCoordinator> _startSync(FileSystemNoteRepository repository) async {
  final DeviceIdentityStore identities = await DeviceIdentityStore.create();
  final SyncCoordinator coordinator = SyncCoordinator(
    repository: repository,
    identity: await identities.loadOrCreate(),
    pairingStore: await PairingStore.create(),
    baselineStore: await SyncBaselineStore.create(),
  );
  await coordinator.start();
  return coordinator;
}

Future<(String?, CustomThemeDefinition?)> _loadSelectedTheme() async {
  final ThemeSettings settings = await ThemeSettings.create();
  final String? id = await settings.readThemeId();
  if (id == null) return (null, null);

  final CustomThemeRepository themeRepository =
      await CustomThemeRepository.create();
  final Map<String, CustomThemeDefinition> themes = await themeRepository
      .loadAll();
  final CustomThemeDefinition? theme = themes[id];
  return theme == null ? (null, null) : (id, theme);
}

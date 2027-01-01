import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/notes/data/file_system_note_repository.dart';
import 'package:memento/main.dart';

void main() {
  late Directory vaultRoot;

  setUp(() async {
    vaultRoot = await Directory.systemTemp.createTemp('memento_app_test');
  });

  tearDown(() async {
    if (vaultRoot.existsSync()) {
      await vaultRoot.delete(recursive: true);
    }
  });

  testWidgets('a failed sync startup does not prevent saving a real note', (
    WidgetTester tester,
  ) async {
    final FileSystemNoteRepository repository = FileSystemNoteRepository(
      vaultRoot,
    );
    final File note = File('${vaultRoot.path}/Входящие.md');
    await tester.runAsync(() async {
      await repository.createNote('', 'Входящие');
      await tester.pumpWidget(
        MementoApp(
          repository: repository,
          startSync: (_) async => throw StateError('offline'),
        ),
      );
      Future<void> waitUntil(bool Function() ready) async {
        for (int i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
          if (ready()) return;
        }
        fail('Timed out waiting for the note');
      }

      await waitUntil(() => find.text('Входящие').evaluate().isNotEmpty);
      await tester.tap(find.text('Входящие'));
      await waitUntil(() => find.byType(TextField).evaluate().isNotEmpty);
      await tester.enterText(find.byType(TextField), 'Работает без сети');
      await tester.tap(find.byIcon(Icons.close));
      await waitUntil(() => find.byType(TextField).evaluate().isEmpty);
    });
    expect(note.readAsStringSync(), 'Работает без сети');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'MementoApp shows the empty-archive placeholder and the note tree',
    (WidgetTester tester) async {
      final FileSystemNoteRepository repository = FileSystemNoteRepository(
        vaultRoot,
      );

      // Real dart:io work (both the seeding call below and the repository
      // load triggered by HomeScreen.initState) needs the real event loop,
      // which testWidgets() otherwise fakes; runAsync() opts back into it.
      await tester.runAsync(() async {
        await repository.createNote('', 'О проекте');
        await tester.pumpWidget(MementoApp(repository: repository));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();

      expect(find.text('Memento'), findsOneWidget);
      expect(find.text('Место, где мысли остаются навсегда.'), findsOneWidget);
      expect(find.text('О проекте'), findsOneWidget);
    },
  );
}

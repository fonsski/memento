import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/core/theme/app_theme.dart';
import 'package:memento/features/notes/domain/note_repository.dart';
import 'package:memento/features/notes/domain/note_tree_node.dart';
import 'package:memento/features/notes/presentation/graph_view.dart';
import 'package:memento/features/notes/presentation/home_screen.dart';

class _Repository extends Fake implements NoteRepository {
  final notes = {'Папка/Запись': 'Текст'};
  String folder = 'Папка';
  bool failRead = false;
  bool failWrite = false;
  bool failTree = false;

  @override
  Future<List<NoteTreeNode>> loadTree() async {
    if (failTree) throw const FileSystemException();
    if (notes.isEmpty) return [];
    return [
      NoteTreeNode(
        id: folder,
        title: folder,
        type: NoteTreeNodeType.folder,
        children: [NoteTreeNode(id: '$folder/Запись', title: 'Запись')],
      ),
    ];
  }

  @override
  Future<String> readNote(String path) async {
    if (failRead) throw const FileSystemException();
    return notes[path]!;
  }

  @override
  Future<void> writeNote(String path, String content) async {
    if (failWrite) throw const FileSystemException();
    notes[path] = content;
  }

  @override
  Future<String> rename(String path, String newTitle) async {
    notes['$newTitle/Запись'] = notes.remove('$path/Запись')!;
    folder = newTitle;
    return folder;
  }

  @override
  Future<void> delete(String path) async {
    notes.clear();
  }
}

void main() {
  late _Repository repository;

  setUp(() => repository = _Repository());

  Future<void> showHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: HomeScreen(
          repository: repository,
          vaultPath: 'vault',
          onChangeVault: (_) async {},
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> openNote(WidgetTester tester) async {
    await showHome(tester);
    await tester.tap(find.text('Папка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Запись'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a narrow phone opens the editor from the drawer', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 740);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await showHome(tester);
    await tester.tap(find.byTooltip('Список заметок'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Папка'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Запись'));
    await tester.pumpAndSettle();
    expect(find.text('Переименовать'), findsOneWidget);
    await tester.tapAt(const Offset(368, 680));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Запись'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(tester.getSize(find.byType(TextField)).width, greaterThan(200));
    await tester.enterText(find.byType(TextField), 'С телефона');
    tester.view.physicalSize = const Size(820, 600);
    await tester.pumpAndSettle();
    expect(find.text('С телефона'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(repository.notes.values.single, 'С телефона');
  });

  testWidgets('exit waits for pending changes and cancels on failure', (
    tester,
  ) async {
    await openNote(tester);
    repository.failWrite = true;
    await tester.enterText(find.byType(TextField), 'Запись перед выходом');
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
    repository.failWrite = false;
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(repository.notes.values.single, 'Запись перед выходом');
  });

  testWidgets('backgrounding the editor flushes pending text', (tester) async {
    await openNote(tester);
    await tester.enterText(find.byType(TextField), 'Сохранить до паузы');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(repository.notes.values.single, 'Сохранить до паузы');
  });

  testWidgets('closing immediately saves the last edit', (tester) async {
    await openNote(tester);
    await tester.enterText(find.byType(TextField), 'Последний ввод');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(repository.notes.values.single, 'Последний ввод');
  });

  testWidgets('failed save keeps the editor open for retry', (tester) async {
    await openNote(tester);
    repository.failWrite = true;
    await tester.enterText(find.byType(TextField), 'Важный текст');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Важный текст'), findsOneWidget);
    expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
    repository.failWrite = false;
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(repository.notes.values.single, 'Важный текст');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('graph reads edits before the autosave delay', (tester) async {
    await openNote(tester);
    await tester.enterText(find.byType(TextField), '[[Другая]]');
    await tester.tap(find.byIcon(Icons.hub_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(GraphView), findsOneWidget);
    expect(repository.notes.values.single, '[[Другая]]');
  });

  testWidgets('tree, note and graph reads can be retried', (tester) async {
    repository.failTree = true;
    await showHome(tester);
    await tester.pump();
    repository.failTree = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Папка'));
    await tester.pumpAndSettle();
    repository.failRead = true;
    await tester.tap(find.text('Запись'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Не удалось открыть заметку'), findsOneWidget);
    repository.failRead = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Текст'), findsOneWidget);
    repository.failRead = true;
    await tester.tap(find.byIcon(Icons.hub_outlined));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Не удалось построить граф'), findsOneWidget);
    repository.failRead = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.byType(GraphView), findsOneWidget);
  });

  testWidgets('renaming a folder retargets the open editor', (tester) async {
    await openNote(tester);
    await tester.tap(find.text('Папка'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Переименовать'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Архив');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Изменено');
    await tester.pump(const Duration(seconds: 1));
    expect(repository.notes, {'Архив/Запись': 'Изменено'});
  });

  testWidgets('deleting a folder closes child tabs and cancels stale writes', (
    tester,
  ) async {
    await openNote(tester);
    await tester.tap(find.text('Папка'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(repository.notes, isEmpty);
  });
}

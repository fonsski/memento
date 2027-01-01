import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/notes/domain/note_autosave.dart';

void main() {
  test(
    'serializes writes for a note and coalesces intervening edits',
    () async {
      final Completer<void> first = Completer();
      final List<String> writes = [];
      final NoteAutosave autosave = NoteAutosave(
        write: (path, text) async {
          writes.add(text);
          if (writes.length == 1) await first.future;
        },
        onError: (_, error) => fail('$error'),
      );
      autosave.edit('a', '1');
      final Future<bool> saving = autosave.flush('a');
      autosave.edit('a', '2');
      autosave.edit('a', '3');
      final Future<bool> closing = autosave.flushAll();
      expect(writes, ['1']);
      first.complete();
      expect(await saving, isTrue);
      expect(await closing, isTrue);
      expect(writes, ['1', '3']);
    },
  );

  test('a failed note remains pending without rewriting saved notes', () async {
    final List<String> writes = [];
    final List<String> errors = [];
    final NoteAutosave autosave = NoteAutosave(
      write: (path, text) async {
        writes.add(path);
        if (path == 'a' && errors.isEmpty) throw StateError('disk full');
      },
      onError: (path, _) => errors.add(path),
    );
    autosave.edit('a', '');
    autosave.edit('b', 'new');
    expect(await autosave.flushAll(), isFalse);
    expect(errors, ['a']);
    expect(await autosave.flushAll(), isTrue);
    expect(writes, ['a', 'b', 'a']);
  });
}

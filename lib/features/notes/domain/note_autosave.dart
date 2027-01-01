import 'dart:async';

class NoteAutosave {
  NoteAutosave({required this.write, required this.onError});

  final Future<void> Function(String path, String content) write;
  final void Function(String path, Object error) onError;
  final Map<String, _Draft> _drafts = {};

  String? draftFor(String path) => _drafts[path]?.latest;

  void edit(String path, String content) {
    final _Draft draft = _drafts.putIfAbsent(path, _Draft.new);
    draft.latest = content;
    draft.pending = content;
    draft.timer?.cancel();
    draft.timer = Timer(const Duration(milliseconds: 500), () {
      unawaited(flush(path));
    });
  }

  Future<bool> flush(String path) {
    final _Draft? draft = _drafts[path];
    if (draft == null) return Future.value(true);
    draft.timer?.cancel();
    return draft.saving ??= _save(path, draft);
  }

  Future<bool> flushAll() async {
    final List<bool> results = await Future.wait(
      _drafts.keys.toList().map(flush),
    );
    return results.every((saved) => saved);
  }

  Future<bool> _save(String path, _Draft draft) async {
    try {
      // A slow write may finish after another edit. Only the newest draft matters.
      while (draft.pending != null) {
        final String text = draft.pending!;
        draft.pending = null;
        try {
          await Future.sync(() => write(path, text));
        } catch (error) {
          draft.pending ??= text;
          onError(path, error);
          return false;
        }
      }
      draft.timer?.cancel();
      _drafts.remove(path);
      return true;
    } finally {
      draft.saving = null;
    }
  }
}

class _Draft {
  String? pending;
  String? latest;
  Timer? timer;
  Future<bool>? saving;
}

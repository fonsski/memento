import 'package:flutter/material.dart';

import '../../../core/widgets/load_view.dart';
import '../domain/note_repository.dart';
import '../domain/planner.dart';
import 'block_editor.dart';
import 'drawing_canvas.dart';

class NoteEditor extends StatelessWidget {
  const NoteEditor({
    super.key,
    required this.repository,
    required this.path,
    required this.onChanged,
    this.rename,
    this.initialTask,
  });

  final NoteRepository repository;
  final String path;
  final NoteTask? initialTask;
  final VoidCallback? rename;
  final ValueChanged<String> onChanged;

  Future<String?> _draw(BuildContext context, String? existingPath) async {
    try {
      return await showDrawingCanvasDialog(
        context,
        repository,
        existingRelativePath: existingPath,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка работы с рисунком: $error')),
        );
      }
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LoadView<String>(
      load: () => repository.readNote(path),
      errorMessage: 'Не удалось открыть заметку',
      builder: (content) => BlockEditor(
        initialContent: content,
        initialTask: initialTask,
        loadCatalog: () async {
          final catalog = TaskCatalog();
          await Planner(repository).load(catalog: catalog);
          return catalog;
        },
        title: path.split('/').last,
        rename: rename,
        onChanged: onChanged,
        onRequestDrawing: (existing) => _draw(context, existing),
        resolveAttachmentPath: repository.resolveAttachmentPath,
      ),
    );
  }
}

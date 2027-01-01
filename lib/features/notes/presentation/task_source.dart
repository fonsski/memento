import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/note_autosave.dart';
import '../domain/note_repository.dart';
import '../domain/planner.dart';
import 'note_editor.dart';

class TaskSource extends StatefulWidget {
  const TaskSource({
    super.key,
    required this.path,
    this.task,
    required this.repository,
    required this.autosave,
  });
  final String path;
  final NoteTask? task;
  final NoteRepository repository;
  final NoteAutosave autosave;

  @override
  State<TaskSource> createState() => _TaskSourceState();
}

class _TaskSourceState extends State<TaskSource> {
  bool _closing = false;
  Future<void> _back() async {
    if (_closing) return;
    FocusScope.of(context).unfocus();
    setState(() => _closing = true);
    final saved = await widget.autosave.flush(widget.path);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final task = widget.task;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_back());
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyJ, meta: true): _back,
          const SingleActivator(LogicalKeyboardKey.keyJ, control: true): _back,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  Container(
                    height: 50,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: theme.dividerColor),
                      ),
                    ),
                    child: Row(
                      children: [
                        Tool(
                          Icons.arrow_back_rounded,
                          'Вернуться к задачам',
                          _closing ? null : _back,
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: _closing ? null : _back,
                          child: const Text('Планировщик'),
                        ),
                        const Icon(Icons.chevron_right_rounded, size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.path,
                            style: theme.textTheme.labelLarge,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: _closing,
                      child: NoteEditor(
                        repository: widget.repository,
                        path: widget.path,
                        initialTask: task,
                        onChanged: (value) =>
                            widget.autosave.edit(widget.path, value),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

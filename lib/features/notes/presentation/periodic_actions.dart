import 'package:flutter/material.dart';

import '../../../core/widgets/load_view.dart';
import '../domain/periodic_notes.dart';

class PeriodicActions extends StatelessWidget {
  const PeriodicActions({
    super.key,
    required this.day,
    required this.paths,
    required this.notes,
    required this.open,
    required this.save,
  });

  final DateTime day;
  final Set<String> paths;
  final PeriodicNotes notes;
  final ValueChanged<NotePeriod> open;
  final Future<bool> Function(Future<void> Function()) save;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    bool exists(NotePeriod period) => paths.contains(period.path(day));
    String action(NotePeriod period) =>
        '${exists(period) ? 'Открыть' : 'Создать'} заметку ${period.genitive}';
    final templates = PopupMenuButton<NotePeriod>(
      tooltip: 'Шаблоны заметок',
      onSelected: (period) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: LoadView<({String? text})>(
              load: () async => (text: await notes.template(period)),
              errorMessage: 'Не удалось прочитать шаблон',
              builder: (data) => _TemplateEditor(
                day: day,
                period: period,
                original: data.text,
                save: (text) async {
                  String? error;
                  final saved = await save(() async {
                    try {
                      await notes.saveTemplate(period, data.text, text);
                    } catch (e) {
                      error = e is StateError
                          ? e.message
                          : 'Проверьте доступ к файлу.';
                    }
                  });
                  return saved ? error : 'Повторите попытку.';
                },
              ),
            ),
          ),
        ),
      ),
      itemBuilder: (_) => [
        for (final period in NotePeriod.values)
          PopupMenuItem(
            value: period,
            child: Text('Шаблон ${period.genitive}'),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.tune_rounded, size: 17),
            const SizedBox(width: 6),
            Text('Шаблоны календаря', style: theme.textTheme.labelLarge),
            const Icon(Icons.expand_more, size: 16),
          ],
        ),
      ),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => open(NotePeriod.day),
          icon: Icon(
            exists(NotePeriod.day)
                ? Icons.article_outlined
                : Icons.note_add_outlined,
            size: 17,
          ),
          label: Text(action(NotePeriod.day)),
        ),
        for (final period in [NotePeriod.week, NotePeriod.month])
          Tooltip(
            message: action(period),
            child: TextButton.icon(
              onPressed: () => open(period),
              icon: Icon(
                exists(period) ? Icons.article_outlined : Icons.add,
                size: 16,
              ),
              label: Text(period.label),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        templates,
      ],
    );
  }
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({
    required this.day,
    required this.period,
    required this.original,
    required this.save,
  });
  final DateTime day;
  final NotePeriod period;
  final String? original;
  final Future<String?> Function(String) save;
  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  late final _text = TextEditingController(
    text: widget.original ?? widget.period.defaultTemplate,
  );
  final _focus = FocusNode();
  final _now = DateTime.now();
  bool _saving = false;
  String? _failure;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _insert(String token) {
    final selection = _text.selection;
    final start = selection.isValid ? selection.start : _text.text.length;
    final end = selection.isValid ? selection.end : start;
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    _focus.requestFocus();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final error = await widget.save(_text.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _failure = error;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final period = widget.period;
    final editor = TextField(
      key: const ValueKey('template-source'),
      controller: _text,
      focusNode: _focus,
      readOnly: _saving,
      minLines: 9,
      maxLines: 14,
      style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
      decoration: const InputDecoration(
        hintText: 'Пустая заметка',
        contentPadding: EdgeInsets.all(14),
      ),
    );
    final preview = Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 228),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(9),
      ),
      child: ValueListenableBuilder(
        valueListenable: _text,
        builder: (context, value, _) => SelectableText(
          value.text.isEmpty
              ? 'Пустая заметка'
              : period.render(value.text, widget.day, _now),
          style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
        ),
      ),
    );
    Widget panel(String title, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.labelMedium),
        const SizedBox(height: 8),
        child,
      ],
    );
    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Шаблон ${period.genitive}',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              'Применяется при создании заметки. Существующие записи сохранятся.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final key in [
                  'date',
                  'date:DD.MM.YYYY',
                  'weekday',
                  'time',
                  'title',
                  'start',
                  'end',
                ])
                  ActionChip(
                    label: Text('{{$key}}'),
                    onPressed: _saving ? null : () => _insert('{{$key}}'),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, box) {
                final left = panel('Markdown', editor);
                final right = panel(
                  'Предпросмотр · ${period.title(widget.day)}',
                  preview,
                );
                return box.maxWidth < 570
                    ? Column(
                        children: [left, const SizedBox(height: 16), right],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: left),
                          const SizedBox(width: 16),
                          Expanded(child: right),
                        ],
                      );
              },
            ),
            if (_failure case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Не удалось сохранить шаблон. $error',
                  style: TextStyle(color: colors.error),
                ),
              ),
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Отмена'),
                  ),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: const Text('Сохранить шаблон'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

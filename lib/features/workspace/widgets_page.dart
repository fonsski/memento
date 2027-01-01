import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import 'desk.dart';
import 'preferences.dart';
import 'widget_engine.dart';

class WidgetCard extends StatelessWidget {
  const WidgetCard(this.spec, {super.key, this.dispatch});
  final ValueChanged<String>? dispatch;
  final WidgetSpec spec;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer.withValues(alpha: .68),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                spec.progress == null
                    ? Icons.auto_awesome_outlined
                    : Icons.donut_large_rounded,
                size: 19,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(spec.title, style: theme.textTheme.titleMedium),
              ),
              if (spec.progress case final p?)
                Text(
                  '${(p * 100).round()}%',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
            ],
          ),
          if (spec.progress case final p?)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: p, begin: 0),
                duration: motion(context, 320),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => LinearProgressIndicator(
                  value: v,
                  backgroundColor: theme.colorScheme.primary.withValues(
                    alpha: .14,
                  ),
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          if (spec.detail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(spec.detail, style: theme.textTheme.bodyMedium),
            ),
          if (spec.controls.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final control in spec.controls)
                    if (control.active case final active?)
                      FilterChip(
                        label: Text(control.label),
                        selected: active,
                        onSelected: dispatch == null
                            ? null
                            : (_) => dispatch?.call(control.id),
                      )
                    else
                      OutlinedButton(
                        onPressed: dispatch == null
                            ? null
                            : () => dispatch?.call(control.id),
                        child: Text(control.label),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class LuaCard extends StatefulWidget {
  const LuaCard(this.id, {super.key});
  final String id;
  @override
  State<LuaCard> createState() => _LuaCardState();
}

class _LuaCardState extends State<LuaCard> {
  Object? _key;
  Future<WidgetSpec>? _future;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(LuaCard old) {
    super.didUpdateWidget(old);
    _update();
  }

  void _update() {
    final scope = WorkspaceScope.of(context);
    final source = scope?.desk.scripts[widget.id];
    if (scope == null || !scope.enabled.contains(widget.id) || source == null) {
      _key = null;
      _future = null;
      return;
    }
    final state = scope.desk.states[widget.id] ?? const <String, double>{};
    final key = (widget.id, source, scope.revision, state);
    if (_key == key) return;
    _key = key;
    _future = scope.load().then((tasks) async {
      if (!mounted || key != _key) throw StateError('Disabled');
      return const WidgetEngine().run(
        source,
        state: state,
        now: DateTime.now(),
        done: tasks.where((t) => t.done).length,
        total: tasks.length,
      );
    });
  }

  bool _sending = false;
  Future<void> _dispatch(String event) async {
    final scope = WorkspaceScope.of(context);
    final id = widget.id;
    final desk = scope?.desk;
    final source = desk?.scripts[id];
    if (_sending ||
        scope == null ||
        desk == null ||
        source == null ||
        !desk.extensions.contains(id)) {
      return;
    }
    final before = desk.states[id];
    setState(() => _sending = true);
    try {
      final tasks = await scope.load();
      if (!mounted ||
          !desk.extensions.contains(id) ||
          desk.scripts[id] != source) {
        return;
      }
      final result = await const WidgetEngine().run(
        source,
        state: before ?? const {},
        event: event,
        now: DateTime.now(),
        done: tasks.where((t) => t.done).length,
        total: tasks.length,
      );
      if (!mounted ||
          widget.id != id ||
          !identical(WorkspaceScope.of(context)?.desk, desk) ||
          !desk.extensions.contains(id) ||
          desk.scripts[id] != source) {
        return;
      }
      if (!identical(before, desk.states[id])) {
        throw StateError('Concurrent update');
      }
      desk.states[id] = result.state;
      scope.changed();
      _update();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось применить действие виджета. Повторите попытку.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null) {
      return const WidgetCard(
        WidgetSpec('Виджет отключён', 'Откройте «Виджеты» в меню вкладок.'),
      );
    }
    return FutureBuilder<WidgetSpec>(
      key: ValueKey(widget.id),
      future: _future,
      builder: (_, snapshot) {
        if (snapshot.hasError) {
          return const WidgetCard(
            WidgetSpec(
              'Ошибка Lua',
              'Проверьте код, формат результата и лимиты выполнения.',
            ),
          );
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        return WidgetCard(
          snapshot.requireData,
          dispatch: _sending || snapshot.connectionState != ConnectionState.done
              ? null
              : _dispatch,
        );
      },
    );
  }
}

class WidgetsPage extends StatelessWidget {
  const WidgetsPage({
    super.key,
    required this.desk,
    required this.changed,
    required this.openPanel,
  });
  final ValueChanged<String> openPanel;
  final Desk desk;
  final VoidCallback changed;
  Future<void> _edit(BuildContext context, String? id) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _ScriptDialog(id, desk),
    );
    if (result == null || !context.mounted) return;
    desk.scripts[result.$1] = result.$2;
    desk.extensions.remove(result.$1);
    desk.states.remove(result.$1);
    changed();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
      children: [
        Text('Виджеты', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Добавляйте блоки в заметку через /progress, /countdown и /widget. Эту вкладку можно закрепить рядом.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        Text('Расширения Lua', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (!Platform.isMacOS)
          const Text('Выполнение Lua доступно в сборке macOS.')
        else ...[
          const Text(
            'Включая расширение, вы разрешаете ему видеть дату и количество всех и завершённых задач. Запускайте только проверенный код.',
          ),
          for (final entry in desk.scripts.entries) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    scriptTitle(entry.key),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Tool(
                  Icons.code,
                  examples.containsKey(entry.key)
                      ? 'Код примера'
                      : 'Изменить код',
                  () => _edit(context, entry.key),
                ),
                if (!examples.containsKey(entry.key))
                  Tool(Icons.delete_outline, 'Удалить расширение', () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text('Удалить «${entry.key}»?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('Отмена'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Удалить'),
                          ),
                        ],
                      ),
                    );
                    if (ok != true || !context.mounted) return;
                    desk.extensions.remove(entry.key);
                    desk.scripts.remove(entry.key);
                    desk.states.remove(entry.key);
                    desk.changePath('/lua/${entry.key}', null);
                    changed();
                  }),
                Switch.adaptive(
                  value: desk.extensions.contains(entry.key),
                  onChanged: (v) {
                    if (v) {
                      desk.extensions.add(entry.key);
                    } else {
                      desk.extensions.remove(entry.key);
                    }
                    changed();
                  },
                ),
              ],
            ),
            if (desk.extensions.contains(entry.key))
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LuaCard(entry.key, key: ValueKey(entry.key)),
                  TextButton.icon(
                    onPressed: () => openPanel(entry.key),
                    icon: const Icon(Icons.dock_outlined, size: 17),
                    label: const Text('Открыть панель'),
                  ),
                ],
              ),
          ],
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _edit(context, null),
              icon: const Icon(Icons.add),
              label: const Text('Создать виджет Lua'),
            ),
          ),
        ],
      ],
    );
  }
}

class _ScriptDialog extends StatefulWidget {
  const _ScriptDialog(this.id, this.desk);
  final String? id;
  final Desk desk;
  @override
  State<_ScriptDialog> createState() => _ScriptDialogState();
}

class _ScriptDialogState extends State<_ScriptDialog> {
  late final name = TextEditingController(
    text: examples.containsKey(widget.id) ? null : widget.id,
  );
  late final code = TextEditingController(
    text: widget.desk.scripts[widget.id] ?? overviewLua,
  );
  String? error;
  @override
  void dispose() {
    name.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.id != null && !examples.containsKey(widget.id);
    return AlertDialog(
      scrollable: true,
      title: Text(editing ? 'Изменить виджет' : 'Новый виджет Lua'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              readOnly: editing,
              decoration: const InputDecoration(
                labelText: 'Идентификатор',
                hintText: 'my-widget',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: code,
              minLines: 8,
              maxLines: 16,
              style: const TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 13,
              ),
              decoration: InputDecoration(
                labelText: 'Lua 5.5 · API 2',
                errorText: error,
                errorMaxLines: 3,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final id = name.text.trim();
            if (!RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(id) ||
                (!editing && widget.desk.scripts.containsKey(id))) {
              setState(
                () => error =
                    'Укажите уникальное имя латиницей, начиная с маленькой буквы.',
              );
              return;
            }
            if (code.text.trim().isEmpty || code.text.length > 16000) {
              setState(() => error = 'Допустимо от 1 до 16 000 символов.');
              return;
            }
            Navigator.pop(context, (id, code.text));
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

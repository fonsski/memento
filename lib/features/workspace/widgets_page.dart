import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import 'preferences.dart';
import 'widget_engine.dart';
import 'extension_data.dart';
import 'extension_manifest.dart';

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
  ExtensionData? _data;
  Timer? _midnight;
  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }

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
      _midnight?.cancel();
      _data = null;
      _key = null;
      _future = null;
      return;
    }
    final state = scope.desk.states[widget.id] ?? const <String, double>{};
    final grants = scope.desk.grants[widget.id] ?? const <ExtensionAccess>{};
    final now = DateTime.now();
    final key = (
      widget.id,
      source,
      scope.revision,
      state,
      grants,
      DateUtils.dateOnly(now),
    );

    if (_key == key) return;
    _key = key;
    _midnight?.cancel();
    _midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        if (mounted) setState(_update);
      },
    );
    _data = null;
    _future = scope.load().then((data) async {
      if (!mounted || key != _key) throw StateError('Disabled');
      _data = data;
      final tasks = data.tasks;
      return const WidgetEngine().run(
        source,
        state: state,
        input: data.input(grants),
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
    final data = _data;
    if (data == null) return;
    final key = _key;
    final grants = desk.grants[id] ?? const <ExtensionAccess>{};
    final before = desk.states[id];
    setState(() => _sending = true);
    try {
      final tasks = data.tasks;
      final result = await const WidgetEngine().run(
        source,
        state: before ?? const {},
        event: event,
        input: data.input(grants),
        now: DateTime.now(),
        done: tasks.where((t) => t.done).length,
        total: tasks.length,
      );
      if (!mounted ||
          widget.id != id ||
          key != _key ||
          !identical(WorkspaceScope.of(context)?.desk, desk) ||
          !desk.extensions.contains(id) ||
          desk.scripts[id] != source) {
        return;
      }
      if (!identical(before, desk.states[id])) {
        throw StateError('Concurrent update');
      }
      if (result.action case final action?) {
        final request = action.prepare(data, grants);
        if (!await scope.perform(id, request)) return;
        if (!identical(desk.states[id], before) ||
            desk.scripts[id] != source ||
            !desk.extensions.contains(id)) {
          return;
        }
      }
      desk.states[id] = result.state;
      if (mounted) {
        scope.changed();
        _update();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? error.message
                  : 'Не удалось применить действие виджета. Повторите попытку.',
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

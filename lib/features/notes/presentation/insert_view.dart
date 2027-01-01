import 'choose_clock.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/widgets/workbench.dart';
import '../../workspace/preferences.dart';
import '../../workspace/widget_engine.dart';
import '../../workspace/widgets_page.dart';
import '../domain/insert.dart';
import '../domain/plan.dart';

Future<Insert?> configureInsert(
  BuildContext context,
  InsertKind kind, {
  Insert? existing,
  String? source,
}) {
  final ids = WorkspaceScope.of(context)?.enabled.toList() ?? [];
  return showDialog<Insert>(
    context: context,
    builder: (_) => _InsertDialog(kind, existing, source, ids),
  );
}

class _InsertDialog extends StatefulWidget {
  const _InsertDialog(this.kind, this.existing, this.source, this.ids);
  final InsertKind kind;
  final Insert? existing;
  final String? source;
  final List<String> ids;
  @override
  State<_InsertDialog> createState() => _InsertDialogState();
}

class _InsertDialogState extends State<_InsertDialog> {
  late final title = TextEditingController(text: widget.existing?.title);
  late final data = TextEditingController(
    text:
        widget.existing?.value ??
        widget.source ??
        switch (widget.kind) {
          InsertKind.progress => '50',
          InsertKind.countdown => dayKey(
            DateTime.now().add(const Duration(days: 7)),
          ),
          InsertKind.widget => widget.ids.firstOrNull ?? '',
          _ => '',
        },
  );
  String? error;
  late bool notify = widget.existing?.notify ?? false;

  Widget _countdown() {
    final d = DateTime.parse(data.text);
    final timed = data.text.contains('T');
    void update(DateTime date, bool withTime) {
      setState(() {
        error = null;
        data.text = withTime ? minuteKey(date) : dayKey(date);
        if (!withTime) notify = false;
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(dayKey(d)),
              onPressed: () async {
                final day = await showDatePicker(
                  context: context,
                  initialDate: d,
                  firstDate: DateTime(1),
                  lastDate: DateTime(9999, 12, 31),
                );
                if (day != null && mounted) {
                  update(
                    DateTime(day.year, day.month, day.day, d.hour, d.minute),
                    timed,
                  );
                }
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(timed ? clockLabel(d) : 'Добавить время'),
              onPressed: () async {
                final time = await chooseClock(
                  context,
                  timed ? d : null,
                  title: 'Время окончания',
                );
                if (time != null && mounted) {
                  update(
                    DateTime(d.year, d.month, d.day, time.hour, time.minute),
                    true,
                  );
                }
              },
            ),
            if (timed)
              Tool(Icons.close, 'Убрать время', () => update(d, false)),
          ],
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (timed && Platform.isMacOS)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Напомнить в конце'),
            value: notify,
            onChanged: (value) => setState(() {
              notify = value;
              error = null;
            }),
          ),
      ],
    );
  }

  @override
  void dispose() {
    title.dispose();
    data.dispose();
    super.dispose();
  }

  void _apply() {
    final kind = widget.kind;
    var value = data.text.trim();
    if (kind == InsertKind.embed || kind == InsertKind.bookmark) {
      final uri = embedAddress(value);
      if (uri == null) {
        setState(
          () => error = 'Укажите HTTPS-ссылку или iframe с HTTPS-адресом.',
        );
        return;
      }
      value = uri.toString();
    }
    if (notify && !DateTime.parse(value).isAfter(DateTime.now())) {
      setState(() => error = 'Для напоминания выберите время в будущем.');
      return;
    }
    if (value.isEmpty) {
      setState(() => error = 'Заполните содержимое блока.');
      return;
    }
    Navigator.pop(
      context,
      Insert(
        kind,
        value,
        title: title.text.trim(),
        notify: notify,
        height: widget.existing?.height ?? 280,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final html = kind == InsertKind.html;
    return AlertDialog(
      scrollable: true,
      title: Text(kind.label),
      content: SizedBox(
        width: 530,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (kind != InsertKind.widget) ...[
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Подпись'),
              ),
              const SizedBox(height: 14),
            ],
            switch (kind) {
              InsertKind.progress => Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: double.parse(data.text),
                      max: 100,
                      divisions: 100,
                      onChanged: (v) =>
                          setState(() => data.text = v.round().toString()),
                    ),
                  ),
                  Text('${data.text}%'),
                ],
              ),
              InsertKind.countdown => _countdown(),
              InsertKind.widget =>
                widget.ids.isEmpty
                    ? const Text(
                        'Сначала включите расширение в разделе «Виджеты».',
                      )
                    : Wrap(
                        spacing: 6,
                        children: [
                          for (final id in widget.ids)
                            ChoiceChip(
                              label: Text(id),
                              selected: id == data.text,
                              onSelected: (_) => setState(() => data.text = id),
                            ),
                        ],
                      ),
              _ => TextField(
                controller: data,
                autofocus: true,
                minLines: html ? 7 : 1,
                maxLines: html ? 15 : 4,
                decoration: InputDecoration(
                  labelText: html ? 'Исходный HTML' : 'Ссылка или код iframe',
                  errorText: error,
                ),
              ),
            },
            if (html)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Локальный HTML и CSS. Для интерактивного сайта используйте /embed.',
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
          onPressed:
              kind == InsertKind.widget && !widget.ids.contains(data.text)
              ? null
              : _apply,
          child: Text(widget.existing == null ? 'Вставить' : 'Применить'),
        ),
      ],
    );
  }
}

class InsertView extends StatefulWidget {
  const InsertView(
    this.item, {
    super.key,
    required this.change,
    required this.remove,
  });
  final Insert item;
  final ValueChanged<Insert> change;
  final VoidCallback remove;
  @override
  State<InsertView> createState() => _InsertViewState();
}

class _InsertViewState extends State<InsertView> {
  bool _show = false;
  double? _height;
  Timer? _timer;
  int _reload = 0;
  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (widget.item.kind != InsertKind.countdown) return;
    final now = DateTime.now();
    _timer = Timer(
      widget.item.timed
          ? Duration(milliseconds: 60000 - now.millisecondsSinceEpoch % 60000)
          : DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        if (mounted) {
          setState(() {});
          _schedule();
        }
      },
    );
  }

  @override
  void didUpdateWidget(InsertView old) {
    super.didUpdateWidget(old);
    if (old.item.value != widget.item.value ||
        old.item.kind != widget.item.kind) {
      _show = false;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _edit() async {
    final updated = await configureInsert(
      context,
      widget.item.kind,
      existing: widget.item,
    );
    if (updated != null && mounted) widget.change(updated);
  }

  Future<void> _open(Uri url) async {
    try {
      if (await WidgetEngine.channel.invokeMethod<bool>(
            'open',
            url.toString(),
          ) ==
          true) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось открыть оригинал')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final title = item.title.isEmpty ? item.kind.label : item.title;
    final theme = Theme.of(context);
    final address =
        item.kind == InsertKind.bookmark || item.kind == InsertKind.embed
        ? embedAddress(item.value)
        : null;
    final web = item.kind == InsertKind.html || item.kind == InsertKind.embed;
    final showing = web && Platform.isMacOS && (address == null || _show);
    final height = _height ?? item.height;
    Widget content() {
      switch (item.kind) {
        case InsertKind.progress:
          return WidgetCard(
            WidgetSpec(title, '', progress: int.parse(item.value) / 100),
          );
        case InsertKind.countdown:
          return WidgetCard(
            WidgetSpec(title, countdownLabel(item, DateTime.now())),
          );
        case InsertKind.widget:
          return LuaCard(item.value);
        case InsertKind.bookmark:
          return ListTile(
            leading: const Icon(Icons.bookmark_border),
            title: Text(item.title.isEmpty ? address!.host : title),
            subtitle: Text(
              item.value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _open(address!),
          );
        case InsertKind.embed:
        case InsertKind.html:
          if (!Platform.isMacOS) return SelectableText(item.value);
          if (!showing) {
            return Padding(
              padding: const EdgeInsets.all(14),
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.public, size: 17),
                label: Text(
                  'Загрузить ${address!.host}',
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () => setState(() => _show = true),
              ),
            );
          }
          return Column(
            children: [
              SizedBox(
                height: height,
                child: AppKitView(
                  key: ValueKey((item.value, _reload)),
                  viewType: 'memento/embed',
                  creationParamsCodec: const StandardMessageCodec(),
                  creationParams: address == null
                      ? {'html': item.value}
                      : {'url': playerAddress(address).toString()},
                ),
              ),
              MouseRegion(
                cursor: SystemMouseCursors.resizeUpDown,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (e) => setState(
                    () => _height = ((_height ?? item.height) + e.delta.dy)
                        .clamp(120.0, 900.0),
                  ),
                  onVerticalDragCancel: () => setState(() => _height = null),
                  onVerticalDragEnd: (_) {
                    widget.change(item.resize(_height ?? item.height));
                    setState(() => _height = null);
                  },
                  child: const SizedBox(
                    width: double.infinity,
                    height: 20,
                    child: Icon(Icons.drag_handle, size: 18),
                  ),
                ),
              ),
            ],
          );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (web)
          Row(
            children: [
              Expanded(
                child: Text(
                  item.title.isNotEmpty ? title : address?.host ?? title,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (showing)
                Tool(
                  Icons.refresh,
                  'Перезагрузить',
                  () => setState(() => _reload++),
                ),
              if (_show)
                Tool(
                  Icons.visibility_off_outlined,
                  'Выгрузить сайт',
                  () => setState(() => _show = false),
                ),
              if (address != null)
                Tool(
                  Icons.open_in_new,
                  'Открыть оригинал',
                  () => _open(address),
                ),
            ],
          ),
        content(),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (address != null)
              Tool(
                Icons.copy_rounded,
                'Копировать ссылку',
                () => Clipboard.setData(ClipboardData(text: item.value)),
              ),
            Tool(Icons.tune_rounded, 'Изменить вставку', _edit),
            Tool(Icons.delete_outline, 'Удалить вставку', widget.remove),
          ],
        ),
      ],
    );
  }
}

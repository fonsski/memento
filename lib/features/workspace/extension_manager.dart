import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import 'desk.dart';
import 'widget_engine.dart';
import 'extension_manifest.dart';
import 'widgets_page.dart';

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
  bool validating = false;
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
                labelText: 'Lua 5.5 · API 3',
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
          onPressed: validating
              ? null
              : () async {
                  final id = name.text.trim();
                  final source = code.text;
                  if (!RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(id) ||
                      (!editing && widget.desk.scripts.containsKey(id))) {
                    setState(
                      () => error =
                          'Укажите уникальное имя латиницей, начиная с маленькой буквы.',
                    );
                    return;
                  }
                  if (code.text.trim().isEmpty || code.text.length > 16000) {
                    setState(
                      () => error = 'Допустимо от 1 до 16 000 символов.',
                    );
                    return;
                  }
                  try {
                    if (ExtensionManifest.parse(code.text, id).id != id) {
                      throw const FormatException(
                        'Идентификатор должен совпадать с @id в коде.',
                      );
                    }
                    setState(() => validating = true);
                    await const WidgetEngine().validate(source);
                    if (!context.mounted) return;
                    if (source == code.text && id == name.text.trim()) {
                      Navigator.pop(context, (id, source));
                    }
                  } on FormatException catch (e) {
                    if (mounted) setState(() => error = e.message);
                  } catch (_) {
                    if (mounted) {
                      setState(() => error = 'Не удалось проверить код Lua.');
                    }
                  } finally {
                    if (mounted) setState(() => validating = false);
                  }
                },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

class WidgetsPage extends StatefulWidget {
  const WidgetsPage({
    super.key,
    required this.desk,
    required this.changed,
    required this.openPanel,
  });
  final ValueChanged<String> openPanel;
  final Desk desk;
  final VoidCallback changed;
  @override
  State<WidgetsPage> createState() => _WidgetsPageState();
}

class _WidgetsPageState extends State<WidgetsPage> {
  Desk get desk => widget.desk;
  bool _installing = false;
  bool _searching = false;
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _error(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _edit(String? id) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _ScriptDialog(id, desk),
    );
    if (result == null || !mounted || desk.scripts[result.$1] == result.$2) {
      return;
    }
    try {
      desk.install(
        result.$1,
        result.$2,
        update: desk.scripts.containsKey(result.$1),
      );
      _clear();
      widget.changed();
    } on FormatException catch (e) {
      _error(e.message);
    }
  }

  void _clear() {
    _query = '';
    _search.clear();
    _searching = false;
  }

  Future<void> _install() async {
    if (_installing) return;
    final original = desk;
    setState(() => _installing = true);
    try {
      const engine = WidgetEngine();
      final file = await engine.pick();
      if (file == null || !mounted || desk != original) return;
      final manifest = ExtensionManifest.parse(file.$2, file.$1);
      final id = manifest.id;
      if (examples.containsKey(id)) {
        throw const FormatException(
          'Идентификатор занят встроенным расширением.',
        );
      }
      final old = desk.scripts[id];
      if (old == file.$2) {
        throw const FormatException('Эта версия уже установлена.');
      }
      await engine.validate(file.$2);
      if (!mounted || desk != original) return;
      final update = old != null;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(
            update ? 'Обновить расширение?' : 'Установить расширение?',
          ),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(manifest.name, style: Theme.of(c).textTheme.titleMedium),
                Text(
                  '$id  ·  ${update ? "${desk.manifest(id).version} → " : ""}${manifest.version}',
                ),
                const SizedBox(height: 14),
                if (update)
                  const Text(
                    'Прежний код будет заменён. Разрешения и состояние сбросятся.',
                  ),
                const Text(
                  'После установки расширение будет выключено. Включайте только проверенный код.',
                ),
                const Divider(height: 24),
                const Text('Базовый доступ к дате и счётчикам задач'),
                for (final access in manifest.requested)
                  Text('• ${access.label}'),
                const SizedBox(height: 12),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(c).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      file.$2,
                      style: const TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(update ? 'Обновить' : 'Установить'),
            ),
          ],
        ),
      );
      if (accepted != true ||
          !mounted ||
          desk != original ||
          desk.scripts[id] != old) {
        return;
      }
      desk.install(id, file.$2, update: update);
      _clear();
      widget.changed();
    } on FormatException catch (e) {
      _error(e.message);
    } catch (_) {
      _error(
        'Не удалось установить расширение. Выберите текстовый файл .lua в UTF-8 размером до 64 000 байт.',
      );
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  Future<void> _enable(String id) async {
    final manifest = desk.manifest(id);
    final checked = <ExtensionAccess>{...?desk.grants[id]};
    if (manifest.requested.isNotEmpty) {
      final enabled = desk.extensions.contains(id);
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
            scrollable: true,
            title: Text('Доступ · ${manifest.name}'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Выберите разрешения для этого хранилища. Запись потребует отдельного подтверждения. Без доступа некоторые функции могут быть недоступны.',
                  ),
                  const SizedBox(height: 12),
                  for (final access in manifest.requested)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(access.label),
                      subtitle: Text(access.id),
                      value: checked.contains(access),
                      onChanged: (v) => update(() {
                        if (v == true) {
                          checked.add(access);
                        } else {
                          checked.remove(access);
                        }
                      }),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(enabled ? 'Сохранить' : 'Включить'),
              ),
            ],
          ),
        ),
      );
      if (ok != true || !mounted) return;
    }
    desk.enable(id, checked);
    widget.changed();
  }

  Future<void> _remove(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Удалить «${desk.manifest(id).name}»?'),
        content: const Text(
          'Код и локальное состояние будут удалены, панели закроются во всех пространствах. Заметки и исходный файл останутся.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    desk.uninstall(id);
    widget.changed();
  }

  Widget _entry(ExtensionManifest manifest) {
    final id = manifest.id;
    final active = desk.extensions.contains(id);
    final builtin = examples.containsKey(id);
    final theme = Theme.of(context);
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(manifest.name, style: theme.textTheme.titleSmall),
                    Text(
                      '${builtin ? "Встроенное" : id}  ·  ${manifest.version}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Tool(
                Icons.code,
                builtin ? 'Код примера' : 'Изменить код',
                () => _edit(id),
              ),
              if (!builtin)
                Tool(
                  Icons.delete_outline,
                  'Удалить расширение',
                  () => _remove(id),
                ),
              Tooltip(
                message: active ? 'Выключить $id' : 'Включить $id',
                child: Switch.adaptive(
                  value: active,
                  onChanged: (v) {
                    if (v) {
                      _enable(id);
                    } else {
                      desk.disable(id);
                      widget.changed();
                    }
                  },
                ),
              ),
            ],
          ),
          if (manifest.requested.isNotEmpty)
            TextButton.icon(
              onPressed: () => _enable(id),
              icon: const Icon(Icons.shield_outlined, size: 16),
              label: Text(
                'Разрешения · ${desk.grants[id]?.length ?? 0} из ${manifest.requested.length}',
              ),
            ),
          if (active) ...[
            const SizedBox(height: 10),
            LuaCard(id),
            TextButton.icon(
              onPressed: () => widget.openPanel(id),
              icon: const Icon(Icons.dock_outlined, size: 17),
              label: const Text('Открыть панель'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final manifests = desk.scripts.keys
        .map(desk.manifest)
        .where((m) => '${m.name} ${m.id}'.toLowerCase().contains(_query))
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Расширения', style: theme.textTheme.headlineSmall),
            ),
            if (Platform.isMacOS)
              Tool(
                _searching ? Icons.close : Icons.search,
                'Поиск расширений',
                () => setState(() {
                  if (_searching) {
                    _clear();
                  } else {
                    _searching = true;
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Вставьте карточку в заметку командой /widget или откройте её в отдельной панели.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 18),
        if (!Platform.isMacOS)
          const Text('Выполнение Lua доступно в сборке macOS.')
        else ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _installing ? null : _install,
                icon: const Icon(Icons.file_open_outlined, size: 17),
                label: const Text('Установить из файла'),
              ),
              OutlinedButton.icon(
                onPressed: () => _edit(null),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Создать виджет Lua'),
              ),
            ],
          ),
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: TextField(
                autofocus: true,
                controller: _search,
                onChanged: (q) =>
                    setState(() => _query = q.trim().toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Название или идентификатор',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
          const SizedBox(height: 22),
          Text(
            'Включено · ${desk.extensions.length} из ${desk.scripts.length}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'Включённые расширения видят дату и счётчики задач. Дополнительный доступ выбираете вы.',
          ),
          const SizedBox(height: 10),
          if (manifests.isEmpty) const Text('Расширения не найдены'),
          for (final manifest in manifests) ...[
            const Divider(),
            _entry(manifest),
          ],
        ],
      ],
    );
  }
}

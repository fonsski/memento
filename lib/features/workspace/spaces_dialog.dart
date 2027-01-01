import 'package:flutter/material.dart';
import 'desk.dart';

typedef SpaceChange = void Function(Desk);

class SpacesDialog extends StatelessWidget {
  const SpacesDialog(this.desk, {super.key});
  final Desk desk;

  Future<void> _name(
    BuildContext context, {
    String? rename,
    bool copy = false,
  }) async {
    var name = rename ?? '';
    final value = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          void submit() {
            if (desk.available(name)) Navigator.pop(c, name);
          }

          return AlertDialog(
            scrollable: true,
            title: Text(
              rename != null
                  ? 'Переименовать пространство'
                  : copy
                  ? 'Копия пространства'
                  : 'Новое пространство',
            ),
            content: TextFormField(
              initialValue: rename,
              autofocus: true,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: 'Название',
                errorText:
                    name.isEmpty || name == rename || desk.available(name)
                    ? null
                    : 'Название уже занято',
              ),
              onChanged: (s) => update(() => name = s.trim()),
              onFieldSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: desk.available(name) ? submit : null,
                child: Text(rename == null ? 'Создать' : 'Сохранить'),
              ),
            ],
          );
        },
      ),
    );
    if (value == null || !context.mounted) return;
    Navigator.pop<SpaceChange>(
      context,
      (d) => rename != null
          ? d.renameSpace(rename, value)
          : d.create(value, copy: copy),
    );
  }

  Future<void> _delete(BuildContext context, String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('Удалить «$name»?'),
        content: const Text(
          'Удалится только раскладка. Все заметки останутся в хранилище.',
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
    if (yes == true && context.mounted) {
      Navigator.pop<SpaceChange>(context, (d) => d.removeSpace(name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Рабочие пространства'),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (desk.active.isEmpty)
                const Text('Временную раскладку можно сохранить как копию.'),
              for (final e in desk.spaces.entries)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selected: e.key == desk.active,
                  selectedTileColor: theme.colorScheme.primary.withValues(
                    alpha: .08,
                  ),
                  leading: Icon(
                    e.key == desk.active
                        ? Icons.check_circle_outline
                        : Icons.dashboard_outlined,
                  ),
                  title: Text(
                    e.key,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    'Вкладок · ${e.value.tabs.length}    Панелей · ${e.value.selected.keys.where((d) => d != Dock.center).length}',
                  ),
                  onTap: () => Navigator.pop<SpaceChange>(
                    context,
                    e.key == desk.active ? null : (d) => d.activate(e.key),
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Действия · ${e.key}',
                    onSelected: (action) => action == 'rename'
                        ? _name(context, rename: e.key)
                        : _delete(context, e.key),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'rename',
                        child: Text('Переименовать'),
                      ),
                      if (desk.spaces.length > 1)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Удалить'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => _name(context, copy: true),
          icon: const Icon(Icons.copy_outlined),
          label: const Text('Копия текущего'),
        ),
        FilledButton.icon(
          onPressed: () => _name(context),
          icon: const Icon(Icons.add),
          label: const Text('Новое'),
        ),
      ],
    );
  }
}

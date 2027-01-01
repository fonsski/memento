import 'extension_data.dart';
import 'package:flutter/material.dart';
import 'desk.dart';

class WorkspaceScope extends InheritedWidget {
  const WorkspaceScope({
    super.key,
    required this.revision,
    required this.desk,
    required this.changed,
    required this.load,
    required this.perform,
    required this.wide,
    required this.enabled,
    required super.child,
  });
  final Future<ExtensionData> Function() load;
  final Future<bool> Function(String id, ExtensionRequest request) perform;
  final int revision;
  final Desk desk;
  final VoidCallback changed;
  final bool wide;
  final Set<String> enabled;
  static WorkspaceScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkspaceScope>();
  @override
  bool updateShouldNotify(WorkspaceScope old) =>
      revision != old.revision || wide != old.wide || enabled != old.enabled;
}

class Preferences extends StatelessWidget {
  const Preferences({
    super.key,
    required this.desk,
    required this.changed,
    required this.vault,
    required this.themes,
    required this.sync,
    required this.path,
    required this.widgets,
  });
  final Desk desk;
  final VoidCallback changed, vault, widgets;
  final VoidCallback? themes, sync;
  final String path;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 22, 12, 6),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    Widget toggle(String label, bool value, ValueChanged<bool> change) =>
        SwitchListTile.adaptive(
          title: Text(label),
          value: value,
          onChanged: (v) {
            change(v);
            changed();
          },
        );
    Widget action(
      IconData icon,
      String name,
      VoidCallback? tap, {
      String? subtitle,
    }) => ListTile(
      leading: Icon(icon, size: 20),
      title: Text(name),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: tap,
      enabled: tap != null,
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 26, 16, 50),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text('Настройки', style: theme.textTheme.headlineSmall),
            ),
            section('Оформление'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final entry in {
                    'system': 'Системная',
                    'light': 'Светлая',
                    'dark': 'Тёмная',
                  }.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: desk.mode == entry.key,
                      onSelected: (_) {
                        desk.mode = entry.key;
                        changed();
                      },
                    ),
                ],
              ),
            ),
            action(Icons.palette_outlined, 'Палитра', themes),
            ListTile(
              title: Text('Масштаб текста · ${(desk.scale * 100).round()}%'),
              subtitle: Slider(
                min: .85,
                max: 1.3,
                divisions: 9,
                value: desk.scale,
                onChanged: (v) {
                  desk.scale = v;
                  changed();
                },
              ),
            ),
            toggle(
              'Уменьшить движение',
              desk.reduceMotion,
              (v) => desk.reduceMotion = v,
            ),
            toggle('Страница во всю ширину', desk.wide, (v) => desk.wide = v),
            const Divider(),
            section('Рабочее пространство'),
            toggle(
              'Навигация справа',
              desk.railRight,
              (v) => desk.railRight = v,
            ),
            toggle(
              'Восстанавливать вкладки и панели',
              desk.restore,
              (v) => desk.restore = v,
            ),
            action(Icons.space_dashboard_outlined, 'Сбросить раскладку', () {
              desk.reset();
              changed();
            }),
            action(Icons.widgets_outlined, 'Виджеты и расширения', widgets),
            const Divider(),
            section('Данные'),
            action(
              Icons.folder_open_outlined,
              'Выбрать хранилище',
              vault,
              subtitle: path,
            ),
            action(Icons.sync, 'Синхронизация устройств', sync),
            section('О приложении'),
            const ListTile(
              title: Text('Memento'),
              subtitle: Text('Версия 1.3.0 · сборка 4'),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/theme/memento_colors.dart';
import '../../../core/widgets/workbench.dart';

const templates = [
  (Icons.description_outlined, 'Чистый лист', ''),
  (
    Icons.view_kanban_outlined,
    'Проект',
    '## Цель\n\nОпишите результат, которого хотите достичь.\n\n## Задачи\n\n| Задача | Статус | Срок |\n| --- | --- | --- |\n| Определить этапы | В работе | |\n| Собрать материалы | Запланировано | |\n| Подвести итоги | Запланировано | |',
  ),
  (
    Icons.groups_outlined,
    'Встреча',
    '## Повестка\n\n- Обсудить открытые вопросы\n\n## Решения\n\n## Следующие шаги\n\n- [ ] Отправить итоги участникам',
  ),
  (
    Icons.task_alt_rounded,
    'План дня',
    '## Самое важное\n\n- [ ] Главная задача\n\n## Если останется время\n\n- [ ] Разобрать входящие\n\n## Итоги дня',
  ),
];

class WorkspaceRail extends StatelessWidget {
  const WorkspaceRail({
    super.key,
    required this.tree,
    required this.space,
    required this.spaces,
    required this.settings,
    required this.graphActive,
    required this.tasksActive,
    required this.tasks,
    required this.graph,
    required this.search,
    required this.newNote,
    required this.newFolder,
    required this.vault,
    required this.themes,
    required this.sync,
    required this.create,
  });
  final Widget tree;
  final String space;
  final VoidCallback spaces;
  final VoidCallback settings;
  final bool graphActive, tasksActive;
  final VoidCallback tasks;
  final VoidCallback graph, search, newNote, newFolder, vault;
  final VoidCallback? themes, sync;
  final ValueChanged<int> create;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MementoColors>()!;
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget action(
      IconData icon,
      String name,
      VoidCallback tap, {
      bool active = false,
      String? shortcut,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: active ? colors.activeOverlay : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 19,
                    color: active ? theme.colorScheme.primary : muted,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (shortcut != null)
                    Text(shortcut, style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: colors.navPanel,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final short = box.maxHeight < 405;
                  final header = Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 6, bottom: 20),
                          child: Row(
                            children: [
                              const MementoMark(),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Мои записи',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Tool(
                                Icons.note_add_outlined,
                                'Новая заметка',
                                newNote,
                              ),
                            ],
                          ),
                        ),
                        Tooltip(
                          message: 'Рабочие пространства',
                          child: action(
                            Icons.dashboard_outlined,
                            space.isEmpty ? 'Временное' : space,
                            spaces,
                            shortcut: theme.platform == TargetPlatform.macOS
                                ? '⇧ ⌘ P'
                                : 'Ctrl ⇧ P',
                          ),
                        ),
                        action(
                          Icons.search,
                          'Поиск',
                          search,
                          shortcut:
                              theme.platform == TargetPlatform.iOS ||
                                  theme.platform == TargetPlatform.macOS
                              ? '⌘ K'
                              : 'Ctrl K',
                        ),
                        action(
                          Icons.check_circle_outline_rounded,
                          'Планировщик',
                          tasks,
                          active: tasksActive,
                          shortcut: theme.platform == TargetPlatform.macOS
                              ? '⌘ J'
                              : 'Ctrl J',
                        ),
                        action(
                          Icons.hub_outlined,
                          'Граф связей',
                          graph,
                          active: graphActive,
                        ),
                        action(
                          Icons.dashboard_customize_outlined,
                          'Шаблоны',
                          () => showTemplates(context, create),
                        ),
                        const SizedBox(height: 21),
                        Row(
                          children: [
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Документы',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Tool(
                              Icons.create_new_folder_outlined,
                              'Новая папка',
                              newFolder,
                              iconSize: 17,
                            ),
                            Tool(
                              Icons.add,
                              'Создать документ',
                              newNote,
                              iconSize: 18,
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                  if (short) {
                    return SingleChildScrollView(
                      child: Column(
                        children: [
                          header,
                          SizedBox(height: 220, child: tree),
                        ],
                      ),
                    );
                  }
                  return Column(
                    children: [
                      header,
                      Expanded(child: tree),
                    ],
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(15, 10, 10, 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: [
                  Tool(
                    Icons.folder_open_outlined,
                    'Расположение хранилища',
                    vault,
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: vault,
                      child: Text(
                        'Хранилище',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ),
                  Tool(Icons.sync, 'Синхронизация', sync),
                  Tool(Icons.palette_outlined, 'Тема оформления', themes),
                  Tool(Icons.settings_outlined, 'Настройки', settings),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MementoMark extends StatelessWidget {
  const MementoMark({super.key});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: scheme.onSurface,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: -.20,
            child: Container(
              width: 14,
              height: 18,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: scheme.primary,
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(2, 0),
            child: Transform.rotate(
              angle: .12,
              child: Container(
                width: 13,
                height: 17,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Icon(
                  Icons.short_text_rounded,
                  size: 13,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showTemplates(
  BuildContext context,
  ValueChanged<int> create,
) async {
  final choice = await showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Создать по шаблону'),
      children: [
        for (final (i, t) in templates.indexed)
          ListTile(
            leading: Icon(t.$1),
            title: Text(t.$2),
            onTap: () => Navigator.pop(context, i),
          ),
      ],
    ),
  );
  if (choice != null && context.mounted) create(choice);
}

class StartPage extends StatelessWidget {
  const StartPage({super.key, required this.create, required this.search});
  final ValueChanged<int> create;
  final VoidCallback search;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Entrance(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 492),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(size: const Size(204, 130), painter: _Pages(theme)),
                const SizedBox(height: 18),
                Text(
                  'Memento',
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Место, где мысли остаются навсегда.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 26),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => create(0),
                      icon: const Icon(Icons.add_rounded, size: 19),
                      label: const Text('Новый документ'),
                    ),
                    OutlinedButton.icon(
                      onPressed: search,
                      icon: const Icon(Icons.manage_search_rounded, size: 19),
                      label: const Text('Найти заметку'),
                    ),
                  ],
                ),
                const SizedBox(height: 40),
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        'Начать с шаблона',
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 13),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (i, t) in templates.indexed.skip(1))
                      TextButton.icon(
                        onPressed: () => create(i),
                        icon: Icon(t.$1, size: 18),
                        label: Text(t.$2),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.onSurface,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pages extends CustomPainter {
  _Pages(this.theme);
  final ThemeData theme;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = theme.colorScheme.onSurface;
    final blue = theme.colorScheme.primary;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.translate(size.width / 2, size.height / 2);
    for (final i in [-1, 1, 0]) {
      canvas.save();
      canvas.translate(i * 36.0, i == 0 ? -3 : 6);
      canvas.rotate(i * .27);
      final rect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-36, -47, 72, 94),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, Paint()..color = theme.colorScheme.surface);
      if (i != 0) {
        canvas.drawRRect(
          rect,
          Paint()..color = blue.withValues(alpha: i == 1 ? .15 : .07),
        );
      }
      canvas.drawRRect(
        rect,
        pen..color = ink.withValues(alpha: i == 0 ? .84 : .45),
      );
      for (int y = -27; y < 34; y += 13) {
        canvas.drawLine(
          Offset(-22, y.toDouble()),
          Offset(y == 25 ? 7 : 22, y.toDouble()),
          pen..color = ink.withValues(alpha: .26),
        );
      }
      if (i == 0) {
        canvas.drawLine(
          const Offset(-21, -27),
          const Offset(9, -27),
          pen
            ..color = ink
            ..strokeWidth = 3,
        );
        canvas.drawLine(
          const Offset(-21, -1),
          const Offset(19, -1),
          pen
            ..color = blue.withValues(alpha: .4)
            ..strokeWidth = 7,
        );
      }
      canvas.restore();
    }
    canvas.save();
    canvas.translate(32, 8);
    canvas.rotate(.68);
    final pencil = Path()
      ..moveTo(-6, -44)
      ..lineTo(6, -44)
      ..lineTo(6, 34)
      ..lineTo(0, 46)
      ..lineTo(-6, 34)
      ..close();
    canvas.drawPath(pencil, Paint()..color = blue);
    canvas.drawPath(
      pencil,
      pen
        ..strokeWidth = 1.5
        ..color = ink,
    );
    canvas.drawLine(
      const Offset(-5, -34),
      const Offset(5, -34),
      pen..color = Colors.white,
    );
    canvas.drawLine(const Offset(-5, 34), const Offset(5, 34), pen);
    canvas.restore();
    for (final (x, y) in [(-87.0, -37.0), (75.0, -48.0), (-70.0, -50.0)]) {
      canvas.drawLine(Offset(x - 4, y), Offset(x + 4, y), pen..color = blue);
      canvas.drawLine(Offset(x, y - 4), Offset(x, y + 4), pen);
    }
  }

  @override
  bool shouldRepaint(_Pages oldDelegate) => theme != oldDelegate.theme;
}

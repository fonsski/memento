import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../domain/task_search.dart';
import '../../../core/widgets/workbench.dart';
import '../../../core/widgets/load_view.dart';
import '../domain/planner.dart';
import '../domain/task_schedule.dart';
import '../domain/quick_entry.dart';
import 'task_calendar.dart';
import 'periodic_actions.dart';
import '../domain/periodic_notes.dart';
import 'task_sections.dart';
import 'task_editor.dart';
import 'task_groups.dart';
import 'task_card.dart';
import 'project_shelf.dart';

const _lists = {
  TaskList.inbox: ('Входящие', Icons.inbox_rounded, Color(0xff4382ed)),
  TaskList.today: ('Сегодня', Icons.star_rounded, Color(0xffefae1f)),
  TaskList.upcoming: (
    'Предстоящие',
    Icons.calendar_month_rounded,
    Color(0xffe76872),
  ),
  TaskList.someday: (
    'Когда-нибудь',
    Icons.inventory_2_outlined,
    Color(0xff9874da),
  ),
  TaskList.done: ('Завершённые', Icons.check_circle_rounded, Color(0xff30ac87)),
};

class TaskView extends StatefulWidget {
  const TaskView({
    super.key,
    required this.planner,
    required this.open,
    required this.save,
    required this.input,
    this.revision = 0,
    this.calendar,
    this.refreshReminders,
  });
  final int revision;
  final (DateTime, int)? calendar;
  final Planner planner;
  final Future<void> Function(String path, {NoteTask? task}) open;
  final Future<bool> Function(Future<void> Function()) save;
  final FocusNode input;
  final VoidCallback? refreshReminders;
  @override
  State<TaskView> createState() => _TaskViewState();
}

class _TaskViewState extends State<TaskView> {
  final _searchField = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  bool _searching = false;

  Future<void> _source(NoteTask task) async {
    await widget.open(task.path, task: task);
    if (mounted) _refresh();
  }

  Future<void> _openPeriod(NotePeriod period, DateTime day) async {
    if (_pending) return;
    _pending = true;
    try {
      String? path;
      final ok = await widget.save(() async {
        path = await PeriodicNotes(widget.planner.repository).open(period, day);
      });
      final target = path;
      if (!mounted || !ok || target == null) return;
      await widget.open(target);
      if (mounted) _refresh();
    } finally {
      _pending = false;
    }
  }

  void _search(bool enabled) {
    if (!enabled) _searchField.clear();
    setState(() => _searching = enabled);
    if (enabled) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _searchFocus.requestFocus();
    } else {
      _searchFocus.unfocus();
    }
  }

  TaskList _list = TaskList.inbox;
  ProjectKey? _group;
  String? _tag;
  bool _overview = false;
  DateTime? _calendarDay;
  String? _literal;
  QuickEntry get _entry => _literal == _text.text
      ? QuickEntry(_text.text.trim())
      : QuickEntry.parse(_text.text, DateTime.now());

  Future<void> _createSection(ProjectKey group) async {
    final name = await newSection(
      context,
      _catalog.sections[group] ?? const {},
    );
    if (name == null || !mounted) return;
    await _commit(
      () => widget.planner.createSection(group, name),
      showProject: group,
    );
  }

  void _place(NoteTask task, List<NoteTask> group, int index, String? section) {
    _commit(
      () => widget.planner.update(
        task,
        plan: insertTask(task, group, index, section: section),
      ),
    );
  }

  Widget _preview() => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _text,
    builder: (context, value, child) {
      final parsed = _entry;
      final day = parsed.start ?? parsed.due;
      return AnimatedSize(
        duration: motion(context),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topLeft,
        child: day == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InputChip(
                  avatar: const Icon(Icons.event_available_outlined, size: 17),
                  label: Text(
                    [
                      if (parsed.due != null) 'Срок',
                      dateLabel(day),
                      if (parsed.reminder case final DateTime r)
                        '· ${clockLabel(r)}',
                    ].join(' '),
                  ),
                  deleteButtonTooltipMessage: 'Оставить дату в тексте',
                  onDeleted: () {
                    setState(() => _literal = value.text);
                    widget.input.requestFocus();
                  },
                ),
              ),
      );
    },
  );
  TaskCatalog _catalog = TaskCatalog();
  int _loadGeneration = 0;

  Future<void> _groupDialog(bool project) async {
    final group = await newGroup(
      context,
      _catalog,
      area: _group?.area ?? '',
      project: project,
    );
    if (group == null || !mounted) return;
    await _commit(() => widget.planner.createGroup(group), showProject: group);
  }

  final _text = TextEditingController();
  late Future<List<NoteTask>> _future;
  late Timer _midnight;
  bool _pending = false;
  @override
  void initState() {
    super.initState();
    _calendarDay = widget.calendar?.$1;
    _future = widget.planner.load(catalog: _catalog);
    _rollover();
  }

  @override
  void didUpdateWidget(TaskView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.calendar != oldWidget.calendar && widget.calendar != null) {
      _calendarDay = widget.calendar?.$1;
      _searching = false;
      _searchField.clear();
      _group = null;
      _tag = null;
      _overview = false;
    }
    if (widget.revision != oldWidget.revision) _refresh();
  }

  void _rollover() {
    _midnight = Timer(
      DateUtils.addDaysToDate(todayDate(), 1).difference(DateTime.now()),
      () {
        if (!mounted) return;
        setState(() {});
        _rollover();
      },
    );
  }

  @override
  void dispose() {
    _midnight.cancel();
    _searchFocus.dispose();
    _searchField.dispose();
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  void _refresh() {
    final generation = ++_loadGeneration;
    final catalog = TaskCatalog();
    final next = widget.planner.load(catalog: catalog).then((tasks) {
      if (mounted && generation == _loadGeneration) _catalog = catalog;
      return tasks;
    });
    setState(() {
      _future = next;
    });
  }

  Future<void> _commit(
    Future<void> Function() write, {
    TaskList? destination,
    Plan? added,
    ProjectKey? showProject,
  }) async {
    if (_pending) return;
    _pending = true;
    try {
      final ok = await widget.save(write);
      if (!mounted) return;
      if (ok && showProject != null) {
        _calendarDay = null;
        _group = showProject;
        _overview = true;
        _tag = null;
      }
      if (ok && destination != null) {
        if (added != null) {
          if (_group != null &&
              (_group!.area != added.area ||
                  (_group!.project.isNotEmpty &&
                      _group!.project != added.project))) {
            _group = null;
          }
          if (_tag != null && !added.tags.contains(_tag)) _tag = null;
          if (_tag == null && _group == null) _overview = false;
        }
        if (_calendarDay != null && added != null) {
          _calendarDay =
              added.start ??
              added.due ??
              (added.reminder == null ? null : dateOnly(added.reminder!));
        }
        _literal = null;
        _list = destination;
        _text.clear();
        widget.input.requestFocus();
      }
      _refresh();
    } finally {
      _pending = false;
    }
  }

  Future<void> _create({bool details = false, String section = ''}) async {
    final parsed = _entry;
    final text = parsed.title;
    if (text.isEmpty && !details) return;
    final plan = Plan(
      text,
      area: _group?.area ?? '',
      project: _group?.project ?? '',
      section: section,
      reminder: parsed.reminder,
      due: parsed.due,
      tags: _tag == null ? const [] : [_tag!],
      someday:
          !parsed.recognized &&
          _calendarDay == null &&
          !_overview &&
          _list == TaskList.someday,
      start: parsed.recognized
          ? parsed.start
          : _calendarDay ??
                (_overview
                    ? null
                    : switch (_list) {
                        TaskList.today => todayDate(),
                        TaskList.upcoming => DateUtils.addDaysToDate(
                          todayDate(),
                          1,
                        ),
                        _ => null,
                      }),
    );
    final selected = details
        ? await editTask(context, plan, fresh: true, catalog: _catalog)
        : plan;
    if (selected == null || !mounted) return;
    final target = NoteTask('', 0, '', selected, false).list(todayDate());
    await _commit(
      () => widget.planner.add(selected),
      destination: target,
      added: selected,
    );
  }

  void _select(ProjectKey? group) => setState(() {
    _calendarDay = null;
    _group = group;
    _overview = group != null || _tag != null;
  });

  Future<void> _move(NoteTask task, ProjectKey target) async {
    if (_pending || task.plan.group == target) return;
    final plan = task.plan.revise(group: target);
    await _commit(
      () => widget.planner.update(task, plan: plan),
      showProject: target,
    );
  }

  Future<void> _edit(NoteTask task) async {
    final revised = await editTask(context, task.plan, catalog: _catalog);
    if (revised == null || !mounted) return;
    await _commit(() => widget.planner.update(task, plan: revised));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<NoteTask>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return LoadFailure(
          message: 'Не удалось прочитать задачи',
          retry: _refresh,
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final tasks = snapshot.requireData;
      final now = todayDate();
      final scoped = tasks
          .where(
            (t) =>
                inGroup(t, _group) &&
                (_tag == null || t.plan.tags.contains(_tag)),
          )
          .toList();
      final search = _searching ? TaskSearch(_searchField.text) : null;
      final calendar = _searching ? null : _calendarDay;
      final days = calendar == null
          ? const <DateTime, List<NoteTask>>{}
          : calendarDays(scoped);
      final upcoming =
          !_searching &&
          calendar == null &&
          !_overview &&
          _list == TaskList.upcoming;
      final selected = orderedTasks(
        search != null
            ? scoped.where(search.matches)
            : calendar == null
            ? scoped.where((t) => _overview || t.list(now) == _list)
            : days[calendar] ?? const <NoteTask>[],
        chronological: upcoming,
      );
      final project =
          !_searching &&
              calendar == null &&
              _overview &&
              _group?.project.isNotEmpty == true
          ? _group
          : null;
      final sections = project == null ? null : _catalog.sections[project];
      final Map<String?, List<NoteTask>> groups;
      if (sections == null || sections.isEmpty) {
        groups = {null: selected};
      } else {
        groups = {
          for (final name in ['', ...sections]) name: <NoteTask>[],
        };
        for (final task in selected) {
          (groups[task.plan.section] ??= []).add(task);
        }
      }
      final theme = Theme.of(context);
      final current = _searching
          ? (
              'Поиск · ${selected.length}',
              Icons.search_rounded,
              theme.colorScheme.primary,
            )
          : calendar != null
          ? (
              'Календарь',
              Icons.calendar_month_rounded,
              theme.colorScheme.primary,
            )
          : _overview
          ? (
              _group != null
                  ? (_group!.project.isEmpty ? _group!.area : _group!.project)
                  : '#$_tag',
              Icons.folder_open_rounded,
              theme.colorScheme.primary,
            )
          : _lists[_list]!;
      final content = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 890),
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 32, 20, 14),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final e in _lists.entries)
                            InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => setState(() {
                                _searching = false;
                                _searchField.clear();
                                _calendarDay = null;
                                _list = e.key;
                                _overview = false;
                              }),
                              child: AnimatedContainer(
                                duration: motion(context),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      !_searching &&
                                          calendar == null &&
                                          !_overview &&
                                          e.key == _list
                                      ? e.value.$3.withValues(alpha: .12)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      e.value.$2,
                                      color: e.value.$3,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      e.value.$1,
                                      style: theme.textTheme.labelMedium,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${scoped.where((t) => t.list(now) == e.key).length}',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TaskGroups(
                            catalog: _catalog,
                            tasks: tasks,
                            active: _group,
                            tag: _tag,
                            select: _select,
                            filter: (v) => setState(() {
                              _tag = v;
                              _overview = v != null || _group != null;
                            }),
                            create: _groupDialog,
                          ),
                          TextButton.icon(
                            onPressed: () => setState(() {
                              _searching = false;
                              _searchField.clear();
                              _calendarDay = calendar == null
                                  ? todayDate()
                                  : null;
                            }),
                            style: TextButton.styleFrom(
                              backgroundColor: calendar == null
                                  ? null
                                  : theme.colorScheme.primary.withValues(
                                      alpha: .1,
                                    ),
                              minimumSize: const Size(0, 34),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(
                              Icons.date_range_rounded,
                              size: 17,
                            ),
                            label: Text(
                              'Календарь',
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          AnimatedSwitcher(
                            duration: motion(context),
                            child: Icon(
                              current.$2,
                              key: ValueKey(current.$1),
                              color: current.$3,
                              size: 30,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              current.$1,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (project != null)
                            Tool(
                              Icons.playlist_add_rounded,
                              'Новый раздел',
                              () => _createSection(project),
                            ),
                          Tool(
                            Icons.search_rounded,
                            'Поиск по задачам',
                            () => _search(!_searching),
                            active: _searching,
                          ),
                          Tool(Icons.refresh_rounded, 'Обновить задачи', () {
                            _refresh();
                            widget.refreshReminders?.call();
                          }),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (_searching)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextField(
                            key: const ValueKey('task-search'),
                            controller: _searchField,
                            focusNode: _searchFocus,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: 'Название, заметка, подзадача или тег',
                              prefixIcon: const Icon(Icons.search, size: 20),
                              suffixIcon: Tool(
                                Icons.close,
                                'Закрыть поиск задач',
                                () => _search(false),
                              ),
                            ),
                          ),
                        ),
                      if (calendar != null)
                        TaskCalendar(
                          day: calendar,
                          notePaths: _catalog.notePaths,
                          actions: PeriodicActions(
                            day: calendar,
                            paths: _catalog.notePaths,
                            notes: PeriodicNotes(widget.planner.repository),
                            open: (period) => _openPeriod(period, calendar),
                            save: widget.save,
                          ),
                          days: days,
                          select: (d) => setState(() => _calendarDay = d),
                        ),
                      TextField(
                        controller: _text,
                        onChanged: (_) => _literal = null,
                        focusNode: widget.input,
                        autofocus: true,
                        onSubmitted: (_) => _create(),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.add_rounded, size: 20),
                          hintText: calendar != null
                              ? 'Добавить на ${dateLabel(calendar)}'
                              : _overview
                              ? 'Добавить задачу'
                              : switch (_list) {
                                  TaskList.today => 'Добавить на сегодня',
                                  TaskList.upcoming => 'Добавить на завтра',
                                  TaskList.someday => 'Отложить на потом',
                                  _ => 'Добавить во входящие',
                                },
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Tool(
                                Icons.event_outlined,
                                'Указать даты',
                                () => _create(details: true),
                              ),
                              Tool(
                                Icons.arrow_upward_rounded,
                                'Добавить задачу',
                                _create,
                                active: true,
                              ),
                              const SizedBox(width: 8),
                            ],
                          ),
                        ),
                      ),
                      _preview(),
                      if (selected.isEmpty && sections == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 65),
                          child: Center(
                            child: Text(
                              _searching
                                  ? 'Задачи не найдены'
                                  : calendar != null
                                  ? 'На этот день задач нет'
                                  : 'В этом списке пока нет задач',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              for (final entry in groups.entries) ...[
                if (entry.key case final String name)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverToBoxAdapter(
                      child: SectionHeading(
                        name: name,
                        count: entry.value.length,
                        add: () => _create(details: true, section: name),
                        move: (task) =>
                            _place(task, entry.value, entry.value.length, name),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverList.builder(
                    itemCount: entry.value.length,
                    itemBuilder: (context, index) {
                      final rows = entry.value;
                      final t = rows[index];
                      final date = t.nextDate;
                      final group =
                          upcoming &&
                          date != null &&
                          (index == 0 || rows[index - 1].nextDate != date);
                      return TweenAnimationBuilder<double>(
                        key: ValueKey((
                          t.path,
                          t.index,
                          _list,
                          _overview,
                          _group,
                          _tag,
                          calendar,
                        )),
                        duration: motion(context, 230),
                        tween: Tween(begin: 0, end: 1),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, child) => Opacity(
                          opacity: v,
                          child: Transform.translate(
                            offset: Offset(0, 7 * (1 - v)),
                            child: child,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (group)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 18,
                                  bottom: 5,
                                ),
                                child: Text(
                                  dateLabel(date),
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                            TaskDrop(
                              task: t,
                              sameDay: upcoming,
                              insert: (task, below) {
                                final range = upcoming
                                    ? rows
                                          .where((r) => r.nextDate == date)
                                          .toList()
                                    : rows;
                                _place(
                                  task,
                                  range,
                                  range.indexOf(t) + (below ? 1 : 0),
                                  entry.key,
                                );
                              },
                              child: TaskCard(
                                searchDetail: search?.detail(t.plan),
                                task: t,
                                canMoveProject: _catalog.projects.isNotEmpty,
                                showGroup: _group != t.plan.group,
                                open: () => _source(t),
                                edit: () => _edit(t),
                                save: (plan) => _commit(
                                  () => widget.planner.update(t, plan: plan),
                                ),
                                toggle: () =>
                                    _commit(() => widget.planner.update(t)),
                                tag: (tag) => setState(() {
                                  _tag = tag;
                                  _overview = true;
                                }),
                              ),
                            ),
                            Divider(height: 1, color: theme.dividerColor),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 60)),
            ],
          ),
        ),
      );
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
              _search(true),
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
              _search(true),
          if (_searching)
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                _search(false),
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 920;
            final shelf = ProjectShelf(
              projects: _catalog.projects,
              tasks: tasks,
              active: _group,
              select: _select,
              move: _move,
              create: () => _groupDialog(true),
              compact: compact,
            );
            return Flex(
              direction: compact ? Axis.vertical : Axis.horizontal,
              children: [
                if (compact && _catalog.projects.isNotEmpty) shelf,
                Expanded(key: const ValueKey('task-content'), child: content),
                if (!compact && _catalog.projects.isNotEmpty) shelf,
              ],
            );
          },
        ),
      );
    },
  );
}

import '../data/mac_reminders.dart';
import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/custom_theme.dart';
import '../../../core/theme/theme_picker_dialog.dart';
import '../../../core/widgets/load_view.dart';
import '../../../core/widgets/workbench.dart';
import '../../sync/data/sync_coordinator.dart';
import '../../sync/presentation/sync_panel.dart';
import '../domain/note_autosave.dart';
import '../domain/note_graph.dart';
import '../domain/note_repository.dart';
import '../domain/note_search.dart';
import '../domain/note_tree_node.dart';
import 'graph_view.dart';
import 'note_editor.dart';
import 'task_source.dart';
import '../../workspace/desk.dart';
import '../../workspace/extension_data.dart';
import '../../workspace/extension_manifest.dart';
import '../../workspace/spaces_dialog.dart';
import '../../workspace/desk_store.dart';
import '../../workspace/desk_panels.dart';
import '../../workspace/preferences.dart';
import '../../workspace/widgets_page.dart';
import '../../workspace/extension_manager.dart';
import 'note_tree.dart';
import 'note_tree_context_menu.dart';
import 'note_tree_dialogs.dart';
import 'search_palette.dart';
import 'workspace.dart';
import 'task_view.dart';
import '../domain/planner.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    this.reminders,
    this.store,
    this.onMode,
    required this.vaultPath,
    required this.onChangeVault,
    this.syncCoordinator,
    this.pickFolder,
    this.currentThemeId,
    this.onChangeTheme,
  });

  final MacReminders? reminders;
  final DeskStore? store;
  final ValueChanged<ThemeMode>? onMode;
  final NoteRepository repository;

  /// The vault's on-disk location, shown/edited in the vault-picker
  /// dialog. Kept separate from [repository] so the repository can stay
  /// an opaque [NoteRepository] everywhere else.
  final String vaultPath;
  final Future<String?> Function()? pickFolder;

  final Future<void> Function(String newPath) onChangeVault;

  /// Null while sync is still being set up (device identity + pairing
  /// store load asynchronously); the sync button is disabled until
  /// then.
  final SyncCoordinator? syncCoordinator;

  /// Id of the currently selected custom theme, or `null` for the
  /// built-in theme — shown as the current selection in the theme
  /// picker.
  final String? currentThemeId;

  /// Null disables the theme picker button, the same way a null
  /// [syncCoordinator] disables the sync one.
  final Future<void> Function(String? themeId, CustomThemeDefinition? theme)?
  onChangeTheme;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const double _sidebarWidth = 260;
  final GlobalKey<ScaffoldState> _scaffold = GlobalKey<ScaffoldState>();

  List<NoteTreeNode>? _tree;
  bool _treeFailed = false;
  Desk _desk = Desk();
  final _keys = <String, GlobalKey>{};
  final _quickInput = FocusNode();
  int _revision = 0;
  int _cachedRevision = -1;
  Future<ExtensionData>? _snapshot;
  bool _includesNotes = false;
  Future<ExtensionData> _widgetData() {
    final includeNotes = _desk.grants.values.any(
      (rights) => rights.contains(ExtensionAccess.notesRead),
    );
    if (_cachedRevision != _revision || includeNotes != _includesNotes) {
      _includesNotes = includeNotes;
      _cachedRevision = _revision;
      _snapshot =
          ExtensionData.load(
            widget.repository,
            includeNotes: includeNotes,
          ).onError((Object error, StackTrace stack) {
            _cachedRevision = -1;
            Error.throwWithStackTrace(error, stack);
          });
    }
    return _snapshot!;
  }

  (DateTime, int)? _calendar;
  Future<bool> _perform(
    String id,
    ExtensionRequest request, {
    bool source = false,
  }) async {
    if (!mounted || _busy) return false;
    final desk = _desk;
    final rights = desk.grants[id];
    bool allowed() =>
        mounted &&
        identical(desk, _desk) &&
        desk.extensions.contains(id) &&
        identical(rights, desk.grants[id]) &&
        rights != null &&
        rights.contains(request.action.kind.access);
    if (!allowed()) return false;
    if (request.createDaily) {
      if (!await _autosave.flushAll() || !allowed()) return false;
      request = await request.withDailyContent(widget.repository);
      if (!mounted || !allowed()) return false;
    }
    if (request.writes) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(request.label),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Расширение «${desk.manifest(id).name}» · $id',
                  style: Theme.of(c).textTheme.labelLarge,
                ),
                const Divider(height: 26),
                SelectableText(request.preview),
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
              child: const Text('Подтвердить'),
            ),
          ],
        ),
      );
      if (accepted != true || !allowed()) return false;
    }
    var applied = false;
    await _afterSave(() async {
      if (!allowed()) return;
      await request.apply(widget.repository);
      if (!mounted) return;
      applied = true;
      if (source) Navigator.of(context).pop();
      if (request.writes) {
        _reload(request.path);
        await _loadTree();
        if (!mounted) return;
      }
      switch (request.action.kind) {
        case ActionKind.calendar:
          _calendar = (request.day!, (_calendar?.$2 ?? 0) + 1);
          _desk.open(Desk.tasks);
        case ActionKind.add:
        case ActionKind.complete:
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                request.action.kind == ActionKind.add
                    ? 'Задача добавлена'
                    : 'Задача завершена',
              ),
            ),
          );
        default:
          _desk.open(request.path);
      }
      _changed();
    });
    return applied;
  }

  bool _restored = false;
  bool get _tasks => _desk.current == Desk.tasks;
  bool get _showGraph => _desk.current == Desk.graph;
  String? get _activeNoteId => _desk.current;
  Future<void> _persist() async {
    final store = widget.store;
    if (store == null || !_restored) return;
    try {
      await store.write(_desk.encode());
    } catch (_) {
      _showError('Не удалось сохранить раскладку');
    }
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    widget.onMode?.call(ThemeMode.values.byName(_desk.mode));
    unawaited(_persist());
  }

  Future<void> _spaces() async {
    if (_busy || !_restored) return;
    _scaffold.currentState?.closeDrawer();
    final change = await showDialog<SpaceChange>(
      context: context,
      builder: (_) => SpacesDialog(_desk),
    );
    if (!mounted || change == null) return;
    await _afterSave(() async {
      final next = _desk.copyForChange(
        flattenNotes(_tree ?? []).map((n) => n.id).toSet(),
      );
      change(next);
      await widget.store?.write(next.encode());
      if (!mounted) return;
      setState(() {
        _keys.removeWhere((id, _) => next.location(id) == null);
        if (next.location(Desk.tasks) == null) _calendar = null;
        _desk = next;
      });
    });
  }

  void _select(String id) {
    if (_busy) return;
    _scaffold.currentState?.closeDrawer();
    if (!id.startsWith('/')) {
      _openNote(NoteTreeNode(id: id, title: id.split('/').last));
      return;
    }
    unawaited(
      _afterSave(() {
        _desk.open(id, at: id.startsWith('/lua/') ? Dock.right : null);
        _changed();
      }),
    );
  }

  void _openTasks() {
    if (_tasks) {
      _quickInput.requestFocus();
      return;
    }
    _select(Desk.tasks);
  }

  void _close(String id) {
    unawaited(
      _afterSave(() {
        if (id == Desk.tasks) _calendar = null;
        _desk.close(id);
        _keys.remove(id);
        _changed();
      }, path: id.startsWith('/') ? null : id),
    );
  }

  void _reload(String path) {
    if (mounted && _keys.containsKey(path)) setState(() => _keys.remove(path));
  }

  Future<void> _openSource(String path, {NoteTask? task}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    if (!await _autosave.flush(path) || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (_, refresh) => WorkspaceScope(
            desk: _desk,
            changed: () {
              _changed();
              refresh(() {});
            },
            wide: _desk.wide,
            enabled: Set.of(_desk.extensions),
            load: _widgetData,
            perform: (id, request) => _perform(id, request, source: true),
            revision: _revision,
            child: TaskSource(
              path: path,
              task: task,
              repository: widget.repository,
              autosave: _autosave,
            ),
          ),
        ),
      ),
    );
    _reload(path);
  }

  Future<bool> _saveTask(Future<void> Function() write) async {
    bool saved = false;
    await _afterSave(() async {
      await write();
      saved = true;
      await _loadTree();
    });
    return saved;
  }

  bool _busy = false;
  late final NoteAutosave _autosave;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _autosave = NoteAutosave(
      write: (path, content) async {
        await widget.repository.writeNote(path, content);
        if (mounted) {
          if (_desk.location(Desk.tasks) != null ||
              _desk.extensions.isNotEmpty) {
            setState(() => _revision++);
          }
          await _notify(path: path, content: content);
        }
      },
      onError: (path, error) =>
          _showError('Не удалось сохранить «$path»: $error'),
    );
    unawaited(_loadTree());
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    if (_busy) return AppExitResponse.cancel;
    await _persist();
    return await _autosave.flushAll()
        ? AppExitResponse.exit
        : AppExitResponse.cancel;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_autosave.flushAll());
  }

  @override
  void dispose() {
    _quickInput.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_autosave.flushAll());
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String? _lastReminderError;
  Future<void> _notify({String? path, String? content}) async {
    final reminders = widget.reminders;
    if (reminders == null) return;
    try {
      await reminders.refresh(widget.repository, path: path, content: content);
      _lastReminderError = null;
    } catch (error) {
      final message = error is PlatformException && error.code == 'denied'
          ? 'Разрешите уведомления Memento в настройках macOS'
          : 'Не удалось обновить напоминания. Откройте планировщик и повторите обновление.';
      if (mounted && message != _lastReminderError) _showError(message);
      _lastReminderError = message;
    }
  }

  Future<void> _loadTree() async {
    if (!mounted) return;
    try {
      final List<NoteTreeNode> tree = await widget.repository.loadTree();
      if (!mounted) return;
      if (!_restored) {
        if (widget.store case final store?) {
          try {
            final data = await store.read();
            if (!mounted) return;
            _desk = Desk.read(
              data,
              flattenNotes(tree).map((n) => n.id).toSet(),
            );
            widget.onMode?.call(ThemeMode.values.byName(_desk.mode));
          } catch (_) {
            _showError('Не удалось восстановить раскладку');
          }
        }
        if (!mounted) return;
        _restored = true;
      }
      setState(() {
        _revision++;
        _tree = tree;
        _treeFailed = false;
      });
      await _notify();
    } catch (error) {
      debugPrint('[vault] tree load failed: $error');
      if (mounted) setState(() => _treeFailed = true);
    }
  }

  Future<void> _afterSave(
    FutureOr<void> Function() action, {
    String? path,
  }) async {
    if (_busy) return;
    _scaffold.currentState?.closeDrawer();
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final bool saved = await (path == null
          ? _autosave.flushAll()
          : _autosave.flush(path));
      if (mounted && saved) await action();
    } catch (error) {
      _showError('Не удалось выполнить: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openNote(NoteTreeNode note) {
    _scaffold.currentState?.closeDrawer();
    _desk.open(note.id);
    _changed();
  }

  Future<void> _handleNodeAction(NoteTreeNode node, NoteTreeAction action) {
    switch (action) {
      case NoteTreeAction.newNote:
        return _createNote(node.id);
      case NoteTreeAction.newFolder:
        return _createFolder(node.id);
      case NoteTreeAction.rename:
        return _rename(node);
      case NoteTreeAction.delete:
        return _delete(node);
    }
  }

  Future<void> _createNote(String parentPath, {int? template}) async {
    final String? title = await promptForTitle(
      context,
      dialogTitle: 'Новая заметка',
      initialValue: template == null || template == 0
          ? ''
          : templates[template].$2,
    );
    if (title == null || !mounted) return;
    await _runMutation(() async {
      final path = await widget.repository.createNote(
        parentPath,
        title,
        initialContent: template == null ? '' : templates[template].$3,
      );
      if (template == null) return;
      if (mounted) _openNote(NoteTreeNode(id: path, title: title));
    });
  }

  Future<void> _createFolder(String parentPath) async {
    final String? title = await promptForTitle(
      context,
      dialogTitle: 'Новая папка',
    );
    if (title == null || !mounted) return;
    await _runMutation(() => widget.repository.createFolder(parentPath, title));
  }

  Future<void> _rename(NoteTreeNode node) async {
    final String? title = await promptForTitle(
      context,
      dialogTitle: 'Переименовать',
      initialValue: node.title,
    );
    if (title == null || title == node.title || !mounted) return;
    await _afterSave(() async {
      final String newPath = await widget.repository.rename(node.id, title);
      if (!mounted) return;
      _keys.removeWhere((id, _) => _affected(node, id));
      _desk.changePath(node.id, newPath, folder: node.isFolder);
      _changed();
      await _loadTree();
    });
  }

  bool _affected(NoteTreeNode node, String id) =>
      node.isFolder ? id.startsWith('${node.id}/') : id == node.id;

  Future<void> _delete(NoteTreeNode node) async {
    final bool confirmed = await confirmDelete(context, node.title);
    if (!confirmed || !mounted) return;
    await _afterSave(() async {
      await widget.repository.delete(node.id);
      if (!mounted) return;
      _keys.removeWhere((id, _) => _affected(node, id));
      _desk.changePath(node.id, null, folder: node.isFolder);
      _changed();
      await _loadTree();
    });
  }

  void _toggleGraph() {
    if (_showGraph) {
      _close(Desk.graph);
    } else {
      _select(Desk.graph);
    }
  }

  void _handleGraphNodeTap(GraphNode node) {
    _openNote(NoteTreeNode(id: node.id, title: node.title));
  }

  Future<void> _showSearch() async {
    if (_busy) return;
    final List<NoteTreeNode>? tree = _tree;
    if (tree == null) return;
    final NoteTreeNode? selected = await showSearchPalette(
      context,
      flattenNotes(tree),
      read: (path) async =>
          _autosave.draftFor(path) ?? await widget.repository.readNote(path),
    );
    if (mounted && selected != null) _openNote(selected);
  }

  Future<void> _showVaultPicker() async {
    final String? newPath;
    try {
      newPath = widget.pickFolder != null
          ? await widget.pickFolder!()
          : await promptForTitle(
              context,
              dialogTitle: 'Расположение хранилища',
              initialValue: widget.vaultPath,
            );
    } catch (error) {
      _showError('Не удалось открыть папку: $error');
      return;
    }
    if (newPath == null || newPath == widget.vaultPath || !mounted) return;
    final path = newPath;
    await _afterSave(() => widget.onChangeVault(path));
  }

  Future<void> _showThemePicker() async {
    final (String?, CustomThemeDefinition?)? result = await showThemePicker(
      context,
      currentThemeId: widget.currentThemeId,
    );
    if (result == null || !mounted) return;
    try {
      await widget.onChangeTheme?.call(result.$1, result.$2);
    } catch (error) {
      _showError('Не удалось изменить тему: $error');
    }
  }

  /// Runs a repository mutation, reloading the tree on success and
  /// surfacing a snackbar on failure (e.g. a duplicate title).
  Future<void> _runMutation(Future<void> Function() action) async {
    try {
      await action();
      await _loadTree();
    } catch (error) {
      _showError('Не удалось выполнить: $error');
    }
  }

  Future<void> _openSync() async {
    final SyncCoordinator? coordinator = widget.syncCoordinator;
    if (coordinator == null) return;
    await _afterSave(() async {
      await showSyncPanel(context, coordinator);
      await _loadTree();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 700;
    void create(int index) => unawaited(_createNote('', template: index));
    final sidebar = WorkspaceRail(
      space: _desk.active,
      spaces: _spaces,
      settings: () => _select(Desk.settings),
      tree: _buildTreeArea(),
      graphActive: _showGraph,
      tasksActive: _tasks,
      tasks: _openTasks,
      graph: _toggleGraph,
      search: _showSearch,
      newNote: () => _createNote(''),
      newFolder: () => _createFolder(''),
      vault: _showVaultPicker,
      themes: widget.onChangeTheme == null ? null : _showThemePicker,
      sync: widget.syncCoordinator == null ? null : _openSync,
      create: create,
    );
    void collapse() {
      _desk.hidden = !_desk.hidden;
      _changed();
    }

    final media = MediaQuery.of(context);
    final rail = AnimatedContainer(
      key: const ValueKey('navigation'),
      duration: _desk.reduceMotion ? Duration.zero : motion(context, 220),
      curve: Curves.easeOutCubic,
      width: _desk.hidden ? 0 : _sidebarWidth,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        border: Border.symmetric(
          vertical: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: OverflowBox(
        alignment: Alignment.centerRight,
        minWidth: _sidebarWidth,
        maxWidth: _sidebarWidth,
        child: sidebar,
      ),
    );
    return WorkspaceScope(
      desk: _desk,
      changed: _changed,
      load: _widgetData,
      perform: _perform,
      revision: _revision,
      wide: _desk.wide,
      enabled: Set.of(_desk.extensions),
      child: MediaQuery(
        data: media.copyWith(
          disableAnimations: media.disableAnimations || _desk.reduceMotion,
          textScaler: _desk.scale == 1
              ? media.textScaler
              : TextScaler.linear(
                  media.textScaler.scale(16) / 16 * _desk.scale,
                ),
        ),
        child: CallbackShortcuts(
          bindings: {
            for (final key in [
              LogicalKeyboardKey.control,
              LogicalKeyboardKey.meta,
            ]) ...{
              LogicalKeySet(key, LogicalKeyboardKey.comma): () =>
                  _select(Desk.settings),
              LogicalKeySet(
                key,
                LogicalKeyboardKey.shift,
                LogicalKeyboardKey.keyP,
              ): _spaces,
              LogicalKeySet(key, LogicalKeyboardKey.keyT): _showSearch,
              if (_desk.current case final current?)
                LogicalKeySet(key, LogicalKeyboardKey.keyW): () =>
                    _close(current),
              LogicalKeySet(key, LogicalKeyboardKey.keyK): _showSearch,
              LogicalKeySet(key, LogicalKeyboardKey.keyJ): _openTasks,
              LogicalKeySet(key, LogicalKeyboardKey.keyN): () => create(0),
              if (!compact)
                LogicalKeySet(key, LogicalKeyboardKey.backslash): collapse,
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              key: _scaffold,
              drawer: compact
                  ? Drawer(
                      width: _sidebarWidth,
                      child: AbsorbPointer(
                        absorbing:
                            _busy ||
                            (widget.store != null &&
                                !_restored &&
                                !_treeFailed),
                        child: sidebar,
                      ),
                    )
                  : null,
              drawerEnableOpenDragGesture: !_busy,
              body: SafeArea(
                child: AbsorbPointer(
                  absorbing:
                      _busy ||
                      (widget.store != null && !_restored && !_treeFailed),
                  child: Row(
                    children: [
                      if (!compact && !_desk.railRight) rail,
                      Expanded(
                        key: const ValueKey('panels'),
                        child: DeskPanels(
                          desk: _desk,
                          changed: _changed,
                          select: _select,
                          close: _close,
                          create: () => create(0),
                          leading: compact
                              ? Tool(
                                  Icons.menu,
                                  'Список заметок',
                                  () => _scaffold.currentState?.openDrawer(),
                                  size: 40,
                                )
                              : Tool(
                                  Icons.view_sidebar_outlined,
                                  _desk.hidden
                                      ? 'Показать панель'
                                      : 'Скрыть панель',
                                  collapse,
                                ),
                          start: StartPage(create: create, search: _showSearch),
                          body: _body,
                        ),
                      ),
                      if (!compact && _desk.railRight) rail,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(String id) {
    final child = switch (id) {
      Desk.tasks => TaskView(
        calendar: _calendar,
        planner: Planner(widget.repository, written: _reload),
        revision: _revision,
        refreshReminders: () => unawaited(_notify()),
        input: _quickInput,
        save: _saveTask,
        open: _openSource,
      ),
      Desk.graph => _buildGraphArea(),
      Desk.settings => Preferences(
        desk: _desk,
        changed: _changed,
        vault: _showVaultPicker,
        themes: widget.onChangeTheme == null ? null : _showThemePicker,
        sync: widget.syncCoordinator == null ? null : _openSync,
        path: widget.vaultPath,
        widgets: () => _select(Desk.widgets),
      ),
      Desk.widgets => WidgetsPage(
        desk: _desk,
        changed: _changed,
        openPanel: (id) => _select('/lua/$id'),
      ),
      final String path when path.startsWith('/lua/') => ListView(
        padding: const EdgeInsets.all(14),
        children: [LuaCard(path.substring(5))],
      ),
      _ => NoteEditor(
        repository: widget.repository,
        path: id,
        rename: () => _rename(NoteTreeNode(id: id, title: id.split('/').last)),
        onChanged: (text) => _autosave.edit(id, text),
      ),
    };
    return KeyedSubtree(
      key: _keys.putIfAbsent(id, () => GlobalKey()),
      child: child,
    );
  }

  Widget _buildTreeArea() {
    if (_treeFailed) {
      return LoadFailure(
        message: 'Не удалось загрузить заметки',
        retry: _loadTree,
      );
    }

    final List<NoteTreeNode>? tree = _tree;
    if (tree == null) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return NoteTree(
      nodes: tree,
      activeId: _activeNoteId,
      onNoteSelected: _openNote,
      onNodeAction: _handleNodeAction,
    );
  }

  Widget _buildGraphArea() {
    return LoadView<NoteGraph>(
      key: ObjectKey(_tree),
      load: () => buildNoteGraph(widget.repository, _tree ?? []),
      errorMessage: 'Не удалось построить граф',
      builder: (graph) =>
          GraphView(graph: graph, onNodeTap: _handleGraphNodeTap),
    );
  }
}

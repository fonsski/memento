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
import 'note_tab_bar.dart';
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
    required this.vaultPath,
    required this.onChangeVault,
    this.syncCoordinator,
    this.pickFolder,
    this.currentThemeId,
    this.onChangeTheme,
  });

  final MacReminders? reminders;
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
  List<NoteTreeNode> _openNotes = [];
  String? _activeNoteId;
  bool _showGraph = false;
  bool _tasks = false;
  final _quickInput = FocusNode();

  void _openTasks() {
    if (_busy) return;
    _scaffold.currentState?.closeDrawer();
    if (_tasks) {
      _quickInput.requestFocus();
      return;
    }
    unawaited(
      _afterSave(
        () => setState(() {
          _showGraph = false;
          _tasks = true;
        }),
      ),
    );
  }

  Future<void> _openSource(String path, {NoteTask? task}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TaskSource(
          path: path,
          task: task,
          repository: widget.repository,
          autosave: _autosave,
        ),
      ),
    );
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

  bool _collapsed = false;
  bool _busy = false;
  late final NoteAutosave _autosave;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _autosave = NoteAutosave(
      write: (path, content) async {
        await widget.repository.writeNote(path, content);
        if (mounted) await _notify(path: path, content: content);
      },
      onError: (path, error) =>
          _showError('Не удалось сохранить «$path»: $error'),
    );
    unawaited(_loadTree());
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    if (_busy) return AppExitResponse.cancel;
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
      setState(() {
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
    setState(() {
      _showGraph = false;
      _tasks = false;
      if (!_openNotes.any((n) => n.id == note.id)) {
        _openNotes = [..._openNotes, note];
      }
      _activeNoteId = note.id;
    });
  }

  Future<void> _closeNote(NoteTreeNode note) {
    return _afterSave(() => _removeTab(note), path: note.id);
  }

  void _removeTab(NoteTreeNode note) {
    final int index = _openNotes.indexWhere((n) => n.id == note.id);
    if (index == -1) return;
    setState(() {
      _openNotes = [..._openNotes]..removeAt(index);
      if (_activeNoteId != note.id) return;
      if (_openNotes.isEmpty) {
        _activeNoteId = null;
      } else {
        final int neighbor = index < _openNotes.length
            ? index
            : _openNotes.length - 1;
        _activeNoteId = _openNotes[neighbor].id;
      }
    });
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
      setState(() {
        _openNotes = _openNotes.map((note) {
          if (!_affected(node, note)) return note;
          final String id = newPath + note.id.substring(node.id.length);
          if (note.id == _activeNoteId) _activeNoteId = id;
          return NoteTreeNode(
            id: id,
            title: node.isFolder ? note.title : title,
          );
        }).toList();
      });
      await _loadTree();
    });
  }

  bool _affected(NoteTreeNode node, NoteTreeNode note) =>
      node.isFolder ? note.id.startsWith('${node.id}/') : note.id == node.id;

  Future<void> _delete(NoteTreeNode node) async {
    final bool confirmed = await confirmDelete(context, node.title);
    if (!confirmed || !mounted) return;
    await _afterSave(() async {
      await widget.repository.delete(node.id);
      if (!mounted) return;
      for (final NoteTreeNode note in _openNotes.where(
        (n) => _affected(node, n),
      )) {
        _removeTab(note);
      }
      await _loadTree();
    });
  }

  void _toggleGraph() {
    if (_showGraph) {
      _scaffold.currentState?.closeDrawer();
      setState(() => _showGraph = false);
      return;
    }
    unawaited(
      _afterSave(
        () => setState(() {
          _showGraph = true;
          _tasks = false;
        }),
      ),
    );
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
    void collapse() => setState(() => _collapsed = !_collapsed);
    return CallbackShortcuts(
      bindings: {
        for (final key in [
          LogicalKeyboardKey.control,
          LogicalKeyboardKey.meta,
        ]) ...{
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
                  child: AbsorbPointer(absorbing: _busy, child: sidebar),
                )
              : null,
          drawerEnableOpenDragGesture: !_busy,
          body: SafeArea(
            child: AbsorbPointer(
              absorbing: _busy,
              child: Row(
                children: [
                  if (!compact)
                    AnimatedContainer(
                      duration: motion(context, 255),
                      curve: Curves.easeOutCubic,
                      width: _collapsed ? 0 : _sidebarWidth,
                      clipBehavior: Clip.hardEdge,
                      decoration: BoxDecoration(
                        border: Border(
                          right: BorderSide(color: theme.dividerColor),
                        ),
                      ),
                      child: OverflowBox(
                        alignment: Alignment.centerRight,
                        minWidth: _sidebarWidth,
                        maxWidth: _sidebarWidth,
                        child: sidebar,
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        Container(
                          height: 50,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: theme.dividerColor),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              if (compact)
                                Tool(
                                  Icons.menu,
                                  'Список заметок',
                                  () => _scaffold.currentState?.openDrawer(),
                                  size: 40,
                                )
                              else
                                Tool(
                                  Icons.view_sidebar_outlined,
                                  _collapsed
                                      ? 'Показать панель'
                                      : 'Скрыть панель',
                                  collapse,
                                ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _showGraph || _tasks
                                    ? Row(
                                        children: [
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              _tasks
                                                  ? 'Планировщик'
                                                  : 'Граф связей',
                                              style: theme.textTheme.labelLarge,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Tool(
                                            Icons.arrow_back_rounded,
                                            'Вернуться',
                                            _tasks
                                                ? () => setState(
                                                    () => _tasks = false,
                                                  )
                                                : _toggleGraph,
                                          ),
                                        ],
                                      )
                                    : _openNotes.isEmpty
                                    ? Text(
                                        'Обзор',
                                        style: theme.textTheme.labelMedium,
                                      )
                                    : NoteTabBar(
                                        openNotes: _openNotes,
                                        activeId: _activeNoteId,
                                        onSelect: _openNote,
                                        onClose: _closeNote,
                                      ),
                              ),
                              Tool(
                                Icons.add_rounded,
                                'Новый документ',
                                () => create(0),
                                size: compact ? 40 : 32,
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: _tasks
                              ? TaskView(
                                  planner: Planner(widget.repository),
                                  refreshReminders: () => unawaited(_notify()),
                                  input: _quickInput,
                                  save: _saveTask,
                                  open: _openSource,
                                )
                              : _showGraph
                              ? _buildGraphArea()
                              : _openNotes.isEmpty
                              ? StartPage(create: create, search: _showSearch)
                              : _ContentArea(
                                  repository: widget.repository,
                                  onChanged: _autosave.edit,
                                  openNotes: _openNotes,
                                  activeNoteId: _activeNoteId,
                                  rename: _rename,
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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

class _ContentArea extends StatelessWidget {
  const _ContentArea({
    required this.repository,
    required this.onChanged,
    required this.openNotes,
    required this.rename,
    required this.activeNoteId,
  });

  final NoteRepository repository;
  final void Function(String, String) onChanged;
  final List<NoteTreeNode> openNotes;
  final ValueChanged<NoteTreeNode> rename;
  final String? activeNoteId;

  @override
  Widget build(BuildContext context) {
    final int activeIndex = openNotes.indexWhere(
      (note) => note.id == activeNoteId,
    );

    // All open notes' editors stay mounted (via IndexedStack) so switching
    // tabs doesn't lose in-flight, not-yet-autosaved edits or reload from
    // disk unnecessarily.
    return IndexedStack(
      index: activeIndex < 0 ? 0 : activeIndex,
      children: [
        for (final NoteTreeNode note in openNotes)
          NoteEditor(
            key: ValueKey(note.id),
            repository: repository,
            path: note.id,
            rename: () => rename(note),
            onChanged: (text) => onChanged(note.id, text),
          ),
      ],
    );
  }
}

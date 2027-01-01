import 'widget_engine.dart';
import 'extension_manifest.dart';

enum Dock {
  center('В центре'),
  left('Слева'),
  right('Справа'),
  bottom('Снизу');

  const Dock(this.label);
  final String label;
}

class Desk {
  static const tasks = '/tasks',
      graph = '/graph',
      settings = '/settings',
      widgets = '/widgets';
  static const labels = {
    tasks: 'Задачи',
    graph: 'Граф',
    settings: 'Настройки',
    widgets: 'Виджеты',
  };
  final spaces = <String, DeskLayout>{'Основное': DeskLayout()};
  String _active = 'Основное';
  String get active => _active;
  DeskLayout? _temporary;
  DeskLayout get layout => _temporary ?? spaces[_active]!;
  Map<Dock, List<String>> get groups => layout.groups;
  Map<Dock, String> get selected => layout.selected;
  Map<Dock, double> get sizes => layout.sizes;
  Dock get focused => layout.focused;
  set focused(Dock d) => layout.focused = d;
  bool get hidden => layout.hidden;
  set hidden(bool value) => layout.hidden = value;
  bool get railRight => layout.railRight;
  set railRight(bool value) => layout.railRight = value;
  Iterable<String> get tabs => layout.tabs;
  String? get current => layout.current;
  Dock? location(String id) => layout.location(id);
  void open(String id, {Dock? at}) => layout.open(id, at: at);
  void close(String id) => layout.close(id);
  void move(String id, Dock destination, {String? before}) =>
      layout.move(id, destination, before: before);
  void reset() => layout.reset();
  void rename(String from, String to) => changePath(from, to);
  void changePath(String from, String? to, {bool folder = false}) {
    for (final space in [...spaces.values, ?_temporary]) {
      for (final id in space.tabs.toList()) {
        if (folder ? !id.startsWith('$from/') : id != from) continue;
        if (to == null) {
          space.close(id);
        } else {
          space.rename(id, to + id.substring(from.length));
        }
      }
    }
  }

  bool available(String name) =>
      name.trim() == name &&
      name.isNotEmpty &&
      name.length <= 60 &&
      !spaces.keys.any((key) => key.toLowerCase() == name.toLowerCase());
  void activate(String name) {
    if (!spaces.containsKey(name)) throw ArgumentError.value(name);
    _temporary = null;
    _active = name;
  }

  void create(String name, {bool copy = false}) {
    if (!available(name)) throw ArgumentError.value(name);
    spaces[name] = copy
        ? DeskLayout.read(layout.encode(), (_) => true)
        : DeskLayout();
    activate(name);
  }

  void renameSpace(String old, String name) {
    if (!spaces.containsKey(old) || !available(name)) {
      throw ArgumentError.value(name);
    }
    spaces[name] = spaces.remove(old)!;
    if (_active == old) _active = name;
  }

  void removeSpace(String name) {
    if (spaces.length == 1 || !spaces.containsKey(name)) {
      throw ArgumentError.value(name);
    }
    spaces.remove(name);
    if (_active == name) activate(spaces.keys.first);
  }

  final states = <String, Map<String, double>>{};
  bool reduceMotion = false, restore = true, wide = false;
  String mode = 'system';
  double scale = 1;
  final scripts = <String, String>{...examples};
  final grants = <String, Set<ExtensionAccess>>{};
  ExtensionManifest manifest(String id) => examples.containsKey(id)
      ? ExtensionManifest(id, scriptTitle(id), '1.0.0', const {})
      : ExtensionManifest.existing(scripts[id] ?? '', id);

  void enable(String id, Set<ExtensionAccess> access) {
    if (!scripts.containsKey(id) ||
        !manifest(id).requested.containsAll(access)) {
      throw const FormatException('Неверные разрешения расширения');
    }
    grants[id] = Set.unmodifiable(access);
    extensions.add(id);
  }

  void disable(String id) {
    extensions.remove(id);
    grants.remove(id);
  }

  void install(String id, String code, {bool update = false}) {
    final parsed = ExtensionManifest.parse(code, id);
    if (parsed.id != id ||
        examples.containsKey(id) ||
        scripts.containsKey(id) != update) {
      throw const FormatException('Проверьте идентификатор расширения.');
    }
    disable(id);
    states.remove(id);
    scripts[id] = code;
  }

  void uninstall(String id) {
    if (examples.containsKey(id)) throw ArgumentError.value(id);
    disable(id);
    states.remove(id);
    scripts.remove(id);
    changePath('/lua/$id', null);
  }

  final extensions = <String>{};

  Desk copyForChange(Set<String> notes) =>
      Desk.read(encode(includeTemporary: true), notes, resume: true);

  Map<String, Object> encode({bool includeTemporary = false}) => {
    'schema': 2,
    'restore': restore,
    'mode': mode,
    'scale': scale,
    'motion': reduceMotion,
    'wide': wide,
    'extensions': extensions.toList(),
    'grants': grants.map(
      (id, set) => MapEntry(id, set.map((e) => e.id).toList()),
    ),
    'scripts': {...scripts}..removeWhere((id, _) => examples.containsKey(id)),
    'states': states,
    'active': active,
    'spaces': spaces.map((key, value) => MapEntry(key, value.encode())),
    if (_temporary != null && (restore || includeTemporary))
      'temporary': layout.encode(),
  };
  static Desk read(
    Map<String, Object?> json,
    Set<String> notes, {
    bool resume = false,
  }) {
    final desk = Desk();
    if (json['schema'] != 1 && json['schema'] != 2) return desk;
    desk.restore = json['restore'] != false;
    desk.reduceMotion = json['motion'] == true;
    desk.wide = json['wide'] == true;
    if (json['scripts'] case final Map scripts) {
      for (final entry in scripts.entries) {
        if (entry.key is String &&
            !examples.containsKey(entry.key) &&
            entry.value is String) {
          desk.scripts[entry.key as String] = entry.value as String;
        }
      }
    }
    if (json['extensions'] case final List ids) {
      desk.extensions.addAll(
        ids.whereType<String>().where(desk.scripts.containsKey),
      );
    }
    if (json['grants'] case final Map grants) {
      for (final id in desk.extensions.toList()) {
        if (grants[id] case final List stored) {
          desk.enable(
            id,
            desk
                .manifest(id)
                .requested
                .where((a) => stored.contains(a.id))
                .toSet(),
          );
        }
      }
    }
    if (json['scale'] case final num scale) {
      desk.scale = scale.clamp(.85, 1.3).toDouble();
    }
    if (const ['light', 'dark'].contains(json['mode'])) {
      desk.mode = json['mode'] as String;
    }

    if (json['states'] case final Map states) {
      for (final id in desk.scripts.keys) {
        if (states[id] case final Map values) {
          try {
            desk.states[id] = decodeState(values);
          } on FormatException {
            continue;
          }
        }
      }
    }
    bool exists(String id) =>
        labels.containsKey(id) ||
        notes.contains(id) ||
        (id.startsWith('/lua/') && desk.scripts.containsKey(id.substring(5)));
    if (json['schema'] == 1) {
      desk.spaces[desk.active] = DeskLayout.read(json, exists);
    } else if (json['spaces'] case final Map spaces) {
      desk.spaces.clear();
      for (final entry in spaces.entries) {
        final name = entry.key;
        if (name is String && desk.available(name) && entry.value is Map) {
          desk.spaces[name] = DeskLayout.read(entry.value as Map, exists);
        }
      }
      if (desk.spaces.isEmpty) desk.spaces['Основное'] = DeskLayout();
      desk.activate(
        desk.spaces.containsKey(json['active'])
            ? json['active'] as String
            : desk.spaces.keys.first,
      );
    }
    if (!desk.restore && !resume || json['temporary'] is Map) {
      desk._active = '';
      desk._temporary = (resume || desk.restore) && json['temporary'] is Map
          ? DeskLayout.read(json['temporary'] as Map, exists)
          : DeskLayout();
    }
    return desk;
  }
}

class DeskLayout {
  final groups = {for (final d in Dock.values) d: <String>[]};
  final selected = <Dock, String>{};
  final sizes = {Dock.left: 360.0, Dock.right: 400.0, Dock.bottom: 300.0};
  Dock focused = Dock.center;
  bool hidden = false, railRight = false;
  Iterable<String> get tabs => groups.values.expand((ids) => ids);
  String? get current => selected[focused];
  Dock? location(String id) =>
      Dock.values.where((d) => groups[d]!.contains(id)).firstOrNull;
  void open(String id, {Dock? at}) {
    final d = location(id) ?? at ?? Dock.center;
    if (!groups[d]!.contains(id)) groups[d]!.add(id);
    selected[d] = id;
    focused = d;
  }

  void close(String id) {
    final d = location(id);
    if (d == null) return;
    final list = groups[d]!;
    final index = list.indexOf(id);
    list.removeAt(index);
    if (list.isEmpty) {
      selected.remove(d);
      if (focused == d) focused = selected.keys.firstOrNull ?? Dock.center;
    } else if (selected[d] == id) {
      selected[d] = list[index.clamp(0, list.length - 1)];
    }
  }

  void move(String id, Dock destination, {String? before}) {
    if (id == before || location(id) == null) return;
    close(id);
    final list = groups[destination]!;
    if (before != null && list.contains(before)) {
      list.insert(list.indexOf(before), id);
    }
    open(id, at: destination);
  }

  void rename(String from, String to) {
    final d = location(from);
    if (d == null) return;
    final list = groups[d]!;
    list[list.indexOf(from)] = to;
    if (selected[d] == from) selected[d] = to;
  }

  void reset() {
    final active = current;
    for (final id in tabs.toList()) {
      if (location(id) != Dock.center) move(id, Dock.center);
    }
    if (active != null) open(active);
    sizes.addAll(DeskLayout().sizes);
    hidden = railRight = false;
  }

  Map<String, Object> encode() => {
    'railRight': railRight,
    'hidden': hidden,
    'focused': focused.name,
    for (final d in Dock.values)
      d.name: {'tabs': groups[d], 'active': selected[d], 'size': sizes[d]},
  };
  static DeskLayout read(Map json, bool Function(String) exists) {
    final desk = DeskLayout();
    desk.hidden = json['hidden'] == true;
    desk.railRight = json['railRight'] == true;
    for (final d in Dock.values) {
      final row = json[d.name];
      if (row is! Map || row['tabs'] is! List) continue;
      for (final id in (row['tabs'] as List).whereType<String>()) {
        if (exists(id) && desk.location(id) == null) {
          desk.open(id, at: d);
        }
      }
      if (desk.groups[d]!.contains(row['active'])) {
        desk.selected[d] = row['active'] as String;
      }
      if (row['size'] case final num size) {
        desk.sizes[d] = size.clamp(200, 3000).toDouble();
      }
    }
    for (final d in desk.selected.keys) {
      if (json['focused'] == d.name) desk.focused = d;
    }
    return desk;
  }
}

import 'widget_engine.dart';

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
  final groups = {for (final d in Dock.values) d: <String>[]};
  final selected = <Dock, String>{};
  final sizes = {Dock.left: 360.0, Dock.right: 400.0, Dock.bottom: 300.0};
  Dock focused = Dock.center;
  bool hidden = false,
      railRight = false,
      reduceMotion = false,
      restore = true,
      wide = false;
  String mode = 'system';
  double scale = 1;
  final scripts = <String, String>{sampleId: overviewLua};
  final extensions = <String>{};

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
    sizes.addAll(Desk().sizes);
    hidden = railRight = false;
  }

  Map<String, Object> encode() => {
    'schema': 1,
    'restore': restore,
    'mode': mode,
    'scale': scale,
    'motion': reduceMotion,
    'wide': wide,
    'extensions': extensions.toList(),
    'scripts': {...scripts}..remove(sampleId),
    if (restore) ...{
      'railRight': railRight,
      'hidden': hidden,
      'focused': focused.name,
      for (final d in Dock.values)
        d.name: {'tabs': groups[d], 'active': selected[d], 'size': sizes[d]},
    },
  };
  static Desk read(Map<String, Object?> json, Set<String> notes) {
    final desk = Desk();
    if (json['schema'] != 1) return desk;
    desk.restore = json['restore'] != false;
    desk.hidden = json['hidden'] == true;
    desk.railRight = json['railRight'] == true;
    desk.reduceMotion = json['motion'] == true;
    desk.wide = json['wide'] == true;
    if (json['scripts'] case final Map scripts) {
      for (final entry in scripts.entries) {
        if (entry.key is String &&
            entry.key != sampleId &&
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
    if (json['scale'] case final num scale) {
      desk.scale = scale.clamp(.85, 1.3).toDouble();
    }
    if (const ['light', 'dark'].contains(json['mode'])) {
      desk.mode = json['mode'] as String;
    }
    if (!desk.restore) return desk;
    for (final d in Dock.values) {
      final row = json[d.name];
      if (row is! Map || row['tabs'] is! List) continue;
      for (final id in (row['tabs'] as List).whereType<String>()) {
        if ((labels.containsKey(id) || notes.contains(id)) &&
            desk.location(id) == null) {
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

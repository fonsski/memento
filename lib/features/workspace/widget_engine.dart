import 'package:flutter/services.dart';
import '../notes/domain/plan.dart';
import 'extension_data.dart';

const sampleId = 'overview';
const overviewLua = '''
local t = memento.tasks
return memento.widget {
  kind = "progress",
  title = "Мои задачи",
  detail = t.done .. " из " .. t.total .. " выполнено",
  value = t.total > 0 and t.done / t.total or 0
}
''';

const focusId = 'focus.demo';
const focusLua = '''
local s = memento.state
local event = memento.event
if event == "add" then s.count = math.min(4, (s.count or 0) + 1) end
if event == "reset" then s.count = 0 end
if event == "pause" then s.pause = 1 - (s.pause or 0) end
local n = math.floor(s.count or 0)
return memento.panel {
  kind = "progress", title = "Фокус",
  detail = "Сессии · " .. n .. " из 4", value = n / 4,
  controls = {
    { kind = "button", id = "add", label = "+ Сессия" },
    { kind = "button", id = "reset", label = "Сбросить" },
    { kind = "toggle", id = "pause", label = "Перерыв", active = s.pause == 1 }
  }
}
''';
const examples = {sampleId: overviewLua, focusId: focusLua};
String scriptTitle(String id) => switch (id) {
  sampleId => 'Обзор задач',
  focusId => 'Фокус',
  _ => id,
};

final _key = RegExp(r'^[A-Za-z0-9_-]{1,40}$');
Map<String, double> decodeState(Object? raw) {
  if (raw is! Map || raw.length > 16) throw const FormatException();
  final result = <String, double>{};
  for (final entry in raw.entries) {
    final key = entry.key, value = entry.value;
    if (key is! String ||
        !_key.hasMatch(key) ||
        value is! num ||
        !value.isFinite) {
      throw const FormatException();
    }
    result[key] = value.toDouble();
  }
  return result;
}

typedef WidgetControl = ({String id, String label, bool? active});

List<WidgetControl> _controls(Object? raw) {
  if (raw is! List || raw.length > 12) throw const FormatException();
  final ids = <String>{};
  return raw.map((item) {
    if (item is! Map) throw const FormatException();
    final id = item['id'],
        label = item['label'],
        kind = item['kind'],
        active = item['active'];
    if (id is! String ||
        !_key.hasMatch(id) ||
        !ids.add(id) ||
        label is! String ||
        label.trim().isEmpty ||
        label.length > 255 ||
        (kind != 'button' && (kind != 'toggle' || active is! bool))) {
      throw const FormatException();
    }
    return (
      id: id,
      label: label,
      active: kind == 'button' ? null : active as bool,
    );
  }).toList();
}

class WidgetSpec {
  const WidgetSpec(
    this.title,
    this.detail, {
    this.progress,
    this.action,
    this.controls = const [],
    this.state = const {},
  });
  final ExtensionAction? action;
  final List<WidgetControl> controls;
  final Map<String, double> state;
  final String title, detail;
  final double? progress;

  factory WidgetSpec.decode(Object? json) {
    if (json is! Map) throw const FormatException();
    final title = json['title'],
        detail = json['detail'] ?? '',
        kind = json['kind'],
        value = json['value'];
    if (title is! String ||
        title.trim().isEmpty ||
        title.length > 120 ||
        detail is! String ||
        detail.length > 500) {
      throw const FormatException();
    }
    final action = json['action'] == null
        ? null
        : ExtensionAction.decode(json['action']);
    final state = decodeState(json['state'] ?? const {});
    final controls = _controls(json['controls'] ?? const []);
    if (kind == 'text') {
      return WidgetSpec(
        title,
        detail,
        action: action,
        state: state,
        controls: controls,
      );
    }
    if (kind != 'progress' ||
        value is! num ||
        !value.isFinite ||
        value < 0 ||
        value > 1) {
      throw const FormatException();
    }
    return WidgetSpec(
      title,
      detail,
      state: state,
      controls: controls,
      action: action,
      progress: value.toDouble(),
    );
  }
}

class WidgetEngine {
  const WidgetEngine();
  static const channel = MethodChannel('memento/widgets');
  Future<(String, String)?> pick() async {
    final file = await channel.invokeMapMethod<String, String>('pickExtension');
    if (file == null) return null;
    final code = file['source'];
    final name = file['name'];
    if (name == null || code == null) {
      throw const FormatException('Не удалось прочитать файл.');
    }
    return (name, code.replaceFirst(RegExp(r'^\uFEFF'), ''));
  }

  Future<void> validate(String source) async {
    if (await channel.invokeMethod<bool>('validate', source) != true) {
      throw const FormatException(
        'Ошибка синтаксиса Lua или превышен лимит памяти.',
      );
    }
  }

  Future<WidgetSpec> run(
    String source, {
    required DateTime now,
    required int done,
    required int total,
    String event = '',
    Map<String, Object> input = const {},
    Map<String, double> state = const {},
  }) async {
    final result = await channel.invokeMethod<Object>('render', {
      ...input,
      'source': source,
      'date': dayKey(now),
      'done': done,
      'total': total,
      'event': event,
      'state': state,
    });
    final spec = WidgetSpec.decode(result);
    if (event.isEmpty && spec.action != null) {
      throw const FormatException('Действие без нажатия');
    }
    return spec;
  }
}

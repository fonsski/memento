import 'package:flutter/services.dart';
import '../notes/domain/plan.dart';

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

class WidgetSpec {
  const WidgetSpec(this.title, this.detail, {this.progress});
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
    if (kind == 'text') return WidgetSpec(title, detail);
    if (kind != 'progress' ||
        value is! num ||
        !value.isFinite ||
        value < 0 ||
        value > 1) {
      throw const FormatException();
    }
    return WidgetSpec(title, detail, progress: value.toDouble());
  }
}

class WidgetEngine {
  const WidgetEngine();
  static const channel = MethodChannel('memento/widgets');
  Future<WidgetSpec> run(
    String source, {
    required DateTime now,
    required int done,
    required int total,
  }) async {
    final result = await channel.invokeMethod<Object>('render', {
      'source': source,
      'date': dayKey(now),
      'done': done,
      'total': total,
    });
    return WidgetSpec.decode(result);
  }
}

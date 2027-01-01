import 'dart:convert';
import 'block.dart';
import 'plan.dart';

enum InsertKind {
  html('HTML'),
  embed('Встроить ссылку'),
  bookmark('Закладка'),
  progress('Прогресс'),
  countdown('Обратный отсчёт'),
  widget('Виджет Lua');

  const InsertKind(this.label);
  final String label;
}

Uri? embedAddress(String raw) {
  final source = raw.trim();
  final iframe = RegExp(
    r'''^<iframe\s+[^>]*?\bsrc\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(source);
  final text = iframe?[1]?.replaceAll('&amp;', '&') ?? source;
  if (RegExp(r'[\s<>\\]').hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

Uri playerAddress(Uri uri) {
  final id = switch (uri.host) {
    'www.youtube.com' ||
    'youtube.com' ||
    'm.youtube.com' => uri.queryParameters['v'],
    'youtu.be' => uri.pathSegments.firstOrNull,
    _ => null,
  };
  if (id != null && RegExp(r'^[\w-]{11}$').hasMatch(id)) {
    return Uri.https('www.youtube-nocookie.com', '/embed/$id');
  }
  if (uri.host == 'vimeo.com' && RegExp(r'^/\d+$').hasMatch(uri.path)) {
    return Uri.https('player.vimeo.com', '/video${uri.path}');
  }
  return uri;
}

int remainingDays(DateTime deadline, DateTime now) => DateTime.utc(
  deadline.year,
  deadline.month,
  deadline.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

class Insert {
  const Insert(
    this.kind,
    this.value, {
    this.title = '',
    this.height = 280,
    this.notify = false,
  });
  final InsertKind kind;
  final String value, title;
  final double height;
  final bool notify;
  bool get timed => kind == InsertKind.countdown && value.contains('T');

  static const marker = 'memento-widget-v1';
  static bool matches(Block b) =>
      b.type == BlockType.codeBlock && b.codeInfo == marker;
  String encode() => jsonEncode({
    'type': kind.name,
    'value': value,
    'title': title,
    'height': height,
    if (notify) 'notify': true,
  });
  Insert resize(double h) => Insert(
    kind,
    value,
    title: title,
    notify: notify,
    height: h.clamp(120, 900).toDouble(),
  );
  static Insert? read(String source) {
    try {
      final map = jsonDecode(source);
      if (map is! Map ||
          map['title'] is! String ||
          map['value'] is! String ||
          map['height'] is! num) {
        return null;
      }
      final kind = InsertKind.values
          .where((k) => k.name == map['type'])
          .firstOrNull;
      final value = map['value'] as String;
      if (kind == null || value.trim().isEmpty) return null;
      if ((kind == InsertKind.embed || kind == InsertKind.bookmark) &&
          embedAddress(value) == null) {
        return null;
      }
      if (kind == InsertKind.progress &&
          !RegExp(r'^(100|[0-9]{1,2})$').hasMatch(value)) {
        return null;
      }
      if (kind == InsertKind.countdown) {
        final d = DateTime.tryParse(value);
        if (d == null || (dayKey(d) != value && minuteKey(d) != value)) {
          return null;
        }
      }
      return Insert(
        kind,
        value,
        title: map['title'] as String,
        notify:
            map['notify'] == true &&
            kind == InsertKind.countdown &&
            value.contains('T'),
      ).resize((map['height'] as num).toDouble());
    } on FormatException {
      return null;
    }
  }
}

String countdownLabel(Insert item, DateTime now) {
  final target = DateTime.parse(item.value);
  if (!item.timed) {
    final days = remainingDays(target, now);
    final text = days == 0
        ? 'Сегодня'
        : days > 0
        ? 'Осталось дней · $days'
        : 'Прошло дней · ${-days}';
    return '$text   ·   ${item.value}';
  }
  final minutes = (target.difference(now).inMilliseconds / 60000).ceil();
  final text = minutes <= 0
      ? 'Завершено'
      : [
          'Осталось',
          if (minutes >= 1440) '${minutes ~/ 1440} д',
          if (minutes >= 60) '${minutes ~/ 60 % 24} ч',
          '${minutes % 60} мин',
        ].join(' ');
  return '$text   ·   ${dayKey(target)} ${clockLabel(target)}${item.notify && minutes > 0 ? "   ·   Напомнить" : ""}';
}

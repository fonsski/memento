import 'task_schedule.dart';

const monthNames = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

const _weekdays = {
  'понедельник': 1,
  'понедельнику': 1,
  'вторнику': 2,
  'среде': 3,
  'четвергу': 4,
  'пятнице': 5,
  'субботе': 6,
  'воскресенью': 7,
  'вторник': 2,
  'среда': 3,
  'среду': 3,
  'среды': 3,
  'четверг': 4,
  'пятница': 5,
  'пятницу': 5,
  'пятницы': 5,
  'суббота': 6,
  'субботу': 6,
  'субботы': 6,
  'воскресенье': 7,
  'воскресенья': 7,
  'понедельника': 1,
  'вторника': 2,
  'четверга': 4,
};

final _datePhrase = RegExp(
  r'(?:^|\s)(?:(до|к|на|в|во)\s+)?'
  '(сегодня|завтра|послезавтра|${_weekdays.keys.join("|")}|'
  r'через\s+\d{1,3}\s+(?:день|дня|дней|неделю|недели|недель)|'
  r'\d{1,2}\.\d{1,2}(?:\.\d{4})?|'
  r'\d{4}-\d{2}-\d{2}|'
  r'\d{1,2}\s+(?:'
  '${monthNames.join("|")}'
  r')(?:\s+\d{4})?)'
  r'(?:\s+(?:в\s+)?(\d{1,2}):(\d{2}))?(?=\s|$)',
  caseSensitive: false,
);
final _timeOnly = RegExp(
  r'(?:^|\s)в\s+(\d{1,2}):(\d{2})(?=\s|$)',
  caseSensitive: false,
);

class QuickEntry {
  const QuickEntry(this.title, {this.start, this.due, this.reminder});
  final String title;
  final DateTime? start, due, reminder;
  bool get recognized => start != null || due != null;

  factory QuickEntry.parse(String source, DateTime now) {
    final text = source.trim();
    final literal = QuickEntry(text);
    final matches = _datePhrase.allMatches(text).toList();
    if (matches.length > 1) return literal;
    final date = matches.firstOrNull;
    final match = date ?? _timeOnly.firstMatch(text);
    if (match == null) return literal;
    final title = text.replaceRange(match.start, match.end, '').trim();
    if (title.isEmpty) return literal;
    final today = dateOnly(now);
    var day = date == null ? today : _parseDay(date[2]!.toLowerCase(), today);
    if (day == null) return literal;
    final hours = match[date == null ? 1 : 3];
    DateTime? reminder;
    if (hours != null) {
      final h = int.parse(hours), m = int.parse(match[date == null ? 2 : 4]!);
      if (h > 23 || m > 59) return literal;
      reminder = DateTime(day.year, day.month, day.day, h, m);
      if (date == null && !reminder.isAfter(now)) {
        day = DateTime(day.year, day.month, day.day + 1);
        reminder = DateTime(day.year, day.month, day.day, h, m);
      }
      if (reminder.hour != h || !reminder.isAfter(now)) return literal;
    } else if (RegExp(
      r'^\s+(?:в\s+)?\d+:',
      caseSensitive: false,
    ).hasMatch(text.substring(match.end))) {
      return literal;
    }
    final prefix = date?[1]?.toLowerCase();
    final deadline = prefix == 'до' || prefix == 'к';
    return QuickEntry(
      title,
      start: deadline ? null : day,
      due: deadline ? day : null,
      reminder: reminder,
    );
  }
}

DateTime? _parseDay(String phrase, DateTime today) {
  DateTime plus(int offset) =>
      DateTime(today.year, today.month, today.day + offset);
  const relative = {'сегодня': 0, 'завтра': 1, 'послезавтра': 2};
  if (relative[phrase] case final int offset) return plus(offset);
  if (_weekdays[phrase] case final int weekday) {
    final days = (weekday - today.weekday) % 7;
    return plus(days == 0 ? 7 : days);
  }
  final words = phrase.split(RegExp(r'\s+'));
  if (words.first == 'через') {
    return plus(int.parse(words[1]) * (words.last.startsWith('недел') ? 7 : 1));
  }
  final parts = phrase.contains('-')
      ? phrase.split('-').reversed.toList()
      : phrase.contains('.')
      ? phrase.split('.')
      : words;
  final d = int.parse(parts.first);
  final m = int.tryParse(parts[1]) ?? monthNames.indexOf(parts[1]) + 1;
  final year = parts.length == 3 ? int.parse(parts[2]) : null;
  if (year == 0 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  for (int y = year ?? today.year; y <= (year ?? today.year + 8); y++) {
    final candidate = DateTime(y, m, d);
    if (candidate.month == m && (year != null || !candidate.isBefore(today))) {
      return candidate;
    }
  }
  return null;
}

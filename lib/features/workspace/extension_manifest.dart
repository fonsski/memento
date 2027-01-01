import 'dart:convert';

enum ExtensionAccess {
  notesRead('notes.read', 'Читать и искать заметки'),
  notesWrite('notes.write', 'Создавать и дополнять заметки'),
  tasksRead('tasks.read', 'Читать задачи и их даты'),
  tasksWrite('tasks.write', 'Создавать и завершать задачи'),
  calendarRead('calendar.read', 'Смотреть расписание и открывать календарь');

  const ExtensionAccess(this.id, this.label);
  final String id, label;
}

class ExtensionManifest {
  const ExtensionManifest(this.id, this.name, this.version, this.requested);
  final String id, name, version;
  final Set<ExtensionAccess> requested;
  static final _id = RegExp(r'^[a-z][a-z0-9_-]{0,39}$');
  static final _header = RegExp(
    r'^--\s*@(id|name|version|permissions)\s+(.+)$',
  );
  factory ExtensionManifest.parse(String source, String fallback) {
    if (source.trim().isEmpty ||
        source.contains('\x00') ||
        source.length > 16000) {
      throw const FormatException('Допустимо от 1 до 16 000 символов Lua.');
    }
    final fields = <String, String>{};
    for (final line in const LineSplitter().convert(source)) {
      final text = line.trim();
      if (text.isEmpty) continue;
      if (!text.startsWith('--')) break;
      final match = _header.firstMatch(text);
      if (match == null) continue;
      if (fields.containsKey(match[1])) {
        throw FormatException('Повторяется @${match[1]}');
      }
      fields[match[1]!] = match[2]!.trim();
    }
    final id = fields['id'] ?? fallback;
    if (!_id.hasMatch(id)) {
      throw const FormatException(
        'Укажите -- @id с маленькой латинской буквы. Допускаются a–z, 0–9, дефис и подчёркивание, до 40 знаков.',
      );
    }
    final name = fields['name'] ?? id;
    final version = fields['version'] ?? '1.0.0';
    if (name.length > 80 ||
        !RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(version)) {
      throw const FormatException(
        'Проверьте название (до 80 знаков) и версию (например, 1.0.0).',
      );
    }
    final requested = <ExtensionAccess>{};
    for (final k
        in (fields['permissions'] ?? '')
            .split(RegExp(r'[,\s]+'))
            .where((s) => s.isNotEmpty)) {
      final access = ExtensionAccess.values.where((v) => v.id == k).firstOrNull;
      if (access == null) throw FormatException('Неизвестное разрешение «$k»');
      requested.add(access);
    }
    return ExtensionManifest(id, name, version, Set.unmodifiable(requested));
  }

  static ExtensionManifest existing(String source, String id) {
    try {
      final manifest = ExtensionManifest.parse(source, id);
      if (manifest.id == id) return manifest;
    } on FormatException {
      // Legacy scripts may use their own header comments.
    }
    return ExtensionManifest(id, id, '1.0.0', const {});
  }
}

/// Projected row indices keep edits attached to the original Markdown rows.
List<int> visibleRows(
  List<List<String>> rows, {
  String query = '',
  int? sort,
  bool descending = false,
}) {
  final needle = query.trim().toLowerCase();
  final ids = [
    for (int i = 1; i < rows.length; i++)
      if (needle.isEmpty ||
          rows[i].any((s) => s.toLowerCase().contains(needle)))
        i,
  ];
  if (sort != null && rows.isNotEmpty && sort < rows.first.length) {
    ids.sort((a, b) {
      final x = rows[a][sort].trim().toLowerCase();
      final y = rows[b][sort].trim().toLowerCase();
      final n = num.tryParse(x.replaceAll(',', '.'));
      final m = num.tryParse(y.replaceAll(',', '.'));
      final order = n != null && m != null
          ? n.compareTo(m)
          : n != null
          ? -1
          : m != null
          ? 1
          : x.compareTo(y);
      return order == 0
          ? a.compareTo(b)
          : descending
          ? -order
          : order;
    });
  }
  return ids;
}

const taskColumns = ['Запланировано', 'В работе', 'Готово'];

int defaultGroup(List<String> header) {
  final status = header.indexWhere(
    (s) => ['статус', 'status', 'этап'].contains(s.toLowerCase()),
  );
  return status >= 0
      ? status
      : header.length > 1
      ? 1
      : 0;
}

Map<String, List<int>> groupRows(
  List<List<String>> rows,
  List<int> ids,
  int field,
) {
  final result = <String, List<int>>{};
  if (['статус', 'status'].contains(rows.first[field].toLowerCase())) {
    for (final status in taskColumns) {
      result[status] = [];
    }
  }
  for (final row in rows.skip(1)) {
    result.putIfAbsent(row[field].trim(), () => []);
  }
  for (final i in ids) {
    result[rows[i][field].trim()]!.add(i);
  }
  if (result.isEmpty) result[''] = [];
  return result;
}

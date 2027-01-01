import 'dart:ui';

enum Arrange { left, top, row, column }

Map<String, Rect> arrange(Map<String, Rect> rects, Arrange mode) {
  if (rects.isEmpty) return {};
  final bounds = rects.values.reduce((a, b) => a.expandToInclude(b));
  final entries = rects.entries.toList();
  if (mode == Arrange.row) {
    entries.sort((a, b) => a.value.left.compareTo(b.value.left));
  }
  if (mode == Arrange.column) {
    entries.sort((a, b) => a.value.top.compareTo(b.value.top));
  }
  final result = <String, Rect>{};
  double x = bounds.left, y = bounds.top;
  for (final e in entries) {
    final r = e.value;
    final at = switch (mode) {
      Arrange.left => Offset(bounds.left, r.top),
      Arrange.top => Offset(r.left, bounds.top),
      Arrange.row || Arrange.column => Offset(x, y),
    };
    result[e.key] = at & r.size;
    if (mode == Arrange.row) x += r.width + 36;
    if (mode == Arrange.column) y += r.height + 36;
  }
  return result;
}

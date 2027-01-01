import 'dart:ui';
import 'diagram.dart';

class DiagramCodec {
  static List<Object> encode(Diagram diagram, List<String> ids) {
    final keys = {for (final (i, id) in ids.indexed) id: i};
    Object? endpoint(Anchor a) {
      final point = a.point;
      if (point != null) return [point.dx, point.dy];
      return keys[a.id] ??
          (diagram.shapes.any((s) => s.id == a.id) ? a.id : null);
    }

    return [
      [
        for (final s in diagram.shapes)
          [
            s.id,
            s.figure.name,
            s.bounds.left,
            s.bounds.top,
            s.bounds.width,
            s.bounds.height,
            s.color,
            s.label,
          ],
      ],
      [
        for (final link in diagram.links)
          if (endpoint(link.start) != null && endpoint(link.end) != null)
            [endpoint(link.start), endpoint(link.end), link.arrow],
      ],
    ];
  }

  static Diagram decode(List<Object?> shapes, List<Object?> links, int blocks) {
    final result = <Shape>[];
    final ids = <String>{};
    for (final entry in shapes) {
      if (entry case [
        final String id,
        final String kind,
        final num x,
        final num y,
        final num w,
        final num h,
        final int color,
        final String text,
      ]) {
        final figure = Figure.values.where((f) => f.name == kind).firstOrNull;
        if (figure != null &&
            id.startsWith('s') &&
            ids.add(id) &&
            [x, y, w, h].every((n) => n.isFinite) &&
            w >= 80 &&
            h >= 60 &&
            color >= 0 &&
            color <= 0xffffffff) {
          result.add(
            Shape(
              id,
              Rect.fromLTWH(
                x.toDouble(),
                y.toDouble(),
                w.toDouble(),
                h.toDouble(),
              ),
              figure,
              color,
              text,
            ),
          );
          continue;
        }
      }
      throw const FormatException('Invalid shape');
    }
    Anchor? endpoint(Object? a) {
      if (a is int && a >= 0 && a < blocks) return Anchor.node('b$a');
      if (a is String && ids.contains(a)) return Anchor.node(a);
      if (a case [final num x, final num y] when x.isFinite && y.isFinite) {
        return Anchor.free(Offset(x.toDouble(), y.toDouble()));
      }
      return null;
    }

    final edges = <Connector>[];
    for (final entry in links) {
      if (entry case [final Object a, final Object b, final bool arrow]) {
        final start = endpoint(a), end = endpoint(b);
        if (start != null && end != null) {
          edges.add(Connector(start, end, arrow: arrow));
          continue;
        }
      }
      throw const FormatException('Invalid connection');
    }
    return Diagram(shapes: result, links: edges);
  }
}

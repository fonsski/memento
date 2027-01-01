import 'dart:math' as math;
import 'dart:ui';

enum Figure { rectangle, oval, diamond }

class Shape {
  const Shape(this.id, this.bounds, this.figure, this.color, this.label);
  final String id;
  final Rect bounds;
  final Figure figure;
  final int color;
  final String label;

  Shape at(Rect rect) => Shape(id, rect, figure, color, label);
}

class Anchor {
  const Anchor.node(String this.id) : point = null;
  const Anchor.free(Offset this.point) : id = null;
  final String? id;
  final Offset? point;
}

class Connector {
  const Connector(this.start, this.end, {this.arrow = true});
  final Anchor start, end;
  final bool arrow;
  bool touches(String id) => start.id == id || end.id == id;
}

class Diagram {
  const Diagram({this.shapes = const [], this.links = const []});
  final List<Shape> shapes;
  final List<Connector> links;

  Diagram put(Shape shape) => Diagram(
    shapes: [...shapes.where((s) => s.id != shape.id), shape],
    links: links,
  );
  Diagram remove(String id) => Diagram(
    shapes: shapes.where((s) => s.id != id).toList(),
    links: links.where((l) => !l.touches(id)).toList(),
  );
  Diagram connect(Connector link) =>
      Diagram(shapes: shapes, links: [...links, link]);
  Diagram change(Connector old, Connector? replacement) => Diagram(
    shapes: shapes,
    links: [
      for (final l in links)
        if (l != old) l else ?replacement,
    ],
  );
}

Offset edgePoint(Rect rect, Figure figure, Offset toward) {
  final d = toward - rect.center;
  if (d == Offset.zero) return rect.center;
  final x = d.dx.abs() * 2 / rect.width;
  final y = d.dy.abs() * 2 / rect.height;
  final factor = switch (figure) {
    Figure.rectangle => math.max(x, y),
    Figure.oval => math.sqrt(x * x + y * y),
    Figure.diamond => x + y,
  };
  return rect.center + d / factor;
}

class Segment {
  const Segment(this.a, this.b);
  final Offset a, b;
  double distance(Offset point) {
    final delta = b - a;
    if (delta.distanceSquared == 0) return (point - a).distance;
    final d = point - a;
    final t = ((d.dx * delta.dx + d.dy * delta.dy) / delta.distanceSquared)
        .clamp(0.0, 1.0);
    return (d - delta * t).distance;
  }
}

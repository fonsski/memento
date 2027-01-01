import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/diagram.dart';
import '../../../core/widgets/workbench.dart';

const swatches = [
  0xff477cef,
  0xff16a57b,
  0xffed9943,
  0xffed6288,
  0xff9363eb,
  0xff78859b,
];
const figures = {
  Figure.rectangle: (Icons.crop_square_rounded, 'Прямоугольник'),
  Figure.oval: (Icons.circle_outlined, 'Овал'),
  Figure.diamond: (Icons.diamond_outlined, 'Ромб'),
};

Future<void> editFigure(
  BuildContext context,
  Shape shape,
  ValueChanged<Shape?> save, {
  bool fresh = false,
}) async {
  var label = shape.label;
  var color = shape.color;
  var kind = shape.figure;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) => AlertDialog(
        title: Text(fresh ? 'Новая фигура' : 'Фигура'),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: label,
                  autofocus: true,
                  decoration: const InputDecoration(hintText: 'Подпись'),
                  onChanged: (v) => label = v,
                  onFieldSubmitted: (_) => Navigator.pop(context, true),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final e in figures.entries)
                      Tool(
                        e.value.$1,
                        e.value.$2,
                        () => change(() => kind = e.key),
                        active: kind == e.key,
                        size: 40,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in swatches)
                      InkWell(
                        onTap: () => change(() => color = c),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: Color(c),
                          child: c == color
                              ? const Icon(
                                  Icons.check,
                                  size: 17,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (!fresh)
            Tool(
              Icons.delete_outline,
              'Удалить фигуру',
              () => Navigator.pop(context, false),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(fresh ? 'Добавить' : 'Сохранить'),
          ),
        ],
      ),
    ),
  );
  if (ok != null && context.mounted) {
    save(ok ? Shape(shape.id, shape.bounds, kind, color, label.trim()) : null);
  }
}

class FigurePaint extends CustomPainter {
  const FigurePaint(this.shape, this.surface);
  final Shape shape;
  final Color surface;
  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(1);
    final path = Path();
    switch (shape.figure) {
      case Figure.rectangle:
        path.addRRect(RRect.fromRectAndRadius(r, const Radius.circular(14)));
      case Figure.oval:
        path.addOval(r);
      case Figure.diamond:
        path.addPolygon([
          r.topCenter,
          r.centerRight,
          r.bottomCenter,
          r.centerLeft,
        ], true);
    }
    final color = Color(shape.color);
    canvas.drawPath(
      path,
      Paint()..color = Color.alphaBlend(color.withValues(alpha: .15), surface),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(FigurePaint old) =>
      old.shape != shape || old.surface != surface;
}

class CanvasLines extends CustomPainter {
  const CanvasLines(
    this.offset,
    this.zoom,
    this.lines,
    this.preview,
    this.scheme,
  );
  final Offset offset;
  final double zoom;
  final Map<Connector, Segment> lines;
  final Segment? preview;
  final ColorScheme scheme;
  @override
  void paint(Canvas canvas, Size size) {
    final dots = Paint()..color = scheme.onSurface.withValues(alpha: .14);
    double step = 24 * zoom;
    while (step < 14) {
      step *= 2;
    }
    for (double x = offset.dx % step; x < size.width; x += step) {
      for (double y = offset.dy % step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1, dots);
      }
    }
    void draw(Segment s, bool arrow, Color color) {
      final a = s.a * zoom + offset, b = s.b * zoom + offset;
      if (!(Offset.zero & size).overlaps(Rect.fromPoints(a, b).inflate(12))) {
        return;
      }
      final line = Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(a, b, line);
      if (arrow) {
        for (final d in [-.46, .46]) {
          canvas.drawLine(
            b,
            b -
                Offset.fromDirection(
                  (b - a).direction + d,
                  math.min(12, (b - a).distance * .45),
                ),
            line,
          );
        }
      }
      canvas.drawCircle(a, 3, line);
    }

    for (final entry in lines.entries) {
      draw(entry.value, entry.key.arrow, scheme.primary.withValues(alpha: .83));
    }
    if (preview != null) draw(preview!, true, scheme.primary);
  }

  @override
  bool shouldRepaint(CanvasLines old) => true;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import '../domain/diagram.dart';
import 'diagram_widgets.dart';
import 'selection_tools.dart';
import '../domain/selection_layout.dart';

import '../../../core/widgets/workbench.dart';
import '../domain/block.dart';

class BlockCanvas extends StatefulWidget {
  const BlockCanvas({
    super.key,
    required this.blocks,
    required this.positions,
    required this.diagram,
    required this.update,
    required this.builder,
    required this.move,
    required this.add,
    required this.menu,
  });
  final List<Block> blocks;
  final Diagram diagram;
  final ValueChanged<Diagram> update;
  final Map<String, Offset> positions;
  final Widget Function(Block) builder;
  final void Function(Map<String, Offset>, Diagram) move;
  final ValueChanged<Offset> add;
  final void Function(Block, Offset) menu;

  @override
  State<BlockCanvas> createState() => _BlockCanvasState();
}

class _BlockCanvasState extends State<BlockCanvas>
    with SingleTickerProviderStateMixin {
  Offset _shift = Offset.zero, _focus = Offset.zero;
  double _scale = 1, _initial = 1;
  String? _dragging;
  final _drag = <String, Rect>{};
  final _selected = <String>{};
  final _bodies = <String, Widget>{};
  bool _selecting = false;
  Offset? _corner;
  Rect? _marquee;
  late final AnimationController _camera;
  @override
  void initState() {
    super.initState();
    _camera = AnimationController(vsync: this)..addListener(_frame);
  }

  Offset _from = Offset.zero, _to = Offset.zero;
  double _fromScale = 1, _toScale = 1;

  @override
  void didUpdateWidget(BlockCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bodies.clear();
    final ids = {
      for (final b in widget.blocks) b.id,
      for (final s in widget.diagram.shapes) s.id,
    };
    _selected.retainAll(ids);
    _drag.removeWhere((id, _) => !ids.contains(id));
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _frame() {
    final t = Curves.easeOutCubic.transform(_camera.value);
    setState(() {
      _scale = _fromScale + (_toScale - _fromScale) * t;
      _shift = Offset.lerp(_from, _to, t)!;
    });
  }

  void _animate(double z, Offset shift) {
    _camera.stop();
    _from = _shift;
    _to = shift;
    _fromScale = _scale;
    _toScale = z;
    _camera.duration = motion(context, 255);
    _camera.forward(from: 0);
  }

  bool _linking = false;
  Anchor? _start;
  Offset? _cursor;
  final _keys = <String, GlobalKey>{};
  final _heights = <String, double>{};
  final _rects = <String, Rect>{};
  final _kinds = <String, Figure>{};

  Offset _world(Offset p) => (p - _shift) / _scale;
  void _zoom(double z, Offset point, {bool direct = false}) {
    final scale = z.clamp(.000001, 5.0);
    final shift = point - _world(point) * scale;
    if (!direct) {
      _animate(scale, shift);
      return;
    }
    _camera.stop();
    setState(() {
      _scale = scale;
      _shift = shift;
    });
  }

  double get _target => _camera.isAnimating ? _toScale : _scale;

  void _layout(double width) {
    _rects.clear();
    _kinds.clear();
    double x = 18, y = 32, height = 0;
    for (final b in widget.blocks) {
      final w = b.type == BlockType.table
          ? (width - 64).clamp(520.0, 770.0)
          : (width - 36).clamp(230.0, 310.0);
      if (x > 18 && x + w > width - 14) {
        x = 18;
        y += height + 32;
        height = 0;
      }
      final h = _heights[b.id] ?? 100;
      final p = widget.positions[b.id] ?? Offset(x, y);
      _rects[b.id] = _drag[b.id] ?? p & Size(w, h);
      height = math.max(height, h);
      x += w + 32;
    }
    _keys.removeWhere((id, _) => !_rects.containsKey(id));
    for (final shape in widget.diagram.shapes) {
      _rects[shape.id] = _drag[shape.id] ?? shape.bounds;
      _kinds[shape.id] = shape.figure;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      bool changed = false;
      for (final e in _keys.entries) {
        final h = e.value.currentContext?.size?.height;
        if (h != null && _heights[e.key] != h) {
          _heights[e.key] = h;
          changed = true;
        }
      }
      if (changed) setState(() {});
    });
  }

  Anchor _anchor(Offset world) {
    for (final e in _rects.entries.toList().reversed) {
      if (!e.value.inflate(5 / _scale).contains(world)) continue;
      final b = widget.blocks.where((b) => b.id == e.key).firstOrNull;
      if (b?.type == BlockType.paragraph && b!.text.trim().isEmpty) continue;
      return Anchor.node(e.key);
    }
    return Anchor.free(world);
  }

  Segment? _segment(Anchor a, Anchor b) {
    final p = a.point ?? _rects[a.id]?.center,
        q = b.point ?? _rects[b.id]?.center;
    if (p == null || q == null) return null;
    Offset edge(Anchor e, Offset target) =>
        e.point ??
        edgePoint(_rects[e.id]!, _kinds[e.id] ?? Figure.rectangle, target);
    return Segment(edge(a, q), edge(b, p));
  }

  void _cancel() {
    setState(() {
      _start = null;
      _cursor = null;
      _linking = false;
      _selecting = false;
      _corner = null;
      _marquee = null;
      _selected.clear();
    });
  }

  void _point(Offset p) {
    final at = _anchor(_world(p));
    if (_start == null) {
      setState(() {
        _start = at;
        _cursor = _world(p);
      });
      return;
    }
    final a = _start!;
    final s = _segment(a, at);
    if (s != null &&
        (a.id == null || a.id != at.id) &&
        (s.b - s.a).distance * _scale > 5) {
      widget.update(widget.diagram.connect(Connector(a, at)));
    }
    _cancel();
  }

  Future<void> _lineMenu(Connector link, Offset at) async {
    final result = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size.zero,
        Offset.zero & MediaQuery.sizeOf(context),
      ),
      items: [
        PopupMenuItem(
          value: 1,
          child: Text(link.arrow ? 'Линия без стрелки' : 'Добавить стрелку'),
        ),
        const PopupMenuItem(value: 2, child: Text('Развернуть')),
        const PopupMenuItem(value: 3, child: Text('Удалить связь')),
      ],
    );
    if (result == null || !mounted) return;
    widget.update(
      widget.diagram.change(link, switch (result) {
        1 => Connector(link.start, link.end, arrow: !link.arrow),
        2 => Connector(link.end, link.start),
        _ => null,
      }),
    );
  }

  void _figure(Shape shape, {bool fresh = false}) {
    editFigure(context, shape, (edited) {
      widget.update(
        edited == null
            ? widget.diagram.remove(shape.id)
            : widget.diagram.put(edited),
      );
    }, fresh: fresh);
  }

  void _toggle(String id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _pan(String id, Offset delta, {bool resize = false}) {
    _camera.stop();
    setState(() {
      _dragging = id;
      if (resize) {
        final r = _drag[id] ?? _rects[id]!;
        _drag[id] = Rect.fromLTWH(
          r.left,
          r.top,
          math.max(100, r.width + delta.dx),
          math.max(72, r.height + delta.dy),
        );
        return;
      }
      if (!_selected.contains(id)) _selected.clear();
      for (final key in _selected.isEmpty ? {id} : _selected) {
        _drag[key] = (_drag[key] ?? _rects[key]!).shift(delta);
      }
    });
  }

  void _apply(Map<String, Rect> rects) {
    final diagram = Diagram(
      links: widget.diagram.links,
      shapes: [
        for (final shape in widget.diagram.shapes)
          if (rects[shape.id] case final Rect r) shape.at(r) else shape,
      ],
    );
    widget.move({
      for (final e in rects.entries)
        if (!_kinds.containsKey(e.key)) e.key: e.value.topLeft,
    }, diagram);
  }

  void _end(String id) {
    if (_dragging != id) return;
    _apply(_drag);
    _clearDrag();
  }

  void _clearDrag() => setState(() {
    _drag.clear();
    _dragging = null;
  });

  void _finishSelection() {
    final box = _marquee;
    setState(() {
      if (!HardwareKeyboard.instance.isShiftPressed) _selected.clear();
      if (box != null) {
        for (final e in _rects.entries) {
          if (box.overlaps(e.value)) _selected.add(e.key);
        }
      }
      _selecting = false;
      _marquee = null;
      _corner = null;
    });
  }

  Widget _selectionLayer() => MouseRegion(
    cursor: SystemMouseCursors.precise,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onPanStart: (d) => _corner = _world(d.localPosition),
      onPanUpdate: (d) => setState(
        () => _marquee = Rect.fromPoints(_corner!, _world(d.localPosition)),
      ),
      onPanEnd: (_) => _finishSelection(),
      onTapUp: (d) {
        final p = _world(d.localPosition);
        final hit = _rects.entries
            .toList()
            .reversed
            .where((e) => e.value.contains(p))
            .firstOrNull;
        if (hit != null) _toggle(hit.key);
        setState(() => _selecting = false);
      },
    ),
  );

  Widget _outline(Rect r, Color color, {bool fill = false}) =>
      Positioned.fromRect(
        rect: Rect.fromPoints(
          r.topLeft * _scale + _shift,
          r.bottomRight * _scale + _shift,
        ).inflate(fill ? 0 : 4),
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(fill ? 2 : 12),
              border: Border.all(color: color, width: 1.5),
              color: fill ? color.withValues(alpha: .09) : null,
            ),
          ),
        ),
      );

  Widget _place(String id, Widget child) {
    final r = _rects[id]!;
    final p = r.topLeft * _scale + _shift;
    return Positioned(
      key: ValueKey(id),
      left: p.dx,
      top: p.dy,
      width: r.width,
      child: Transform.scale(
        scale: _scale,
        alignment: Alignment.topLeft,
        child: child,
      ),
    );
  }

  Widget _block(Block block, ThemeData theme) {
    final id = block.id;
    final active = _dragging == id;
    return _place(
      id,
      AnimatedContainer(
        key: _keys.putIfAbsent(id, () => GlobalKey()),
        duration: motion(context, 130),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: active || _start?.id == id
                ? theme.colorScheme.primary
                : theme.dividerColor,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0x14000000),
              blurRadius: active ? 22 : 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) => _pan(id, d.delta),
                onPanEnd: (_) => _end(id),
                onPanCancel: _clearDrag,
                onTapUp: (d) => HardwareKeyboard.instance.isShiftPressed
                    ? _toggle(id)
                    : widget.menu(block, d.globalPosition),
                child: SizedBox(
                  width: double.infinity,
                  height: 28,
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            _bodies.putIfAbsent(
              id,
              () => RepaintBoundary(child: widget.builder(block)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _shape(Shape s, ThemeData theme) {
    final r = _rects[s.id]!;
    return _place(
      s.id,
      SizedBox(
        height: r.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) => _pan(s.id, d.delta),
                onPanEnd: (_) => _end(s.id),
                onPanCancel: _clearDrag,
                onTap: () => HardwareKeyboard.instance.isShiftPressed
                    ? _toggle(s.id)
                    : _figure(s),
                child: CustomPaint(
                  painter: FigurePaint(s, theme.colorScheme.surface),
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: s.figure == Figure.diamond
                            ? r.width * .22
                            : 16,
                        vertical: 10,
                      ),
                      child: Text(
                        s.label,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        maxLines: math.max(1, (r.height / 28).floor()),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              right: 0,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeDownRight,
                child: GestureDetector(
                  onPanUpdate: (d) => _pan(s.id, d.delta, resize: true),
                  onPanEnd: (_) => _end(s.id),
                  onPanCancel: _clearDrag,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(
                      Icons.south_east_rounded,
                      size: 13,
                      color: Color(s.color),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _fit(Size size) {
    final rects = [
      ..._rects.values,
      for (final l in widget.diagram.links)
        for (final a in [l.start, l.end])
          if (a.point != null) a.point! & Size.zero,
    ];
    if (rects.isEmpty) return;
    final r = rects.reduce((a, b) => a.expandToInclude(b));
    final scale = math
        .min((size.width - 56) / r.width, (size.height - 122) / r.height)
        .clamp(.000001, 1.2);
    _animate(scale, size.center(const Offset(0, -28)) - r.center * scale);
  }

  Widget _tools(Size size) {
    final center = size.center(Offset.zero);
    void create(Figure figure) {
      final shape = Shape(
        's${DateTime.now().microsecondsSinceEpoch}',
        Rect.fromCenter(center: _world(center), width: 202, height: 114),
        figure,
        swatches.first,
        '',
      );
      _figure(shape, fresh: true);
    }

    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tool(Icons.select_all_rounded, 'Выделить рамкой', () {
                _camera.stop();
                if (_selecting) {
                  _cancel();
                  return;
                }
                FocusScope.of(context).unfocus();
                setState(() {
                  _start = null;
                  _linking = false;
                  _selecting = true;
                });
              }, active: _selecting),
              Tool(Icons.add_box_outlined, 'Новый блок', () {
                _cancel();
                widget.add(_world(center) - const Offset(145, 44));
              }),
              PopupMenuButton<Figure>(
                tooltip: 'Фигуры',
                onSelected: create,
                itemBuilder: (_) => [
                  for (final e in figures.entries)
                    PopupMenuItem(
                      value: e.key,
                      child: Row(
                        children: [
                          Icon(e.value.$1, size: 19),
                          const SizedBox(width: 9),
                          Text(e.value.$2),
                        ],
                      ),
                    ),
                ],
                child: const SizedBox.square(
                  dimension: 34,
                  child: Icon(Icons.category_outlined, size: 19),
                ),
              ),
              Tool(Icons.north_east_rounded, 'Стрелка или связь', () {
                FocusScope.of(context).unfocus();
                if (_linking) {
                  _cancel();
                } else {
                  _cancel();
                  setState(() => _linking = true);
                }
              }, active: _linking),
              Tool(Icons.fit_screen_outlined, 'Показать всё', () => _fit(size)),
              const SizedBox(width: 14, height: 20, child: VerticalDivider()),
              Tool(
                Icons.remove,
                'Уменьшить',
                () => _zoom(_target / 1.2, center),
              ),
              InkWell(
                onTap: () => _zoom(1, center),
                child: SizedBox(
                  width: 49,
                  child: Text(
                    '${(_scale * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              ),
              Tool(Icons.add, 'Увеличить', () => _zoom(_target * 1.2, center)),
              Tool(
                Icons.center_focus_strong_outlined,
                'К началу',
                () => _animate(1, Offset.zero),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        _layout(box.maxWidth);
        final lines = <Connector, Segment>{
          for (final link in widget.diagram.links)
            if (_segment(link.start, link.end) case final Segment s) link: s,
        };
        final preview = _start != null && _cursor != null
            ? _segment(_start!, _anchor(_cursor!))
            : null;
        return CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
          child: Focus(
            autofocus: true,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        GestureBinding.instance.pointerSignalResolver.register(
                          event,
                          (_) {
                            if (HardwareKeyboard.instance.isControlPressed ||
                                HardwareKeyboard.instance.isMetaPressed) {
                              _zoom(
                                _scale * math.exp(-event.scrollDelta.dy * .003),
                                event.localPosition,
                                direct: true,
                              );
                            } else {
                              _camera.stop();
                              setState(() => _shift -= event.scrollDelta);
                            }
                          },
                        );
                      }
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (d) {
                        _camera.stop();
                        _focus = _world(d.localFocalPoint);
                        _initial = _scale;
                      },
                      onScaleUpdate: (d) => setState(() {
                        _scale = d.scale == 1
                            ? _initial
                            : (_initial * d.scale).clamp(.000001, 5);
                        _shift = d.localFocalPoint - _focus * _scale;
                      }),
                      onTapUp: (d) {
                        FocusScope.of(context).unfocus();
                        if (_selected.isNotEmpty) _cancel();
                        for (final link in lines.keys.toList().reversed) {
                          if (lines[link]!.distance(_world(d.localPosition)) *
                                  _scale <
                              10) {
                            _lineMenu(link, d.globalPosition);
                            break;
                          }
                        }
                      },
                      child: CustomPaint(
                        painter: CanvasLines(
                          _shift,
                          _scale,
                          lines,
                          preview,
                          theme.colorScheme,
                        ),
                      ),
                    ),
                  ),
                  for (final block in widget.blocks) _block(block, theme),
                  for (final shape in widget.diagram.shapes)
                    _shape(shape, theme),
                  for (final id in _selected)
                    _outline(_rects[id]!, theme.colorScheme.primary),
                  if (_marquee != null)
                    _outline(_marquee!, theme.colorScheme.primary, fill: true),
                  if (_selecting) ...[
                    _selectionLayer(),
                    if (_marquee == null)
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Center(
                          child: IgnorePointer(
                            child: Material(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(14),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 7,
                                ),
                                child: Text(
                                  'Обведите объекты или нажмите на один',
                                  style: theme.textTheme.labelMedium,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                  if (_selected.isNotEmpty && !_selecting)
                    Positioned(
                      top: 12,
                      left: 8,
                      right: 8,
                      child: Center(
                        child: Entrance(
                          child: SelectionTools(
                            count: _selected.length,
                            arrange: (mode) => _apply(
                              arrange({
                                for (final id in _selected) id: _rects[id]!,
                              }, mode),
                            ),
                            clear: _cancel,
                          ),
                        ),
                      ),
                    ),
                  if (_linking) ...[
                    MouseRegion(
                      cursor: SystemMouseCursors.precise,
                      onHover: (e) {
                        if (_start != null) {
                          setState(() => _cursor = _world(e.localPosition));
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _point(d.localPosition),
                        onPanStart: (d) {
                          if (_start == null) _point(d.localPosition);
                        },
                        dragStartBehavior: DragStartBehavior.down,
                        onPanUpdate: (d) =>
                            setState(() => _cursor = _world(d.localPosition)),
                        onPanEnd: (d) => _point(d.localPosition),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: Center(
                        child: Material(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(18),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _start == null
                                        ? 'Выберите начало стрелки'
                                        : 'Выберите конец стрелки',
                                    style: theme.textTheme.labelMedium,
                                  ),
                                ),
                                Tool(Icons.close, 'Отменить связь', _cancel),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  Positioned(
                    bottom: 18,
                    left: 8,
                    right: 8,
                    child: Center(child: _tools(box.biggest)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

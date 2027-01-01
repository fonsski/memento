import 'dart:convert';
import 'dart:ui';

import 'block.dart';
import 'block_parser.dart';
import 'block_serializer.dart';
import 'diagram.dart';
import 'diagram_codec.dart';

/// Local editing ids never leak into the file. Positions follow the order of
/// nonempty Markdown blocks, including after a drag in the document.
class DocumentLayout {
  DocumentLayout(
    this.blocks,
    this.positions, {
    Set<String>? boards,
    this.diagram = const Diagram(),
  }) : boards = boards ?? {};
  final Set<String> boards;
  final Diagram diagram;

  final List<Block> blocks;
  final Map<String, Offset> positions;
  static final _trailer = RegExp(
    r'\n\n<!-- memento-layout:v([12]) (\[.*\]) -->\s*$',
  );

  static bool _visible(Block block) =>
      block.type != BlockType.paragraph || block.text.trim().isNotEmpty;

  static (String, List<Object?>, Diagram) _split(String source) {
    final match = _trailer.firstMatch(source);
    if (match != null) {
      try {
        final data = jsonDecode(match[2]!);
        if (match[1] == '2' && data is List && data.length == 3) {
          if (data case [
            final List<Object?> points,
            final List<Object?> shapes,
            final List<Object?> links,
          ] when points.every(_validEntry)) {
            return (
              source.substring(0, match.start),
              points,
              DiagramCodec.decode(shapes, links, points.length),
            );
          }
        }
        final values = match[1] == '1' ? data : null;
        if (values is List<Object?> && values.every(_validEntry)) {
          return (source.substring(0, match.start), values, const Diagram());
        }
      } on FormatException {
        // Keep unrecognized metadata in the editable text.
      }
    }
    return (source, const [], const Diagram());
  }

  static bool _validEntry(Object? value) => switch (value) {
    null || ['board'] => true,
    [final num x, final num y] ||
    [final num x, final num y, 'board'] => x.isFinite && y.isFinite,
    _ => false,
  };

  static String searchable(String source) => _split(source).$1;

  factory DocumentLayout.read(
    String source, {
    void Function(int line, String blockId)? onCheckbox,
  }) {
    final (body, values, diagram) = _split(source);
    final blocks = parseBlocks(body, onCheckbox: onCheckbox);
    final positions = <String, Offset>{};
    final boards = <String>{};
    for (final (index, block) in blocks.where(_visible).indexed) {
      if (index >= values.length) break;
      final entry = values[index];
      if (block.type == BlockType.table &&
          entry is List &&
          entry.lastOrNull == 'board') {
        boards.add(block.id);
      }
      if (entry case [final num x, final num y, ...]) {
        positions[block.id] = Offset(x.toDouble(), y.toDouble());
      }
    }
    return DocumentLayout(blocks, positions, boards: boards, diagram: diagram);
  }

  String markdown({String? originalBody}) {
    final body = originalBody ?? serializeBlocks(blocks);
    final drawing = diagram.shapes.isNotEmpty || diagram.links.isNotEmpty;
    if (!drawing && positions.isEmpty && boards.isEmpty) return body;
    final points = <List<Object>?>[];
    for (final block in blocks.where(_visible)) {
      final point = positions[block.id];
      final board = block.type == BlockType.table && boards.contains(block.id);
      points.add(
        point == null && !board
            ? null
            : [
                if (point != null) ...[point.dx.round(), point.dy.round()],
                if (board) 'board',
              ],
      );
    }
    if (drawing) {
      final ids = blocks.where(_visible).map((b) => b.id).toList();
      final data = jsonEncode([
        points,
        ...DiagramCodec.encode(diagram, ids),
      ]).replaceAll('<', r'\u003c').replaceAll('>', r'\u003e');
      return '$body\n\n<!-- memento-layout:v2 $data -->';
    }
    if (points.every((p) => p == null)) return body;
    return '$body\n\n<!-- memento-layout:v1 ${jsonEncode(points)} -->';
  }
}

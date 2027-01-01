import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';

// Seek through a lazy list of variable-height blocks without building the full document.
class TaskLocator {
  TaskLocator(this.index);
  final int index;
  final _items = <int, BuildContext>{};
  bool _searching = true;
  void record(int i, BuildContext context) {
    if (_searching) _items[i] = context;
  }

  Future<bool> reveal(ScrollController controller) async {
    try {
      double low = 0;
      double? high;
      while (true) {
        await WidgetsBinding.instance.endOfFrame;
        if (!controller.hasClients) return false;
        _items.removeWhere((_, c) => !c.mounted);
        final target = _items[index];
        if (target != null && target.mounted) {
          await Scrollable.ensureVisible(
            target,
            alignment: .32,
            duration: motion(target, 240),
            curve: Curves.easeOutCubic,
          );
          return true;
        }
        if (_items.isEmpty) return false;
        final current = controller.offset;
        if (_items.keys.every((i) => i > index)) {
          high = current;
        } else {
          low = current;
        }
        final end = high ?? controller.position.maxScrollExtent;
        final next = (low + end) / 2;
        if ((next - current).abs() < .5) return false;
        controller.jumpTo(next);
      }
    } finally {
      _items.clear();
      _searching = false;
    }
  }
}

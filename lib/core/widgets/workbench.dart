import 'package:flutter/material.dart';

Duration motion(BuildContext context, [int ms = 200]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

class Tool extends StatelessWidget {
  const Tool(
    this.icon,
    this.label,
    this.action, {
    super.key,
    this.active = false,
    this.size = 32,
    this.iconSize = 18,
  });

  final IconData icon;
  final String label;
  final VoidCallback? action;
  final bool active;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      tooltip: label,
      onPressed: action,
      icon: Icon(icon, size: iconSize),
      style: IconButton.styleFrom(
        foregroundColor: active
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
        backgroundColor: active
            ? theme.colorScheme.primaryContainer
            : Colors.transparent,
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
      ),
    );
  }
}

class ViewSwitch extends StatelessWidget {
  const ViewSwitch({
    super.key,
    required this.options,
    required this.index,
    required this.onSelect,
    this.labels = true,
  });
  final List<(IconData, String)> options;
  final int index;
  final ValueChanged<int> onSelect;
  final bool labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = labels ? 112.0 : 38.0;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: .052),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: motion(context, 245),
            curve: Curves.easeOutCubic,
            left: index * width,
            top: 0,
            bottom: 0,
            child: Container(
              width: width,
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(7),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x16000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, option) in options.indexed)
                Tooltip(
                  message: option.$2,
                  child: Semantics(
                    button: true,
                    selected: index == i,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(7),
                        onTap: () => onSelect(i),
                        child: SizedBox(
                          width: width,
                          height: 30,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                option.$1,
                                size: 16,
                                color: index == i
                                    ? theme.colorScheme.onSurface
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              if (labels) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    option.$2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w500,
                                          color: index == i
                                              ? theme.colorScheme.onSurface
                                              : null,
                                        ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class Entrance extends StatelessWidget {
  const Entrance({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(context, 270),
      curve: Curves.easeOutCubic,
      builder: (_, progress, content) => Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset(0, 9 * (1 - progress)),
          child: content,
        ),
      ),
      child: child,
    );
  }
}

void revealMenuRow(
  BuildContext context,
  ScrollController scroll,
  int index,
  double extent,
) {
  if (!scroll.hasClients) return;
  final position = scroll.position;
  final top = index * extent;
  final bottom = top + extent - position.viewportDimension;
  final target = top < scroll.offset
      ? top
      : bottom > scroll.offset
      ? bottom
      : scroll.offset;
  final duration = motion(context, 125);
  if (duration == Duration.zero || target == scroll.offset) {
    scroll.jumpTo(target);
  } else {
    scroll.animateTo(target, duration: duration, curve: Curves.easeOutCubic);
  }
}

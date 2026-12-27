part of 'resident.dart';

const _settle = Cubic(.2, .8, .24, 1.06);

class _SpringPress extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const _SpringPress({required this.child, this.enabled = true});

  @override
  State<_SpringPress> createState() => _SpringPressState();
}

class _SpringPressState extends State<_SpringPress>
    with SingleTickerProviderStateMixin {
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);
  int? _pointer;

  void _release(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    if (reduced(context)) {
      _scale.value = 1;
      return;
    }
    _scale.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 430, damping: 25),
        _scale.value,
        1,
        0,
        tolerance: const Tolerance(distance: .0005, velocity: .01),
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (_pointer != null || !widget.enabled || reduced(context)) return;
      _pointer = event.pointer;
      _scale.animateTo(
        .965,
        duration: const Duration(milliseconds: 85),
        curve: Curves.easeOut,
      );
    },
    onPointerUp: _release,
    onPointerCancel: _release,
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}

class _RollingCount extends StatelessWidget {
  const _RollingCount(this.value);
  final int value;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$value',
    excludeSemantics: true,
    child: TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: value),
      duration: reduced(context)
          ? Duration.zero
          : const Duration(milliseconds: 440),
      curve: Curves.easeOutCubic,
      builder: (_, count, _) => Text(
        '$count',
        style: titleStyle.copyWith(
          fontSize: 22,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

class _CompletionMark extends StatelessWidget {
  const _CompletionMark();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: reduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 460),
    builder: (_, value, _) => CustomPaint(
      size: const Size.square(36),
      painter: _CompletionStroke(value),
    ),
  );
}

class _CompletionStroke extends CustomPainter {
  final double progress;
  const _CompletionStroke(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xff166534)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final circle = Path()
      ..addArc(
        Rect.fromCircle(center: size.center(Offset.zero), radius: 15),
        -math.pi / 2,
        2 * math.pi,
      );
    final check = Path()
      ..moveTo(11, 18)
      ..lineTo(16, 23)
      ..lineTo(25, 13);
    final ringProgress = Curves.easeOut.transform(
      (progress / .55).clamp(0.0, 1.0),
    );
    final checkProgress = Curves.easeOut.transform(
      ((progress - .48) / .52).clamp(0.0, 1.0),
    );
    for (final (path, drawn) in [
      (circle, ringProgress),
      (check, checkProgress),
    ]) {
      final metric = path.computeMetrics().single;
      canvas.drawPath(metric.extractPath(0, metric.length * drawn), paint);
    }
  }

  @override
  bool shouldRepaint(_CompletionStroke oldDelegate) =>
      progress != oldDelegate.progress;
}

class _ResidentNav extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onReport;
  const _ResidentNav({
    required this.selected,
    required this.onSelect,
    required this.onReport,
  });

  static const _pillRadius = BorderRadius.all(Radius.circular(24));
  static const _iconSize = 23.0;
  static const _labelGap = 6.0;
  static const _labelPadding = 15.0;
  static const _labelStyle = TextStyle(
    color: Colors.white,
    fontWeight: FontWeight.w700,
    fontSize: 13,
  );
  static const destinations = [
    (0, 'Home', Icons.home_outlined),
    (1, 'My reports', Icons.receipt_long_outlined),
    (3, 'Forum', Icons.forum_outlined),
  ];

  ({double width, double padding}) _pillSize(
    BuildContext context,
    String label,
    double railWidth,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style.merge(_labelStyle),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final contentWidth = _iconSize + _labelGap + painter.width.ceilToDouble();
    painter.dispose();

    final equalWidth = railWidth / destinations.length;
    final maxWidth = math.max(
      equalWidth,
      math.min(railWidth * .52, railWidth - 48 * (destinations.length - 1)),
    );
    final minWidth = math.min(maxWidth, math.max(110.0, equalWidth + 10));
    final width = (contentWidth + 2 * _labelPadding)
        .clamp(minWidth, maxWidth)
        .toDouble();
    final padding = ((width - contentWidth) / 2)
        .clamp(4.0, _labelPadding)
        .toDouble();
    return (width: width, padding: padding);
  }

  Widget _pill(
    String label,
    IconData icon,
    double progress,
    ({double width, double padding}) size,
  ) => Ink(
    decoration: BoxDecoration(
      color: Color.lerp(Colors.transparent, navy, progress),
      borderRadius: _pillRadius,
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: _iconSize + (size.width - _iconSize) * progress,
        minHeight: 48,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: size.padding * progress),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: _iconSize,
              color: Color.lerp(muted, Colors.white, progress),
            ),
            if (progress > 0) ...[
              SizedBox(width: _labelGap * progress),
              Flexible(
                child: ClipRect(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: progress,
                    heightFactor: 1,
                    child: Opacity(
                      opacity: progress,
                      child: ExcludeSemantics(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(label, maxLines: 1, style: _labelStyle),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _destination(BuildContext context, int index, double railWidth) {
    final (tab, label, icon) = destinations[index];
    final size = _pillSize(context, label, railWidth);
    final selectedFlex =
        1000 *
        (destinations.length - 1) *
        size.width /
        math.max(1.0, railWidth - size.width);
    final direction = index == 0
        ? -1.0
        : index == destinations.length - 1
        ? 1.0
        : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: tab == selected ? 1 : 0),
      duration: reduced(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeInOutCubic,
      builder: (context, progress, _) => Expanded(
        flex: math.max(1, (1000 + (selectedFlex - 1000) * progress).round()),
        child: Semantics(
          button: true,
          selected: tab == selected,
          label: label,
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: InkWell(
              borderRadius: _pillRadius,
              onTap: () => onSelect(tab),
              child: Align(
                alignment: AlignmentDirectional(
                  direction * (.18 + .82 * progress),
                  0,
                ),
                heightFactor: 1,
                child: _pill(label, icon, progress, size),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Material(
          shape: const StadiumBorder(side: BorderSide(color: line)),
          elevation: 1,
          shadowColor: const Color(0x15101f34),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  for (var i = 0; i < destinations.length; i++)
                    _destination(context, i, constraints.maxWidth),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      Material(
        color: navy,
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: 'Report',
          style: IconButton.styleFrom(fixedSize: const Size.square(60)),
          color: Colors.white,
          icon: const Icon(Icons.add_rounded, size: 28),
          onPressed: onReport,
        ),
      ),
    ],
  );
}

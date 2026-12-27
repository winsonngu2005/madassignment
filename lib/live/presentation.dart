part of 'resident.dart';

const ink = Color(0xff101932),
    muted = Color(0xff52617a),
    line = Color(0xffdce5ee),
    tint = Color(0xffe8f1fa),
    danger = Color(0xffdc2626);
const sweepColors = [Color(0xff769dff), Color(0xffac8aff), Color(0xffffafcc)];
const titleStyle = TextStyle(
  fontFamily: 'Roboto',
  fontSize: 19,
  fontWeight: FontWeight.w700,
  letterSpacing: -.35,
  color: ink,
);
const secondary = TextStyle(
  fontFamily: 'Roboto',
  color: muted,
  fontSize: 14,
  height: 1.45,
);
const cardShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(20)),
  side: BorderSide(color: line),
);
const sky = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(0, -.24),
    radius: 1.15,
    colors: [Color(0xff3c3683), Color(0xff171d48), navy],
  ),
);
bool reduced(BuildContext context) => MediaQuery.disableAnimationsOf(context);

const _dismissibleTitlePadding = EdgeInsetsDirectional.fromSTEB(24, 12, 12, 0);

Widget _dismissibleTitle(
  BuildContext context,
  String title, {
  bool busy = false,
}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 11),
        child: Text(title),
      ),
    ),
    IconButton(
      tooltip: 'Close dialog',
      onPressed: busy ? null : () => Navigator.pop(context),
      icon: const Icon(Icons.close),
    ),
  ],
);

ThemeData residentTheme() {
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
  );
  OutlineInputBorder edge(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  final base = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: blue,
      primary: blue,
      surface: Colors.white,
      onSurface: ink,
      onSurfaceVariant: muted,
      error: danger,
      secondaryContainer: tint,
      onSecondaryContainer: blue,
      surfaceTint: Colors.transparent,
      outlineVariant: line,
    ),
    scaffoldBackgroundColor: canvas,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: navy,
      centerTitle: false,
      scrolledUnderElevation: 0,
      titleSpacing: 6,
      titleTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 20,
        fontWeight: FontWeight.bold,
        letterSpacing: -.35,
        color: navy,
      ),
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      color: Colors.white,
      shape: cardShape,
      margin: EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: cardShape,
      insetPadding: EdgeInsets.all(16),
      titleTextStyle: titleStyle,
      contentTextStyle: secondary,
      actionsPadding: EdgeInsets.fromLTRB(16, 4, 16, 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 65,
      backgroundColor: Colors.white,
      elevation: 0,
      indicatorColor: navy,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected) ? navy : muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? Colors.white : muted,
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(color: line, space: 24),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: shape,
        side: const BorderSide(color: Color(0xffc4d0ea)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      secondaryLabelStyle: const TextStyle(
        fontFamily: 'Roboto',
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
      selectedColor: blue,
      backgroundColor: Colors.white,
      checkmarkColor: Colors.white,
      shape: shape,
      side: WidgetStateBorderSide.resolveWith(
        (s) =>
            BorderSide(color: s.contains(WidgetState.selected) ? blue : line),
      ),
      labelStyle: const TextStyle(
        fontFamily: 'Roboto',
        color: muted,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: edge(muted),
      enabledBorder: edge(const Color(0xff8998b1)),
      focusedBorder: edge(blue, 2),
      errorBorder: edge(danger),
      prefixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      floatingLabelStyle: const TextStyle(
        color: blue,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

Widget panel(List<Widget> children, {Color color = Colors.white}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: color == navy ? navy : line),
    boxShadow: const [
      BoxShadow(color: Color(0x060e1732), blurRadius: 12, offset: Offset(0, 4)),
    ],
  ),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);
Widget symbol(IconData icon, {Color color = blue, Color background = tint}) =>
    Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 22),
    );
Widget infoLine(IconData icon, String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Row(
    children: [
      Icon(icon, size: 18, color: muted),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: secondary)),
    ],
  ),
);
Widget emptyView(IconData icon, String text, {Widget? action}) => panel([
  Center(child: symbol(icon)),
  const SizedBox(height: 10),
  Text(text, textAlign: TextAlign.center, style: secondary),
  ?action,
]);
Widget problem(String text, {VoidCallback? retry}) => Semantics(
  liveRegion: true,
  child: Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xffffeeee),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      children: [
        Row(
          children: [
            const Icon(Icons.error_outline, color: danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(color: Color(0xff991b1b)),
              ),
            ),
          ],
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  ),
);
String capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
Widget statusTag(Data t) {
  final (bg, fg, icon) = switch (status(t)) {
    'accepted' => (0xffdbeafe, 0xff1d4ed8, Icons.person_add_alt_1),
    'in progress' => (0xffede9fe, 0xff6d28d9, Icons.build_outlined),
    'completed' => (0xffdcfce7, 0xff166534, Icons.check_circle_outline),
    'cancelled' => (0xfff1f5f9, 0xff475569, Icons.remove_circle_outline),
    'rejected' => (0xfffee2e2, 0xff991b1b, Icons.cancel_outlined),
    _ => (0xfffef3c7, 0xff92400e, Icons.schedule),
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: Color(bg),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Color(fg), size: 15),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            capital(status(t)),
            style: TextStyle(
              color: Color(fg),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

const actionText = TextStyle(
  fontFamily: 'Roboto',
  fontSize: 17,
  fontWeight: FontWeight.w600,
);
final largeAction = FilledButton.styleFrom(
  minimumSize: const Size(72, 58),
  textStyle: actionText,
  iconSize: 24,
);
final forumAction = TextButton.styleFrom(
  minimumSize: const Size(52, 48),
  padding: const EdgeInsets.symmetric(horizontal: 10),
  iconSize: 22,
  foregroundColor: ink,
);

Widget mark(double size) => ClipOval(
  child: Image.asset(
    brand,
    width: size,
    height: size,
    fit: BoxFit.cover,
    excludeFromSemantics: true,
  ),
);

Future<T> foreground<T>(BuildContext context, Future<T> work) async {
  if (reduced(context)) return work;
  final result = await Future.wait<dynamic>([
    work,
    Future<void>.delayed(const Duration(milliseconds: 1050)),
  ], eagerError: true);
  return result.first as T;
}

class Arrival extends StatelessWidget {
  final Widget child;
  const Arrival({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    if (reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1080),
      child: child,
      builder: (context, t, body) {
        final v = Curves.easeOutCubic.transform((t * 2).clamp(0, 1));
        return Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(
              offset: Offset(0, 22 * (1 - v)),
              child: Opacity(opacity: .25 + .75 * v, child: body),
            ),
            IgnorePointer(
              child: Align(
                alignment: Alignment.topLeft,
                child: FractionallySizedBox(
                  widthFactor: Curves.easeOut.transform(t),
                  child: Opacity(
                    opacity: ((1 - t) * 4).clamp(0, 1),
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [blue, Color(0xff925cff), Color(0xff29d5ff)],
                        ),
                      ),
                      child: SizedBox(height: 4),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class BrandLoader extends StatefulWidget {
  final String label;
  final bool full;
  const BrandLoader(this.label, {super.key, this.full = false});
  @override
  State<BrandLoader> createState() => _BrandLoader();
}

class _BrandLoader extends State<BrandLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1650),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduced(context)) {
      spin.stop();
      spin.value = .65;
    } else if (!spin.isAnimating) {
      spin.repeat();
    }
  }

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final full = widget.full;
    final size = full ? 106.0 : 52.0;
    return Semantics(
      liveRegion: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: full
              ? sky
              : const BoxDecoration(color: Color(0x990e1732)),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: full
                    ? null
                    : BoxDecoration(
                        color: navy,
                        borderRadius: BorderRadius.circular(20),
                      ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: spin,
                      child: mark(size),
                      builder: (context, child) {
                        final t = spin.value;
                        return Transform.scale(
                          scale: reduced(context)
                              ? 1
                              : 1 + .055 * math.sin(math.pi * 2 * t),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              for (final outer in [true, false])
                                Transform.rotate(
                                  angle: (outer ? -1 : 1) * t * 2 * math.pi,
                                  child: Container(
                                    width: size + (outer ? 32 : 16),
                                    height: size + (outer ? 32 : 16),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0x30ffffff),
                                      ),
                                      gradient: SweepGradient(
                                        colors: [
                                          Colors.transparent,
                                          outer
                                              ? const Color(0xff77efff)
                                              : sweepColors.last,
                                          Colors.transparent,
                                          sweepColors[1],
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                    child: Container(
                                      margin: EdgeInsets.all(outer ? 1 : 2),
                                      decoration: BoxDecoration(
                                        color: full
                                            ? const Color(0xff292962)
                                            : navy,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                                ),
                              child!,
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                    Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: full ? 25 : 16,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (!reduced(context))
                      SizedBox(
                        width: full ? 190 : 120,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: const LinearProgressIndicator(
                            backgroundColor: Colors.white12,
                            color: Color(0xffacbfff),
                            minHeight: 4,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget working(String? label, Widget child, {bool full = false}) => PopScope(
  canPop: label == null,
  child: Stack(
    fit: StackFit.expand,
    children: [
      AbsorbPointer(
        absorbing: label != null,
        child: ExcludeSemantics(excluding: label != null, child: child),
      ),
      if (label != null)
        Positioned.fill(
          child: BlockSemantics(
            child: Material(
              type: MaterialType.transparency,
              child: BrandLoader(label, full: full),
            ),
          ),
        ),
    ],
  ),
);

void message(BuildContext context, Object value, {bool warning = false}) {
  final bad = warning || value is Exception;
  final accent = bad ? const Color(0xffffb5bc) : const Color(0xff68e3b4);
  const duration = Duration(seconds: 4);
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        elevation: 0,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(14),
        backgroundColor: bad
            ? const Color(0xff8d1e34)
            : const Color(0xff101c37),
        duration: duration,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        padding: EdgeInsets.zero,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Icon(
                    bad ? Icons.error_outline : Icons.check_circle_outline,
                    color: accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      value.toString(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!reduced(context))
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 1, end: 0),
                duration: duration,
                builder: (_, v, _) => LinearProgressIndicator(
                  value: v,
                  color: accent,
                  backgroundColor: Colors.transparent,
                  minHeight: 3,
                ),
              ),
          ],
        ),
      ),
    );
}

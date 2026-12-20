import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The mark on the underlying home screen.
final welcomeLogoTarget = GlobalKey();

const _directory = 'assets/welcome';
const _mark = 'assets/archive/alpha.png';
const _slogan = 'Đánh thức những ký ức.';

class WelcomeCredits extends StatefulWidget {
  const WelcomeCredits({super.key});
  @override
  State<WelcomeCredits> createState() => _WelcomeCreditsState();
}

class _WelcomeCreditsState extends State<WelcomeCredits> {
  late final _sources = rootBundle.loadString('$_directory/sources.txt');
  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text(
      'Nguồn ảnh màn chào (25)',
      style: TextStyle(fontSize: 14),
    ),
    children: [
      FutureBuilder<String>(
        future: _sources,
        builder: (context, snapshot) => SelectableText(
          snapshot.data ??
              (snapshot.hasError ? 'Không đọc được danh mục.' : 'Đang mở…'),
          style: const TextStyle(fontSize: 12, height: 1.5),
        ),
      ),
    ],
  );
}

/// Full-bleed first opening. No photo permissions.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.onStart});
  final VoidCallback onStart;
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with TickerProviderStateMixin {
  late final _ink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2160),
  );
  late final _exit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 670),
  );
  final _origin = GlobalKey();
  bool? _reduced;
  bool _paused = false, _leaving = false;
  Rect? _from, _to;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduced == reduce) return;
    _reduced = reduce;
    _paused = reduce;
    if (reduce) {
      _ink.value = 1;
    } else if (!_ink.isCompleted) {
      _ink.forward();
    }
  }

  void _toggle() {
    setState(() => _paused = !_paused);
    if (_paused) _ink.value = 1;
  }

  Rect? _bounds(GlobalKey key) {
    final root = context.findRenderObject();
    final obj = key.currentContext?.findRenderObject();
    if (root is! RenderBox ||
        obj is! RenderBox ||
        !obj.attached ||
        !obj.hasSize) {
      return null;
    }
    final rect = root.globalToLocal(obj.localToGlobal(Offset.zero)) & obj.size;
    return (Offset.zero & root.size).contains(rect.center) ? rect : null;
  }

  Future<void> _start() async {
    if (_leaving) return;
    _leaving = true;
    if (!_paused && _reduced != true) {
      _from = _bounds(_origin);
      _to = _bounds(welcomeLogoTarget);
      setState(() => _paused = true);
      try {
        await _exit.forward().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (mounted) widget.onStart();
  }

  @override
  void dispose() {
    _ink.dispose();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth, h = box.maxHeight;
            final wide = w > h * .8;
            final bottom =
                safe.bottom + (wide ? h * .05 : (h * .054).clamp(25.0, 58.0));
            final buttonWidth = wide
                ? math.min(320.0, w * .65)
                : math.min(w * .86, 440.0);
            final flying = _from != null && _to != null;
            return AbsorbPointer(
              absorbing: _leaving,
              child: AnimatedBuilder(
                animation: _exit,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _ArchiveWall(paused: _paused),
                    IgnorePointer(
                      child: Align(
                        alignment: Alignment(0, wide ? -.16 : -.08),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: h * .53,
                            maxWidth: w * .96,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _Wordmark(
                              clock: _ink,
                              w: w,
                              h: h,
                              wide: wide,
                              logo: _origin,
                              hide: flying,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: bottom,
                      left: (w - buttonWidth) / 2,
                      width: buttonWidth,
                      child: AnimatedBuilder(
                        animation: _ink,
                        builder: (context, child) {
                          final t = Curves.easeOut.transform(
                            (_ink.value * 3.6).clamp(0.0, 1.0),
                          );
                          return Opacity(
                            opacity: .6 + .4 * t,
                            child: Transform.translate(
                              offset: Offset(0, 5 * (1 - t)),
                              child: child,
                            ),
                          );
                        },
                        child: FilledButton(
                          key: const Key('welcome-start'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xfff0d8b0),
                            foregroundColor: const Color(0xff221a12),
                            minimumSize: Size(
                              0,
                              wide ? 46 : (h * .067).clamp(49.0, 59.0),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: _start,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  'Bắt đầu',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              SizedBox(width: 12),
                              Icon(Icons.arrow_forward, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: safe.top + 12,
                      right: safe.right + 12,
                      child: IconButton(
                        key: const Key('welcome-motion'),
                        tooltip: _paused
                            ? 'Tiếp tục chuyển động'
                            : 'Tạm dừng chuyển động',
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0x9914100c),
                          foregroundColor: const Color(0xfffff3df),
                          side: const BorderSide(color: Color(0x46fffae3)),
                          fixedSize: const Size.square(41),
                        ),
                        onPressed: _toggle,
                        icon: Icon(
                          _paused
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                          size: 19,
                        ),
                      ),
                    ),
                  ],
                ),
                builder: (context, child) {
                  final t = _exit.value;
                  final position = const Cubic(.26, .75, .16, 1).transform(t);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: 1 - Curves.easeInOut.transform(t),
                        child: child,
                      ),
                      if (flying)
                        Positioned.fromRect(
                          rect: Rect.lerp(_from, _to, position)!,
                          child: Image.asset(
                            _mark,
                            color: Color.lerp(
                              const Color(0xffe9cda0),
                              Theme.of(context).colorScheme.primary,
                              position,
                            ),
                            excludeFromSemantics: true,
                          ),
                        ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark({
    required this.clock,
    required this.w,
    required this.h,
    required this.wide,
    required this.logo,
    required this.hide,
  });
  final Animation<double> clock;
  final double w, h;
  final bool wide, hide;
  final GlobalKey logo;

  @override
  Widget build(BuildContext context) {
    final size = wide
        ? math.min(.12 * w, .14 * h)
        : (.15 * w).clamp(49.0, 69.0);
    final title = wide ? math.min(.10 * w, .13 * h) : math.min(80.0, .1215 * w);
    final italic = wide
        ? math.min(.047 * w, .056 * h)
        : (.049 * w).clamp(17.0, 24.0);
    final gap = wide ? 6.0 : (h * .016).clamp(10.0, 17.0);
    return Semantics(
      header: true,
      label: 'Aeternia. $_slogan',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: clock,
        builder: (context, child) {
          final ms = 2160 * clock.value;
          double at(double start, double duration) => const Cubic(
            .16,
            .69,
            .23,
            .97,
          ).transform(((ms - start) / duration).clamp(0.0, 1.0));
          Widget line(bool left) => Container(
            width: (w * .11).clamp(30.0, 55.0) * at(230, 1100),
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: left ? Alignment.centerLeft : Alignment.centerRight,
                end: left ? Alignment.centerRight : Alignment.centerLeft,
                colors: const [Color(0x00f1d8a8), Color(0x89f1d8a8)],
              ),
            ),
          );
          Widget printText(String word, int index, bool motto) {
            final t = at(
              (motto ? 880.0 : 210.0) + index * (motto ? 95 : 75),
              motto ? 860 : 1120,
            );
            return Transform.translate(
              offset: Offset(0, (1 - t) * (motto ? .44 * italic : .19 * title)),
              child: Text(
                word,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: motto ? 'ArchiveItalic' : 'ArchiveRoman',
                  fontWeight: motto ? FontWeight.normal : FontWeight.bold,
                  fontStyle: motto ? FontStyle.italic : FontStyle.normal,
                  fontSize: motto ? italic : title,
                  height: motto ? 1.45 : 1.07,
                  color: Color.lerp(
                    const Color(0x00c5a47e),
                    motto ? const Color(0xfff2e3ca) : const Color(0xfffff5e4),
                    t,
                  ),
                  shadows: [
                    Shadow(
                      color: Color.fromRGBO(0, 0, 0, t * .42),
                      blurRadius: 14,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            );
          }

          final a = at(0, 1120);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  line(true),
                  const SizedBox(width: 17),
                  Opacity(
                    opacity: hide ? 0 : a,
                    child: Transform.scale(
                      scale: .82 + .18 * a,
                      child: Image.asset(
                        _mark,
                        key: logo,
                        width: size,
                        height: size,
                        color: const Color(0xffe9cda0),
                      ),
                    ),
                  ),
                  const SizedBox(width: 17),
                  line(false),
                ],
              ),
              SizedBox(height: gap),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: title * (.069 + .09 * (1 - at(0, 1750))),
                children: [
                  for (final (i, ch) in 'AETERNIA'.split('').indexed)
                    printText(ch, i, false),
                ],
              ),
              SizedBox(height: gap),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: italic * .25,
                children: [
                  for (final (i, word) in _slogan.split(' ').indexed)
                    printText(word, i, true),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ArchiveWall extends StatefulWidget {
  const _ArchiveWall({required this.paused});
  final bool paused;
  @override
  State<_ArchiveWall> createState() => _ArchiveWallState();
}

class _ArchiveWallState extends State<_ArchiveWall>
    with TickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(days: 1),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  final _images = <int, ui.Image>{};
  final _stops = List.filled(5, 0.0);
  List<String> _titles = [];
  _Frame? _focus;
  double _started = 0;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    if (!widget.paused) _clock.repeat();
    _load();
  }

  // Decode in view order, limit texture size, and release the complete wall on exit.
  Future<void> _load() async {
    try {
      final text = await rootBundle.loadString('$_directory/sources.txt');
      _titles = text
          .replaceAll('\r', '')
          .trim()
          .split('\n\n')
          .map(
            (block) =>
                block.split('\n').first.split('. ').last.split(' · ').first,
          )
          .toList();
    } catch (_) {
      /* Captions are optional if an asset is damaged. */
    }
    for (final i in {
      11,
      21,
      4,
      10,
      18,
      12,
      1,
      9,
      0,
      23,
      3,
      20,
      16,
      7,
      6,
      24,
      15,
      2,
      22,
      13,
      5,
      19,
      8,
      14,
      17,
    }) {
      if (!mounted) return;
      try {
        final bytes = await rootBundle.load(
          '$_directory/${i.toString().padLeft(2, '0')}.webp',
        );
        if (!mounted) return;
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          targetWidth: 360,
          allowUpscaling: false,
        );
        try {
          final image = (await codec.getNextFrame()).image;
          if (!mounted) {
            image.dispose();
            return;
          }
          setState(() => _images[i] = image);
        } finally {
          codec.dispose();
        }
      } catch (_) {
        /* A missing plate should not block the Start button. */
      }
    }
  }

  void _clear() {
    _timeout?.cancel();
    if (_focus == null) return;
    _stops[_focus!.col] += _clock.value * 86400 - _started;
    _focus = null;
  }

  @override
  void didUpdateWidget(covariant _ArchiveWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.paused == oldWidget.paused) return;
    if (widget.paused) {
      _clear();
      _clock.stop();
      _lift.stop();
    } else {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _clock.dispose();
    _lift.dispose();
    for (final image in _images.values) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wall = _WallPaint(
      _clock,
      _lift,
      _stops,
      _images,
      _titles,
      _focus,
      _started,
    );
    return RepaintBoundary(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (widget.paused) return;
          final size = context.size!;
          final m = wall.view(size);
          for (final frame in wall.frames(size)) {
            if (!(Path()..addRect(frame.rect))
                .transform(m.storage)
                .contains(event.localPosition)) {
              continue;
            }
            setState(() {
              _clear();
              _focus = frame;
              _started = _clock.value * 86400;
            });
            _lift.forward(from: 0);
            _timeout = Timer(const Duration(milliseconds: 2100), () async {
              try {
                await _lift.reverse().orCancel;
              } on TickerCanceled {
                return;
              }
              if (mounted) setState(_clear);
            });
            break;
          }
        },
        child: CustomPaint(painter: wall, willChange: !widget.paused),
      ),
    );
  }
}

typedef _Frame = ({int col, int id, Rect rect});

/// Five reels wrap independently. Only frames near the viewport are painted.
class _WallPaint extends CustomPainter {
  _WallPaint(
    this.clock,
    this.lift,
    this.stops,
    this.images,
    this.titles,
    this.focus,
    this.started,
  ) : super(repaint: Listenable.merge([clock, lift]));
  final Animation<double> clock, lift;
  final List<double> stops;
  final Map<int, ui.Image> images;
  final List<String> titles;
  final _Frame? focus;
  final double started;
  static const columns = [
    [13, 21, 3, 9, 18, 11, 2, 16],
    [2, 22, 13, 5, 19, 8, 14, 17],
    [4, 10, 18, 0, 9, 23, 3, 20, 11],
    [12, 16, 7, 1, 21, 6, 24, 15],
    [0, 8, 12, 22, 7, 10, 20, 4],
  ];
  static const cycles = [74, 57, 68, 49, 77],
      phases = [.15, .52, .165, .39, .73];
  Matrix4 view(Size size) => Matrix4.identity()
    ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
    ..multiply(
      Matrix4.identity()
        ..setEntry(3, 2, -1 / math.max(1040, size.longestSide * 1.2)),
    )
    ..rotateX(.227)
    ..rotateY(-.2094)
    ..rotateZ(-.1222);

  Iterable<_Frame> frames(Size size) sync* {
    final w = size.width, h = size.height, wide = w > h * .8;
    final gap = (w * .0255).clamp(8.0, 13.0);
    final width = wide
        ? math.max(135.0, w * .26)
        : (w * .41).clamp(140.0, 193.0);
    final height = wide ? width * .67 : math.max(width * .71, h * .137);
    final step = height + gap;
    final span = .72 * h + .18 * w;
    for (var i = 0; i < 5; i++) {
      final x = (i - 2) * (width + gap) - width / 2;
      if (x > w * .69 + h * .12 || x + width < -w * .69 - h * .12) continue;
      final col = columns[i];
      final t = ((focus?.col == i ? started : clock.value * 86400) - stops[i]);
      final pos =
          (.5 + (i.isOdd ? 1 : -1) * (phases[i] + t / cycles[i])) * col.length;
      for (var j = (pos - span / step).floor(); j <= pos + span / step; j++) {
        yield (
          col: i,
          id: col[j % col.length],
          rect: Rect.fromLTWH(x, (j - pos) * step, width, height),
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawColor(const Color(0xff15120f), BlendMode.srcOver);
    canvas.save();
    canvas.transform(view(size).storage);
    for (final frame in frames(size)) {
      if (frame.col != focus?.col ||
          frame.id != focus?.id ||
          (frame.rect.top - focus!.rect.top).abs() > frame.rect.height * .5) {
        _plate(canvas, frame, 0);
      }
    }
    if (focus != null) {
      _plate(canvas, focus!, Curves.easeOut.transform(lift.value));
    }
    canvas.restore();
    const shade = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0x730c0906),
        Color(0x1f100e0b),
        Color(0x36110e0b),
        Color(0xb8100e0c),
        Color(0xdd0f0d0c),
        Color(0xcc0f0d0c),
        Color(0x54100d0b),
        Color(0x33140f0c),
        Color(0xbb110f0d),
        Color(0xfb100e0c),
      ],
      stops: [0, .13, .24, .37, .47, .55, .68, .75, .91, 1],
    );
    const vignette = RadialGradient(
      center: Alignment(0, -.06),
      radius: .61,
      colors: [Color(0xd016110c), Color(0x0016110c)],
    );
    const wide = RadialGradient(
      center: Alignment(0, -.14),
      radius: .85,
      colors: [Color(0xeb0d0b09), Color(0xb00e0c0b), Color(0x2515110c)],
    );
    const floor = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: [Color(0xd916120e), Color(0x0016120e)],
      stops: [0, .42],
    );
    for (final g in size.aspectRatio > .8 ? [wide, floor] : [vignette, shade]) {
      canvas.drawRect(bounds, Paint()..shader = g.createShader(bounds));
    }
    canvas.restore();
  }

  void _plate(Canvas canvas, _Frame f, double amount) {
    final rect = f.rect;
    final center = rect.center;
    canvas.save();
    if (amount > 0) {
      canvas.translate(center.dx, center.dy);
      canvas.scale(1 + .11 * amount);
      canvas.rotate(.035 * amount);
      canvas.translate(-center.dx, -center.dy);
    }
    final box = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    canvas.clipRRect(box, doAntiAlias: true);
    final image = images[f.id];
    if (image == null) {
      canvas.drawRect(rect, Paint()..color = const Color(0xff302a25));
    } else {
      final align = Alignment(
        0,
        const <int, double>{5: -.44, 10: -.24, 12: -.5, 21: .04}[f.id] ?? -.02,
      );
      final source = Size(image.width.toDouble(), image.height.toDouble());
      final fit = applyBoxFit(BoxFit.cover, source, rect.size);
      final src = align.inscribe(fit.source, Offset.zero & source);
      canvas.drawImageRect(
        image,
        src,
        rect,
        Paint()
          ..filterQuality = FilterQuality.low
          ..colorFilter = const ColorFilter.matrix([
            .72,
            .34,
            .08,
            0,
            -6,
            .15,
            .79,
            .08,
            0,
            -6,
            .13,
            .29,
            .53,
            0,
            -6,
            0,
            0,
            0,
            .92,
            0,
          ]),
      );
    }
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x36f7e2c5),
    );
    if (amount > 0 && f.id < titles.length) {
      final tp = TextPainter(
        text: TextSpan(
          text: titles[f.id],
          style: TextStyle(
            color: Color.fromRGBO(255, 247, 232, amount),
            fontFamily: 'Inter',
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: rect.width - 16);
      final shadow = Rect.fromLTRB(
        rect.left,
        rect.bottom - tp.height - 26,
        rect.right,
        rect.bottom,
      );
      canvas.drawRect(
        shadow,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0x000c0804),
              Color.fromRGBO(12, 8, 4, .78 * amount),
            ],
          ).createShader(shadow),
      );
      tp.paint(canvas, Offset(rect.left + 8, rect.bottom - tp.height - 7));
      tp.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WallPaint oldDelegate) => true;
}

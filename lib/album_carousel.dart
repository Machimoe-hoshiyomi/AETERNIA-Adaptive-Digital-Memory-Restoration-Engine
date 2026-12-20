import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The same continuous index drives the album cylinder and the photo strip.
/// Give this widget a bounded width and height. Changing [index] from outside
/// (for example via the dots) takes the shortest path around the cylinder.
class AlbumCarousel extends StatefulWidget {
  const AlbumCarousel({
    super.key,
    required this.albums,
    required this.count,
    required this.index,
    required this.image,
    required this.onChanged,
    required this.onTap,
    this.title,
    this.icon,
  }) : assert(count > 0 && index >= 0 && index < count);

  final bool albums;
  final int count, index;
  final ImageProvider<Object>? Function(int) image;
  final String Function(int)? title;
  final IconData Function(int)? icon;
  final ValueChanged<int> onChanged, onTap;

  @override
  State<AlbumCarousel> createState() => _AlbumCarouselState();
}

class _AlbumCarouselState extends State<AlbumCarousel>
    with SingleTickerProviderStateMixin {
  final _frames = <int, _Frame>{};
  final _hits = <(Path, int)>[];
  late final _clock = AnimationController(vsync: this)..addListener(_tick);
  late double _position = widget.index.toDouble();
  late int _target = widget.index;
  double _from = 0, _velocity = 0, _speed = 0;
  double _entrance = 0;
  bool _entering = false, _reduced = false, _drag = false;
  DateTime? _wheelTime;
  int get _active => _position.round() % widget.count;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_frames.isEmpty) _reset();
    if (_reduced && _entering) {
      _clock.stop();
      _entering = false;
      _entrance = 0;
    }
    _load();
  }

  void _reset() {
    _clock.stop();
    _drag = false;
    _speed = 0;
    _target = widget.index;
    _position = _target.toDouble();
    _entering = !_reduced && widget.count > 1;
    _entrance = _entering ? 1 : 0;
    if (_entering) {
      _clock.duration = Duration(milliseconds: widget.albums ? 640 : 480);
      _clock.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(AlbumCarousel old) {
    super.didUpdateWidget(old);
    if (old.albums != widget.albums || old.count != widget.count) {
      _reset();
    } else if (old.index != widget.index && widget.index != _active) {
      _drag = false;
      final n = widget.count;
      final change = (widget.index - _active + n ~/ 2) % n - n ~/ 2;
      _snap(_position.round() + change);
    }
    _load();
  }

  // Keep at most seven album covers or three photos alive. Do not hold
  // references to every decoded picture in a large personal collection.
  void _load() {
    final d = widget.albums ? 3 : 1;
    final needed = {for (int k = -d; k <= d; k++) (_active + k) % widget.count};
    for (final key in _frames.keys.toList()) {
      if (!needed.contains(key)) _frames.remove(key)!.dispose();
    }
    final config = createLocalImageConfiguration(context);
    for (final i in needed) {
      final spec = (
        widget.image(i),
        widget.albums ? (widget.title?.call(i) ?? '') : null,
        widget.icon?.call(i),
      );
      if (_frames[i]?.spec == spec) continue;
      _frames.remove(i)?.dispose();
      _frames[i] = _Frame(spec, config, () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    for (final frame in _frames.values) {
      frame.dispose();
    }
    super.dispose();
  }

  void _move(double position, double speed) {
    final was = _active;
    _position = position;
    _speed = speed;
    if (was != _active) {
      _load();
    }
    // External jumps already set the parent index. If a gesture interrupts
    // one, align the selection when the replacement motion settles.
    final moved =
        was != _active && (_drag || widget.index != _target % widget.count);
    if (moved || (!_drag && position == _target && widget.index != _active)) {
      widget.onChanged(_active);
    }
    setState(() {});
  }

  void _tick() {
    final t = _clock.value;
    if (_entering) {
      setState(() => _entrance = math.pow(1 - t, 4).toDouble());
      if (t == 1) _entering = false;
      return;
    }
    // Closed form of a critically damped spring, stable across frame rates.
    final s = t * .52, k = widget.albums ? 16.0 : 18.0, delta = _from - _target;
    final b = (_velocity + k * delta) * s, decay = math.exp(-k * s);
    _move(
      t == 1 ? _target.toDouble() : _target + (delta + b) * decay,
      t == 1 ? 0 : (_velocity - k * b) * decay,
    );
  }

  void _snap(int target, [double velocity = 0]) {
    _entering = false;
    _entrance = 0;
    _target = target;
    _from = _position;
    _velocity = velocity;
    if (_reduced || (_from == target && velocity == 0)) {
      _clock.stop();
      _move(target.toDouble(), 0);
      return;
    }
    _clock.duration = const Duration(milliseconds: 520);
    _clock.forward(from: 0);
  }

  void _tap(TapUpDetails details) {
    for (final (shape, slot) in _hits.reversed) {
      if (!shape.contains(details.localPosition)) continue;
      if (slot % widget.count == _active) {
        _snap(_position.round());
        widget.onTap(_active);
      } else {
        _snap(slot);
      }
      return;
    }
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || _drag || widget.count == 1) return;
    final d = event.scrollDelta;
    final delta = d.dx.abs() > d.dy.abs() ? d.dx : d.dy;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final now = DateTime.now();
      if (_wheelTime != null &&
          now.difference(_wheelTime!).inMilliseconds < 220) {
        return;
      }
      _wheelTime = now;
      _snap(_target + delta.sign.toInt());
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.count > 1;
    final label =
        widget.title?.call(_active) ?? (widget.albums ? 'Bộ sưu tập' : 'Ảnh');
    return Semantics(
      label: label,
      value: '${_active + 1} / ${widget.count}',
      increasedValue: enabled
          ? '${(_active + 1) % widget.count + 1} / ${widget.count}'
          : null,
      decreasedValue: enabled
          ? '${(_active - 1) % widget.count + 1} / ${widget.count}'
          : null,
      button: true,
      onTap: () => widget.onTap(_active),
      onIncrease: enabled ? () => _snap(_target + 1) : null,
      onDecrease: enabled ? () => _snap(_target - 1) : null,
      child: LayoutBuilder(
        builder: (context, c) {
          final size = c.biggest;
          final length = widget.albums ? _radius(size) * .955 : _travel(size);
          if (length <= 0 || size.isEmpty) return const SizedBox.shrink();
          return Listener(
            onPointerSignal: _wheel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: _tap,
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: !enabled
                  ? null
                  : (_) {
                      _clock.stop();
                      _entering = false;
                      _entrance = 0;
                      _drag = true;
                      _from = _position;
                    },
              onHorizontalDragUpdate: !enabled
                  ? null
                  : (d) {
                      _move(
                        _position - d.delta.dx / length,
                        (-d.delta.dx * 60 / length).clamp(-5.0, 5.0),
                      );
                    },
              onHorizontalDragEnd: !enabled
                  ? null
                  : (d) {
                      _drag = false;
                      final v = _reduced
                          ? 0.0
                          : (-(d.primaryVelocity ?? 0) / length).clamp(
                              -6.0,
                              6.0,
                            );
                      var goal = (_position + v * .117).round();
                      final shift = _position - _from;
                      if (goal == _from.round() &&
                          shift.abs() * length > math.min(48, length * .23)) {
                        goal += shift.sign.toInt();
                      }
                      _snap(goal, v);
                    },
              onHorizontalDragCancel: !enabled
                  ? null
                  : () {
                      if (!_drag) return;
                      _drag = false;
                      _snap(_position.round());
                    },
              child: RepaintBoundary(
                child: CustomPaint(
                  size: size,
                  painter: _Projection(
                    widget.albums,
                    widget.count,
                    _position,
                    _speed,
                    _entrance,
                    _frames,
                    _hits,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

typedef _Spec = (ImageProvider<Object>?, String?, IconData?);

class _Frame {
  _Frame(this.spec, ImageConfiguration config, VoidCallback changed) {
    final provider = spec.$1;
    if (provider == null) return;
    _stream = provider.resolve(config);
    _listener = ImageStreamListener(
      (info, sync) {
        _source?.dispose();
        _source = info;
        _cover?.dispose();
        _cover = null;
        if (!sync) changed();
      },
      onError: (Object error, StackTrace? stack) {
        /* Keep the labelled placeholder. */
      },
    );
    _stream!.addListener(_listener);
  }
  final _Spec spec;
  ImageStream? _stream;
  late final ImageStreamListener _listener;
  ImageInfo? _source;
  ui.Image? _cover;

  ui.Image? get image => _source?.image;
  ui.Image get cover => _cover ??= _labelledCover();

  // Bake the gradient, title and symbol just once, so they curve with the
  // photograph on every frame without repeating text layout while swiping.
  ui.Image _labelledCover() {
    const w = 432.0, h = 540.0, rect = Rect.fromLTWH(0, 0, w, h);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(const Color(0xff332d27), BlendMode.src);
    if (image != null) {
      paintImage(
        canvas: canvas,
        rect: rect,
        image: image!,
        fit: BoxFit.cover,
        alignment: const Alignment(0, -.34),
      );
    } else {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff594838), Color(0xff2a2520)],
          ).createShader(rect),
      );
    }
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment(0, -.28),
          end: Alignment.bottomCenter,
          colors: [Color(0x00100a06), Color(0x48100a06), Color(0xe8090604)],
          stops: [0, .52, 1],
        ).createShader(rect),
    );
    void center(String text, TextStyle style, double y) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: w * .91);
      painter.paint(
        canvas,
        Offset((w - painter.width) * .5, y - painter.height * .5),
      );
      painter.dispose();
    }

    final name = spec.$2!;
    final font = math.min(w * .102, w * 1.52 / math.max(1, name.runes.length));
    center(
      name,
      TextStyle(
        fontFamily: 'Inter',
        fontWeight: FontWeight.bold,
        fontSize: font.clamp(29.0, 45.0),
        color: const Color(0xfffffaf2),
      ),
      h - w * .158,
    );
    final icon = spec.$3;
    if (icon != null) {
      center(
        String.fromCharCode(icon.codePoint),
        TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: w * (image == null ? .19 : .127),
          color: const Color(0xfffff0d6),
        ),
        image == null ? h * .46 : h - w * .335,
      );
    }
    final picture = recorder.endRecording();
    final surface = picture.toImageSync(w.toInt(), h.toInt());
    picture.dispose();
    return surface;
  }

  void dispose() {
    _stream?.removeListener(_listener);
    _source?.dispose();
    _cover?.dispose();
  }
}

double _radius(Size s) => math.min(s.width * .46, s.height * .58);
double _width(Size s) => math.min(s.width * .725, s.height * 1.38);
double _travel(Size s) => _width(s) + math.max(s.width * .027, 9);
double _smooth(double t) => t * t * (3 - 2 * t);
typedef _Column = ({double x, double y, double h});

class _Projection extends CustomPainter {
  _Projection(
    this.ring,
    this.count,
    this.position,
    this.speed,
    this.entrance,
    this.frames,
    this.hits,
  );
  final bool ring;
  final int count;
  final double position, speed, entrance;
  final Map<int, _Frame> frames;
  final List<(Path, int)> hits;

  @override
  void paint(Canvas canvas, Size size) {
    hits.clear();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (ring) {
      _cylinder(canvas, size);
    } else {
      _strip(canvas, size);
    }
    canvas.restore();
  }

  void _cylinder(Canvas canvas, Size size) {
    // Two default collections fit together on the front arc. Fold the
    // continuous index back and forth so neither cover appears twice.
    final pair = count == 2;
    const bend = .175;
    final angle = pair ? 1.08 : 2 * math.pi / 7, arc = angle - .062;
    final radius = _radius(size), r = radius * (1 - entrance * .12);
    final tilt = .263 + math.min(.034, speed.abs() * .009);
    final center = size.width / 2,
        y = size.height * .5 - r * (pair ? .24 : .106);
    final height = math.min(size.height * .69, radius * 1.24);
    final end = math.acos(bend);
    final phase = ((position + 1) % 2 - 1).abs();
    final offset = pair
        ? .5 + .55 * (phase - .5) + entrance * .12
        : position + entrance * .64;
    final start = pair ? 0 : position.round() - 3;
    final stop = pair ? 2 : start + 7;
    final shade = Rect.fromCenter(
      center: Offset(center, y + r * .77),
      width: r * 1.9,
      height: r * .2,
    );
    canvas.drawOval(
      shade,
      Paint()
        ..color = const Color(0x49000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .074),
    );

    // Separate rear-facing pieces at the two tangency points. This also
    // gives correct hit testing where a foreground card covers the back.
    for (final rear in [true, false]) {
      for (int slot = start; slot < stop; slot++) {
        final theta =
            ((slot - offset) * angle + math.pi) % (2 * math.pi) - math.pi;
        final left = theta - arc / 2;
        final u0 = ((-end - left) / arc).clamp(0.0, 1.0);
        final u1 = ((end - left) / arc).clamp(0.0, 1.0);
        final frame = frames[slot % count]!;
        _Column project(double u) {
          final a = left + u * arc, z = math.cos(a), k = 1 / (1 - bend * z);
          return (
            x: center + r * math.sin(a) * k,
            y: y + r * tilt * z * k,
            h: height * k * (1 - bend),
          );
        }

        void draw(double from, double to) {
          if (to - from < .001) return;
          _ribbon(
            canvas,
            pair ? position.round() + slot - (position.round() % 2) : slot,
            rear ? frame.image : frame.cover,
            radius * .99,
            height,
            project,
            from,
            to,
            rear: rear,
          );
        }

        if (rear) {
          draw(0, u0);
          draw(u1, 1);
        } else {
          draw(u0, u1);
        }
      }
    }
  }

  void _strip(Canvas canvas, Size size) {
    final w = _width(size), center = size.width / 2;
    final offset = position + entrance * .34;
    double height(int i) {
      final image = frames[i % count]?.image;
      final ratio = image == null ? 1.24 : image.width / image.height;
      return math.min(size.height * .81, w / ratio.clamp(.73, 1.18));
    }

    final i = offset.floor(), f = _smooth(offset - i);
    final h = height(i) * (1 - f) + height(i + 1) * f;
    final lift = math.min(h * .19, (size.height - h) * .45);
    final reach = count == 1 ? 0 : 1;
    for (
      int slot = position.round() - reach;
      slot <= position.round() + reach;
      slot++
    ) {
      final left = center + (slot - offset) * _travel(size) - w * .5;
      _Column warp(double u) {
        final x = left + u * w, norm = (x - center) / center, side = norm.sign;
        final t = _smooth(((norm.abs() - .648) / .44).clamp(0.0, 1.0));
        final sway = speed.clamp(-2.7, 2.7) * .052;
        return (
          x: x - side * t * size.width * .042,
          y:
              size.height * .5 +
              lift * t * (side * .69 + sway) +
              entrance * size.height * .046,
          h: (h + lift * t * .48) * (1 - entrance * .12),
        );
      }

      _ribbon(canvas, slot, frames[slot % count]?.image, w, h, warp, 0, 1);
    }
  }

  // One textured strip mesh per visible surface, independent of device DPI.
  void _ribbon(
    Canvas canvas,
    int slot,
    ui.Image? image,
    double w,
    double h,
    _Column Function(double) project,
    double from,
    double to, {
    bool rear = false,
  }) {
    final source = image == null
        ? Size(w, h)
        : Size(image.width.toDouble(), image.height.toDouble());
    final scale = math.min(source.width / w, source.height / h);
    final sw = w * scale, sh = h * scale;
    final sx = (source.width - sw) / 2, sy = (source.height - sh) * .38;
    final steps = (ring ? 42 : 72);
    final vertices = <Offset>[],
        uv = <Offset>[],
        top = <Offset>[],
        bottom = <Offset>[];
    final corner = math.min(w * (ring ? .072 : .066), h * .082);
    for (int j = 0; j <= steps; j++) {
      final v = j / steps;
      final u = from + (to - from) * (.5 - .5 * math.cos(math.pi * v));
      final p = project(u);
      final a = math.min(u, 1 - u) * w;
      final cut = a >= corner
          ? 0.0
          : (corner - math.sqrt(math.max(0.0, a * (2 * corner - a)))) * p.h / h;
      final y = p.y - p.h * .5;
      top.add(Offset(p.x, y + cut));
      bottom.add(Offset(p.x, y + p.h - cut));
      vertices
        ..add(Offset(p.x, y))
        ..add(Offset(p.x, y + p.h));
      final x = sx + sw * (rear ? 1 - u : u);
      uv
        ..add(Offset(x, sy))
        ..add(Offset(x, sy + sh));
    }
    final shape = Path()..addPolygon([...top, ...bottom.reversed], true);
    hits.add((shape, slot));
    canvas.save();
    canvas.clipPath(shape);
    if (image == null) {
      canvas.drawColor(const Color(0xff393129), BlendMode.srcOver);
    } else {
      final mesh = ui.Vertices(
        ui.VertexMode.triangleStrip,
        vertices,
        textureCoordinates: uv,
      );
      final shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.low,
      );
      canvas.drawVertices(mesh, BlendMode.srcOver, Paint()..shader = shader);
      mesh.dispose();
      shader.dispose();
    }
    if (rear) canvas.drawColor(const Color(0x9214110d), BlendMode.srcOver);
    canvas.restore();
    canvas.drawPath(
      shape,
      Paint()
        ..color = const Color(0x38fff1d0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .65,
    );
  }

  @override
  bool shouldRepaint(_Projection oldDelegate) => true;
}

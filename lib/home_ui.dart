part of 'main.dart';

const _bold = TextStyle(fontWeight: FontWeight.w700);

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 21,
      height: 1.3,
      letterSpacing: -.65,
      fontWeight: FontWeight.bold,
    ),
  );
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 13,
      height: 1.55,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

const _alphaAsset = 'assets/archive/alpha.png';

Widget _logo(Color color, double side, {Key? key}) => Image.asset(
  _alphaAsset,
  width: side,
  height: side,
  color: color,
  key: key,
  excludeFromSemantics: true,
  filterQuality: FilterQuality.high,
);

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSettings, required this.onLogo});
  final VoidCallback onSettings, onLogo;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).height < 750;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 16,
        vertical: compact ? 6 : 10,
      ),
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        border: Border(bottom: BorderSide(color: c.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onLogo,
              borderRadius: BorderRadius.circular(12),
              child: Row(
                children: [
                  Container(
                    width: compact ? 34 : 38,
                    height: compact ? 34 : 38,
                    decoration: BoxDecoration(
                      color: c.surface,
                      border: Border.all(
                        color: c.primary.withValues(alpha: .55),
                      ),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child: _logo(
                      c.primary,
                      compact ? 28 : 32,
                      key: welcomeLogoTarget,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'AETERNIA',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            key: const Key('settings'),
            tooltip: 'Cài đặt',
            onPressed: onSettings,
            style: IconButton.styleFrom(
              side: BorderSide(color: c.outlineVariant),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
              fixedSize: const Size.square(44),
            ),
            icon: const Icon(Icons.settings_outlined, size: 22),
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatefulWidget {
  const _BottomBar({
    required this.library,
    required this.home,
    required this.restore,
    required this.memories,
  });
  final bool library;
  final VoidCallback home, memories;
  final VoidCallback? restore;
  @override
  State<_BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<_BottomBar>
    with SingleTickerProviderStateMixin {
  late final _pressure = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 80),
    reverseDuration: const Duration(milliseconds: 270),
  );
  @override
  void dispose() {
    _pressure.dispose();
    super.dispose();
  }

  void _press(bool down) {
    if (!down) {
      _pressure.animateBack(0, curve: Curves.easeOutBack);
    } else if (widget.restore != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      _pressure.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final compact = size.height <= 750;
    final small = size.width <= 370 && size.height <= 650;
    final scale = small
        ? 0.86
        : compact
        ? 0.915
        : 1.0;
    final textHeight = MediaQuery.textScalerOf(context)
        .scale(compact ? 12 : 13)
        .clamp(12.0, 20.0);
    final barHeight =
        (small
            ? 50
            : compact
            ? 53
            : 56) +
        textHeight * 1.25;
    final rise = 24 * scale;
    final safe = MediaQuery.paddingOf(context);
    final side = math.max(safe.left, safe.right) + 8;
    final bottom = math.max(4.0, safe.bottom);
    final stroke = Color.lerp(c.outlineVariant, c.primary, .17)!;
    Widget label(String text, Color color) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: _bold.copyWith(color: color, fontSize: textHeight, height: 1.25),
      ),
    );
    Widget tab(String text, IconData icon, VoidCallback onTap, bool selected) {
      final fg = selected ? c.primary : c.onSurfaceVariant;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: Padding(
            padding: EdgeInsets.only(top: rise + 6, bottom: 3),
            child: Material(
              color: selected
                  ? c.primary.withValues(alpha: .075)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: fg, size: 22),
                      const SizedBox(height: 5),
                      label(text, fg),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return MediaQuery.withNoTextScaling(
      child: AnimatedBuilder(
        animation: _pressure,
        builder: (_, child) {
          final press = _pressure.value;
          return CustomPaint(
            painter: _NavContour(
              c.surfaceContainer,
              stroke,
              scale,
              rise,
              press,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, bottom),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 630),
                  child: SizedBox(
                    height: barHeight + rise,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        tab(
                          'Trang chủ',
                          Icons.home_outlined,
                          widget.home,
                          !widget.library,
                        ),
                        Expanded(
                          child: Semantics(
                            button: true,
                            enabled: widget.restore != null,
                            child: GestureDetector(
                              key: const Key('restore'),
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.restore,
                              onTapDown: (_) => _press(true),
                              onTapUp: (_) => _press(false),
                              onTapCancel: () => _press(false),
                              child: Column(
                                children: [
                                  Transform.translate(
                                    offset: Offset(0, 2.7 * press),
                                    child: Transform.scale(
                                      scale: 1 - .02 * press,
                                      child: Container(
                                        key: const Key('restore-logo'),
                                        height: 56 * scale,
                                        width: 58 * scale,
                                        decoration: BoxDecoration(
                                          color: _gold,
                                          borderRadius: BorderRadius.circular(
                                            21 * scale,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0x33000000),
                                              blurRadius: 7,
                                              offset: Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        alignment: Alignment.center,
                                        child: _logo(_black, 38 * scale),
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  label('Phục hồi', c.primary),
                                  const SizedBox(height: 5),
                                ],
                              ),
                            ),
                          ),
                        ),
                        tab(
                          'Kỷ niệm',
                          Icons.photo_library_outlined,
                          widget.memories,
                          widget.library,
                        ),
                      ],
                    ),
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

// The notch is drawn around the centre of the viewport, independent of labels,
// system insets and tab widths. Its depth follows the same animation as the key.
class _NavContour extends CustomPainter {
  const _NavContour(this.fill, this.line, this.scale, this.rise, this.press);
  final Color fill, line;
  final double scale, rise, press;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2, sy = scale + .065 * press;
    canvas.save();
    canvas.translate(x, rise);
    final path = Path()
      ..moveTo(-x, .7)
      ..lineTo(-66 * scale, .7)
      ..cubicTo(-49 * scale, .7, -43 * scale, 5 * sy, -37 * scale, 18 * sy)
      ..cubicTo(
        -30.5 * scale,
        32.3 * sy,
        -23.5 * scale,
        38.5 * sy,
        0,
        38.5 * sy,
      )
      ..cubicTo(
        23.5 * scale,
        38.5 * sy,
        30.5 * scale,
        32.3 * sy,
        37 * scale,
        18 * sy,
      )
      ..cubicTo(43 * scale, 5 * sy, 49 * scale, .7, 66 * scale, .7)
      ..lineTo(x, .7);
    canvas.drawPath(
      Path.from(path)
        ..lineTo(x, size.height - rise)
        ..lineTo(-x, size.height - rise)
        ..close(),
      Paint()..color = fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = line,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NavContour old) =>
      old.fill != fill ||
      old.line != line ||
      old.scale != scale ||
      old.press != press ||
      old.rise != rise;
}

class _Compare extends StatefulWidget {
  const _Compare();
  @override
  State<_Compare> createState() => _CompareState();
}

class _CompareState extends State<_Compare> {
  double split = .34;
  void _move(double next) => setState(() => split = next.clamp(0.0, 1.0));
  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1558 / 997,
      child: LayoutBuilder(
        builder: (_, box) {
          final w = box.maxWidth, x = w * split;
          Widget badge(String text, bool after) => Container(
            decoration: BoxDecoration(
              color: after ? const Color(0xfff0debf) : const Color(0xd91a1816),
              borderRadius: BorderRadius.circular(7),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Text(
              text,
              style: _bold.copyWith(
                fontSize: 10,
                letterSpacing: .75,
                color: after ? _ink : Colors.white,
              ),
            ),
          );
          return Semantics(
            label: 'Nhà thờ Đức Bà Sài Gòn, kéo ngang để so sánh',
            value: '${(split * 100).round()}% ảnh gốc',
            increasedValue:
                '${((split + .1).clamp(0, 1) * 100).round()}% ảnh gốc',
            decreasedValue:
                '${((split - .1).clamp(0, 1) * 100).round()}% ảnh gốc',
            onIncrease: () => _move(split + .1),
            onDecrease: () => _move(split - .1),
            child: GestureDetector(
              key: const Key('before-after'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (e) => _move(e.localPosition.dx / w),
              onHorizontalDragUpdate: (e) => _move(e.localPosition.dx / w),
              child: ExcludeSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // The Full HD export has side borders. Cover fits its exact photo area.
                    Image.asset(_after, fit: BoxFit.cover, cacheWidth: 1248),
                    ClipRect(
                      clipper: _Reveal(split),
                      child: Image.asset(
                        _postcard,
                        fit: BoxFit.cover,
                        cacheWidth: 1097,
                      ),
                    ),
                    if (split > .16)
                      Positioned(
                        top: 11,
                        left: 11,
                        child: badge('ẢNH GỐC', false),
                      ),
                    if (split < .84)
                      Positioned(
                        top: 11,
                        right: 11,
                        child: badge('PHỤC HỒI', true),
                      ),
                    Positioned(
                      left: x - .75,
                      top: 0,
                      bottom: 0,
                      width: 1.5,
                      child: const ColoredBox(color: Colors.white),
                    ),
                    Positioned(
                      left: x.clamp(21.0, w - 21) - 21,
                      top: (box.maxHeight - 42) / 2,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xdd151311),
                          border: Border.all(color: Colors.white70),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.chevron_left,
                              color: Colors.white,
                              size: 16,
                            ),
                            Icon(
                              Icons.chevron_right,
                              color: Colors.white,
                              size: 16,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Reveal extends CustomClipper<Rect> {
  const _Reveal(this.fraction);
  final double fraction;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction, size.height);
  @override
  bool shouldReclip(_Reveal oldClipper) => oldClipper.fraction != fraction;
}

extension _Landing on _HomeState {
  List<Widget> _homeSlivers() {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Phục hồi ảnh cũ',
                style: TextStyle(
                  fontSize: 31,
                  height: 1.2,
                  letterSpacing: -1.15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                'Chọn ảnh, so sánh rồi lưu một bản mới.',
                style: TextStyle(color: colors.onSurfaceVariant, height: 1.55),
              ),
              const SizedBox(height: 20),
              Material(
                color: colors.surfaceContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Compare(),
                    InkWell(
                      onTap: _picking ? null : () => _open(_postcard),
                      key: const Key('postcard'),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 11, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'BƯU ẢNH  ·  ĐẦU THẾ KỶ XX',
                                    style: _bold.copyWith(
                                      fontSize: 10.5,
                                      letterSpacing: 1.15,
                                      color: colors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  const Text(
                                    'Nhà thờ Đức Bà Sài Gòn',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: -.48,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              size: 21,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(15, 0, 15, 15),
                      child: FilledButton.icon(
                        key: const Key('pick-photo'),
                        onPressed: _picking ? null : () => _open(),
                        icon: const Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 20,
                        ),
                        label: const Text('Chọn ảnh từ máy'),
                      ),
                    ),
                  ],
                ),
              ),
              if (_savedPhotos.isNotEmpty) ...[
                _section(
                  'Vừa phục hồi',
                  'Xem tất cả',
                  () => _focusAlbum('all'),
                ),
                _grid(_savedPhotos.take(4).toList()),
              ],
              _section('Bộ sưu tập', 'Xem thêm', () => _go(library: true)),
              ..._albumRows(limit: 3),
              if (_savedPhotos.isEmpty) ...[
                const SizedBox(height: 18),
                _Muted(
                  _store == null
                      ? 'Chưa mở được Kỷ niệm. Vẫn có thể lưu ảnh vào thư viện máy.'
                      : 'Ảnh đã lưu sẽ xuất hiện trong Kỷ niệm.',
                ),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  Widget _section(String name, String action, VoidCallback go) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 5),
    child: Row(
      children: [
        Expanded(child: _Heading(name)),
        TextButton(
          onPressed: go,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(action),
              const SizedBox(width: 5),
              const Icon(Icons.arrow_forward, size: 16),
            ],
          ),
        ),
      ],
    ),
  );
}

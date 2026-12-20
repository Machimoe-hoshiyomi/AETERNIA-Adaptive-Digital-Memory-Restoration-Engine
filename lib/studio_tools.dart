import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

const _gold = Color(0xffe6cfa9);
const _ink = Color(0xff211b13);
const _levels = [.55, 1.0, 1.35];
const _names = ['Nhẹ', 'Tự nhiên', 'Mạnh'];

bool _compact(BuildContext context) => MediaQuery.sizeOf(context).height < 670;
Duration _motion(BuildContext context, int ms) =>
    Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : ms);

Widget _label(
  String text, {
  Color? color,
  double size = 14,
  bool bold = true,
}) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Text(
    text,
    maxLines: 1,
    style: TextStyle(
      color: color,
      fontSize: size,
      letterSpacing: -.28,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    ),
  ),
);

// The thumb and gesture handling are native. A bipolar track shows distance
// from neutral, so negative exposure and a zero setting remain distinct.
class _Gauge extends StatelessWidget {
  const _Gauge(
    this.name,
    this.keyName,
    this.value,
    this.min,
    this.max,
    this.onChanged,
    this.start,
    this.end,
  );
  final String name, keyName;
  final double value, min, max;
  final ValueChanged<int> onChanged;
  final VoidCallback start, end;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final v = value.clamp(min, max);
    final track = colors.onSurface.withValues(alpha: .18);
    const thumb = 10.0;
    return Semantics(
      label: name,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: thumb,
            right: thumb,
            height: 4,
            child: LayoutBuilder(
              builder: (_, box) {
                final x = box.maxWidth * (v - min) / (max - min),
                    z = box.maxWidth * (-min) / (max - min);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: track,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: math.min(x, z),
                        width: (z - x).abs(),
                        top: 0,
                        bottom: 0,
                        child: ColoredBox(color: colors.primary),
                      ),
                      if (min < 0)
                        Positioned(
                          left: z - 1,
                          width: 2,
                          top: -2,
                          bottom: -2,
                          child: ColoredBox(color: colors.primary),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              thumbColor: colors.primary,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: thumb,
                elevation: 1,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 17),
              trackHeight: 0,
              showValueIndicator: ShowValueIndicator.never,
            ),
            child: SizedBox.expand(
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: thumb),
                key: Key(keyName),
                min: min,
                max: max,
                value: v,
                semanticFormatterCallback: (n) => keyName == 'detail'
                    ? '${n.round()}%'
                    : max == 200
                    ? '${100 + n.round()}%'
                    : '${n.round()}',
                onChangeStart: (_) => start(),
                onChangeEnd: (_) => end(),
                onChanged: (n) => onChanged(
                  keyName == 'detail' ? (n / 5).round() * 5 : n.round(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StudioBasicTools extends StatelessWidget {
  const StudioBasicTools({
    super.key,
    required this.sharpness,
    required this.strength,
    required this.tone,
    required this.qhd,
    required this.onSharpness,
    required this.onStrength,
    required this.onTone,
    required this.onQhd,
    required this.onStart,
    required this.onEnd,
  });
  final int sharpness;
  final double strength;
  final bool tone, qhd;
  final ValueChanged<int> onSharpness;
  final ValueChanged<double> onStrength;
  final ValueChanged<bool> onTone, onQhd;
  final VoidCallback onStart, onEnd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = _compact(context);
    final inset = small ? 10.0 : 17.0;
    return SizedBox(
      height: small ? 164 : 207,
      child: Padding(
        padding: EdgeInsets.only(
          left: inset,
          top: small ? 8 : 16,
          bottom: small ? 7 : 14,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 61,
              child: Padding(
                padding: EdgeInsets.only(right: inset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 21,
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _label('Độ nét'),
                            ),
                          ),
                          _label(
                            '$sharpness%',
                            size: 13,
                            color: colors.primary,
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _Gauge(
                        'Độ nét',
                        'detail',
                        sharpness.toDouble(),
                        0,
                        150,
                        onSharpness,
                        onStart,
                        onEnd,
                      ),
                    ),
                    SizedBox(
                      height: small ? 36 : 43,
                      child: Semantics(
                        label: 'Cân bằng tông',
                        toggled: tone,
                        child: InkWell(
                          key: const Key('tone'),
                          onTap: () => onTone(!tone),
                          child: Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _label('Cân bằng tông'),
                                ),
                              ),
                              const SizedBox(width: 4),
                              AnimatedContainer(
                                duration: _motion(context, 150),
                                alignment: tone
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                width: 42,
                                height: 24,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: tone ? colors.primary : colors.outline,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tone
                                        ? colors.onPrimary
                                        : colors.surface,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const SizedBox.square(dimension: 18),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: small ? 24 : 32,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _label('Độ phân giải'),
                      ),
                    ),
                    Container(
                      height: small ? 36 : 43,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      padding: const EdgeInsets.all(3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (full, label) in const [
                            (false, 'Full HD'),
                            (true, '2K'),
                          ])
                            Expanded(
                              child: Semantics(
                                selected: qhd == full,
                                button: true,
                                child: InkWell(
                                  key: Key(label),
                                  onTap: () => onQhd(full),
                                  child: AnimatedContainer(
                                    duration: _motion(context, 160),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: qhd == full
                                          ? colors.primary.withValues(
                                              alpha: .14,
                                            )
                                          : null,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: _label(
                                      label,
                                      color: qhd == full
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                      size: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: colors.outlineVariant,
            ),
            Expanded(
              flex: 39,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.only(right: inset, left: 6),
                    child: SizedBox(
                      height: 21,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _label('Mức phục hồi'),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _StrengthWheel(
                      value: strength,
                      onSelect: onStrength,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StrengthWheel extends StatefulWidget {
  const _StrengthWheel({required this.value, required this.onSelect});
  final double value;
  final ValueChanged<double> onSelect;
  int get index => value < .78
      ? 0
      : value > 1.17
      ? 2
      : 1;
  @override
  State<_StrengthWheel> createState() => _StrengthWheelState();
}

class _StrengthWheelState extends State<_StrengthWheel>
    with SingleTickerProviderStateMixin {
  late int target = widget.index;
  late final position = AnimationController.unbounded(
    vsync: this,
    value: target.toDouble(),
  );
  double origin = 0, anchor = 0;
  Duration? lastWheel;

  @override
  void dispose() {
    position.dispose();
    super.dispose();
  }

  void settle(int i, {bool notify = true}) {
    target = i;
    position.animateTo(
      i.toDouble(),
      duration: _motion(context, 285),
      curve: Curves.easeOutCubic,
    );
    if (notify && widget.index != i % 3) widget.onSelect(_levels[i % 3]);
  }

  @override
  void didUpdateWidget(_StrengthWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != target % 3) {
      settle(target + ((widget.index - target + 1) % 3 - 1), notify: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final margin = _compact(context) ? 10.0 : 17.0;
    return LayoutBuilder(
      builder: (context, box) {
        final step = box.maxHeight / 3.12;
        return Semantics(
          key: const Key('strength-wheel'),
          label: 'Mức phục hồi',
          slider: true,
          value: _names[widget.index],
          increasedValue: _names[(target + 1) % 3],
          decreasedValue: _names[(target - 1) % 3],
          onIncrease: () => settle(target + 1),
          onDecrease: () => settle(target - 1),
          excludeSemantics: true,
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                GestureBinding.instance.pointerSignalResolver.register(event, (
                  _,
                ) {
                  if (lastWheel == null ||
                      event.timeStamp - lastWheel! >
                          const Duration(milliseconds: 155)) {
                    lastWheel = event.timeStamp;
                    settle(target + event.scrollDelta.dy.sign.toInt());
                  }
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (d) => settle(
                target +
                    (d.localPosition.dy / step - 1.56).round().clamp(-1, 1),
              ),
              onVerticalDragStart: (d) {
                position.stop();
                anchor = d.localPosition.dy;
                origin = position.value;
              },
              onVerticalDragUpdate: (d) {
                position.value = origin + (anchor - d.localPosition.dy) / step;
              },
              onVerticalDragEnd: (_) {
                final delta = position.value - origin;
                var next = position.value.round();
                if (next == origin.round() && delta.abs() > .24) {
                  next += delta.sign.toInt();
                }
                settle(next);
              },
              onVerticalDragCancel: () => settle(target, notify: false),
              child: ClipRect(
                child: Stack(
                  alignment: Alignment.centerRight,
                  children: [
                    Container(
                      height: step,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            colors.primary.withValues(alpha: 0),
                            colors.primary.withValues(alpha: .12),
                          ],
                        ),
                        border: Border(
                          right: BorderSide(color: colors.primary, width: 3),
                        ),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: position,
                      builder: (_, child) => Stack(
                        alignment: Alignment.centerRight,
                        children: [
                          for (int i = 0; i < 3; i++)
                            _row(
                              i,
                              (i - position.value + 1.5) % 3 - 1.5,
                              step,
                              colors,
                              margin,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _row(int i, double d, double step, ColorScheme colors, double margin) {
    final a = .2 * d, r = step / .2, dist = d.abs();
    final opacity =
        (1 - math.min(dist, 1.0) * .39) *
        ((1.49 - dist) * 2.27).clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset((1 - math.cos(a)) * r, math.sin(a) * r),
      child: Transform.rotate(
        angle: -a,
        alignment: const Alignment(.4, 0),
        child: Transform.scale(
          scale: 1 - .125 * dist,
          alignment: Alignment.centerRight,
          child: Opacity(
            opacity: opacity,
            child: Padding(
              padding: EdgeInsets.only(right: margin, left: 4),
              child: _label(
                _names[i],
                size: 18,
                color: dist < .5 ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Tool = (String, String, IconData);
const _categories = ['Ánh sáng', 'Màu sắc', 'Chi tiết', 'Phục hồi', 'Hình học'];
const _tools = <List<_Tool>>[
  [
    ('exposure', 'Phơi sáng', Icons.wb_sunny_outlined),
    ('contrast', 'Tương phản', Icons.contrast),
    ('highlights', 'Vùng sáng', Icons.wb_twilight),
    ('shadows', 'Vùng tối', Icons.tonality),
  ],
  [
    ('temperature', 'Nhiệt độ', Icons.device_thermostat),
    ('tint', 'Sắc độ', Icons.water_drop_outlined),
    ('saturation', 'Bão hòa', Icons.filter_vintage_outlined),
    ('vibrance', 'Sắc tươi', Icons.change_history),
  ],
  [
    ('clarity', 'Độ rõ', Icons.show_chart_rounded),
    ('sharp', 'Làm nét', Icons.details),
    ('denoise', 'Giảm nhiễu', Icons.grain),
  ],
  [
    ('deblur', 'Giảm nhòe', Icons.center_focus_strong),
    ('fade', 'Khử bạc màu', Icons.image_outlined),
    ('scratch', 'Giảm xước', Icons.healing_outlined),
  ],
  [
    ('zoom', 'Cắt', Icons.crop),
    ('turn', 'Xoay', Icons.rotate_90_degrees_cw_outlined),
    ('flip', 'Lật', Icons.flip),
    ('vertical', 'Dọc', Icons.vertical_align_center),
    ('horizontal', 'Ngang', Icons.align_horizontal_center),
  ],
];
const _ratios = {
  'Gốc': 0.0,
  '1:1': 1.0,
  '4:3': 4 / 3,
  '3:4': 3 / 4,
  '16:9': 16 / 9,
  '9:16': 9 / 16,
};
const _positive = {'zoom', 'deblur', 'scratch', 'fade', 'sharp', 'denoise'};
String _readout(String name, double v) {
  final n = v.round();
  if (name == 'zoom') return '${100 + n}%';
  if (name == 'turn') return '90°';
  if (name == 'flip') return '';
  if (n > 0 && !_positive.contains(name)) return '+$n';
  return '$n';
}

String _description(_Tool t) => switch (t.$1) {
  'zoom' => 'Cắt ảnh',
  'vertical' => 'Phối cảnh dọc',
  'horizontal' => 'Phối cảnh ngang',
  'flip' => 'Lật ngang',
  _ => t.$2,
};

class StudioFineTools extends StatelessWidget {
  const StudioFineTools({
    super.key,
    required this.values,
    required this.tool,
    required this.onTool,
    required this.onEdit,
    required this.onStart,
    required this.onEnd,
    required this.onReset,
  });
  final Map<String, double> values;
  final String tool;
  final ValueChanged<String> onTool;
  final void Function(String key, num value) onEdit;
  final VoidCallback onStart, onEnd, onReset;

  double value(String k) => values[k] ?? 0;
  bool _changed(_Tool t) => switch (t.$1) {
    'zoom' => ['zoom', 'shape', 'offsetX', 'offsetY'].any((k) => value(k) != 0),
    'turn' => value('turns') != 0,
    'flip' => value('mirror') != 0,
    _ => value(t.$1) != 0,
  };

  void select(String name) {
    switch (name) {
      case 'turn':
        onEdit('turns', (value('turns').round() + 1) % 4);
      case 'flip':
        onEdit('mirror', 1 - value('mirror'));
      default:
        onTool(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final small = _compact(context);
    final colors = Theme.of(context).colorScheme;
    final category = _tools.indexWhere(
      (group) => group.any((t) => t.$1 == tool),
    );
    final group = _tools[category];
    final selected = group.firstWhere((t) => t.$1 == tool);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: small ? 9 : 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Dock(key: ValueKey(category), tools: this, category: category),
          if (tool == 'zoom')
            SizedBox(
              height: 30,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final ratio in _ratios.entries)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final active =
                              (value('shape') - ratio.value).abs() < 1e-5;
                          return Semantics(
                            button: true,
                            selected: active,
                            child: InkWell(
                              onTap: () => onEdit('shape', ratio.value),
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: active
                                      ? colors.onSurface.withValues(alpha: .065)
                                      : null,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: _label(
                                  ratio.key,
                                  color: active
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                  size: 12,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(
            height: small ? 46 : 58,
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _label(
                      _readout(tool, value(tool)),
                      color: colors.primary,
                      size: 13,
                    ),
                  ),
                ),
                Expanded(
                  child: _Gauge(
                    _description(selected),
                    'fine',
                    value(tool),
                    _positive.contains(tool) ? 0 : -100,
                    tool == 'zoom' ? 200 : 100,
                    (n) => onEdit(tool, n),
                    onStart,
                    onEnd,
                  ),
                ),
                IconButton(
                  key: const Key('clear-one'),
                  tooltip: 'Đặt lại thông số này',
                  icon: const Icon(Icons.restore, size: 20),
                  onPressed: _changed(selected) ? onReset : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stable slots for hit testing. Only their artwork follows the pointer.
/// Press-and-slide previews adjacent tools and commits exactly once on release.
class _Dock extends StatefulWidget {
  const _Dock({super.key, required this.category, required this.tools});
  final int category;
  final StudioFineTools tools;
  @override
  State<_Dock> createState() => _DockState();
}

class _DockState extends State<_Dock> {
  double? cursor;
  bool hint = false;
  Timer? tip, tail;
  List<_Tool> get items => _tools[widget.category];
  StudioFineTools get tools => widget.tools;

  @override
  void dispose() {
    tip?.cancel();
    tail?.cancel();
    super.dispose();
  }

  void clear() {
    tip?.cancel();
    tail?.cancel();
    if (cursor != null || hint) {
      setState(() {
        cursor = null;
        hint = false;
      });
    }
  }

  void track(
    Offset point,
    double width,
    double height, {
    bool immediate = false,
  }) {
    if (point.dx < -10 ||
        point.dx > width + 10 ||
        point.dy < -28 ||
        point.dy > height + 16) {
      clear();
      return;
    }
    tail?.cancel();
    final next = (point.dx / width * items.length - .5).clamp(
      0.0,
      items.length - 1.0,
    );
    if (cursor == null && !immediate) {
      tip?.cancel();
      tip = Timer(const Duration(milliseconds: 155), () {
        if (mounted && cursor != null) setState(() => hint = true);
      });
    }
    setState(() {
      cursor = next;
      hint = hint || immediate;
    });
  }

  void commit() {
    final i = cursor?.round();
    if (i == null) return;
    tip?.cancel();
    tail?.cancel();
    setState(() => hint = false);
    tail = Timer(const Duration(milliseconds: 100), clear);
    tools.select(items[i].$1);
  }

  Widget tabs(ColorScheme colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: AnimatedOpacity(
        opacity: hint ? .08 : 1,
        duration: _motion(context, 100),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final (i, name) in _categories.indexed)
              Flexible(
                child: Semantics(
                  button: true,
                  selected: widget.category == i,
                  child: InkWell(
                    onTap: () => tools.onTool(_tools[i].first.$1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            height: double.infinity,
                            alignment: Alignment.center,
                            child: _label(
                              name,
                              size: 12.3,
                              color: i == widget.category
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                          if (i == widget.category)
                            Positioned(
                              bottom: 0,
                              left: 1,
                              right: 1,
                              height: 2,
                              child: ColoredBox(color: colors.primary),
                            )
                          else if (_tools[i].any(tools._changed))
                            Positioned(
                              bottom: 4,
                              child: CircleAvatar(
                                radius: 2,
                                backgroundColor: colors.primary,
                              ),
                            ),
                        ],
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

  @override
  Widget build(BuildContext context) {
    final small = _compact(context);
    final colors = Theme.of(context).colorScheme;
    final light = colors.brightness == Brightness.light;
    final barHeight = small ? 37.0 : 47.0;
    final gap = small ? 7.0 : 16.0;
    final rowHeight = small ? 68.0 : 81.0;
    final i = cursor?.round();
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final pitch = w / items.length;
        final size = math.min(pitch * .65, small ? 35.0 : 44.0);
        final body = light ? const Color(0xfff4efe6) : const Color(0xff131312);
        return SizedBox(
          height: barHeight + gap + rowHeight + (small ? 4 : 5),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: barHeight,
                child: tabs(colors),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: barHeight + gap,
                height: rowHeight,
                child: MouseRegion(
                  onHover: (e) => track(e.localPosition, w, rowHeight),
                  onExit: (e) {
                    if (e.buttons == 0) clear();
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    dragStartBehavior: DragStartBehavior.down,
                    onHorizontalDragDown: (d) =>
                        track(d.localPosition, w, rowHeight),
                    onTapUp: (d) {
                      track(d.localPosition, w, rowHeight);
                      commit();
                    },
                    onHorizontalDragStart: (d) =>
                        track(d.localPosition, w, rowHeight),
                    onHorizontalDragUpdate: (d) =>
                        track(d.localPosition, w, rowHeight, immediate: true),
                    onHorizontalDragEnd: (d) {
                      track(d.localPosition, w, rowHeight);
                      commit();
                    },
                    onHorizontalDragCancel: () {
                      // A tap also cancels the drag recognizer. In that case
                      // keep the short lift scheduled by commit().
                      if (tail?.isActive != true) clear();
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: body,
                        borderRadius: BorderRadius.circular(small ? 17 : 23),
                        border: Border.all(
                          color: colors.onSurface.withValues(alpha: .07),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.alphaBlend(
                              Colors.white.withValues(alpha: light ? .50 : .03),
                              body,
                            ),
                            body,
                          ],
                          stops: const [0, .65],
                        ),
                      ),
                      child: Row(
                        children: [
                          for (final (j, t) in items.indexed)
                            Expanded(
                              child: slot(j, t, pitch, size, body, colors),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (hint && i != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: barHeight,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment((2 * i + 1) / items.length - 1, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: light
                              ? const Color(0xfffffdf9)
                              : const Color(0xff302d28),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: colors.primary.withValues(alpha: .5),
                          ),
                        ),
                        child: Text.rich(
                          TextSpan(
                            text: _description(items[i]),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                              fontSize: small ? 11 : 12,
                            ),
                            children: [
                              TextSpan(
                                text:
                                    '  ${_readout(items[i].$1, tools.value(items[i].$1))}',
                                style: TextStyle(color: colors.primary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget slot(
    int i,
    _Tool t,
    double pitch,
    double size,
    Color body,
    ColorScheme colors,
  ) {
    final light = colors.brightness == Brightness.light;
    final active = tools.tool == t.$1;
    final hover = cursor?.round() == i;
    final rim = light ? const Color(0x20543714) : const Color(0x19ffffff);
    final plate = light ? const Color(0xfffffefa) : const Color(0xff252422);
    final lens = light ? const Color(0xfffff7e8) : const Color(0xff3e362c);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final delta = cursor == null || reduced ? 10.0 : i - cursor!;
    final r = delta.abs();
    final factor = .5 + .5 * math.cos(math.pi * math.min(1, r / 1.79));
    final zoom = ((pitch - size + 6) / size).clamp(.34, .54);
    final side =
        delta.sign *
        math.min(11.0, pitch * .145) *
        math.exp(-math.pow((r - .82) / 1.24, 2)) *
        (1 - math.exp(-4 * r));
    final extent = size * .5 * (1 + factor * zoom) + 1;
    final shift = side.clamp(
      extent - (i + .5) * pitch,
      (items.length - i - .5) * pitch - extent,
    );
    return Semantics(
      key: Key('tool-${t.$1}'),
      label: _description(t),
      value: _readout(t.$1, tools.value(t.$1)),
      button: true,
      selected: active,
      excludeSemantics: true,
      onTap: () => tools.select(t.$1),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TweenAnimationBuilder<Offset>(
            tween: Tween(begin: Offset.zero, end: Offset(shift, factor)),
            duration: _motion(context, 165),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.translate(
              offset: Offset(v.dx, -v.dy * (_compact(context) ? 5 : 10)),
              child: Transform.scale(scale: 1 + v.dy * zoom, child: child),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: _motion(context, 110),
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: active
                        ? _gold
                        : hover
                        ? lens
                        : plate,
                    borderRadius: BorderRadius.circular(size * .32),
                    border: Border.all(
                      color: hover
                          ? colors.primary.withValues(alpha: .65)
                          : rim,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: hover ? .16 : .07,
                        ),
                        blurRadius: hover ? 8 : 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    t.$3,
                    size: size * .5,
                    color: active
                        ? _ink
                        : hover
                        ? colors.primary
                        : colors.onSurface,
                  ),
                ),
                if (tools._changed(t))
                  Positioned(
                    right: -1,
                    top: -1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.primary,
                        border: Border.all(color: body, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: SizedBox(
              height: 15,
              child: _label(
                t.$2,
                size: 11.5,
                bold: active,
                color: active || hover
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

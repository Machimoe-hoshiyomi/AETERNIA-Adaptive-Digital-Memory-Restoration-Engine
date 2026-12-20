import 'dart:math';
import 'dart:typed_data';

/// Per-photo decisions. Keep measured evidence when reducing treatment.
final class Plan90 {
  const Plan90({
    required this.kind,
    required this.label,
    required this.reason,
    required this.strength,
    required this.detail,
    this.style = 1,
    required this.tone,
    required this.skip,
    required this.signals,
  });

  final String kind, label, reason;
  final double strength;
  final int detail, style;
  final bool tone, skip;
  final Map<String, Object> signals;

  double get redBlue => signals['redBlue']! as double;
  double get edge => signals['edge']! as double;
  double get density => signals['density']! as double;
  int get noise => signals['noise']! as int;

  Plan90 copyWith({
    double? strength,
    int? detail,
    int? style,
    bool? tone,
    bool? skip,
  }) => Plan90(
    kind: kind,
    label: label,
    reason: reason,
    strength: strength ?? this.strength,
    detail: detail ?? this.detail,
    style: style ?? this.style,
    tone: tone ?? this.tone,
    skip: skip ?? this.skip,
    signals: signals,
  );

  Map<String, Object> toJson() => {
    'kind': kind,
    'label': label,
    'reason': reason,
    'strength': strength,
    'detail': detail,
    'style': style,
    'tone': tone,
    'skip': skip,
    'signals': signals,
  };
}

/// A score above one triggers a review by the caller.
final class Check90 {
  const Check90({
    required this.retry,
    required this.reason,
    required this.score,
    required this.metrics,
  });
  final bool retry;
  final String reason;
  final double score;
  final Map<String, num> metrics;

  Map<String, Object> toJson() => {
    'retry': retry,
    'reason': reason,
    'score': score,
    'metrics': metrics,
  };
}

int _quantile(Uint32List counts, int total, int percent) {
  int remaining = (total * percent + 99) ~/ 100;
  for (int i = 0; i < counts.length; ++i) {
    remaining -= counts[i];
    if (remaining <= 0) return i;
  }
  throw StateError('Histogram không đủ mẫu.');
}

@pragma('vm:prefer-inline')
int _luma(Uint8List a, int i) {
  final p = 4 * i;
  return (77 * a[p] + 150 * a[p + 1] + 29 * a[p + 2] + 128) >> 8;
}

/// Accepts unpadded, opaque RGBA8. The direction estimate can also respond
/// to natural patterns, so the motion branch only caps sharpening.
Plan90 classify90(Uint8List bytes, int w, int h) {
  if (w < 1 || h < 1 || bytes.length != 4 * w * h) {
    throw ArgumentError('Dữ liệu phân tích không khớp kích thước.');
  }

  final counts = Uint32List(256);
  final rough = Uint32List(511);
  final stride = sqrt(w * h / 125000);
  final step = max(1, stride.floor());
  int n = 0, edgeN = 0, sharp = 0, total = 0, tailCount = 0;
  for (int y = 3; y < h - 3; y += step) {
    for (int x = 3, i = y * w + 3; x < w - 3; x += step, i += step) {
      final v = _luma(bytes, i);
      counts[v]++;
      n++;
      rough[(v +
              _luma(bytes, i + w + 1) -
              _luma(bytes, i + w) -
              _luma(bytes, i + 1))
          .abs()]++;
      if (v < 6 || v > 249) tailCount++;
      for (int j = 0; j < 2; j++) {
        final d = j == 0 ? 1 : w;
        final far = (_luma(bytes, i + 3 * d) - _luma(bytes, i - 3 * d)).abs();
        if (far < 22) continue;
        final near = min(
          far,
          (_luma(bytes, i + d) - _luma(bytes, i - d)).abs(),
        );
        sharp += near * near;
        total += far * far;
        edgeN++;
      }
    }
  }

  final noise = n == 0 ? 0 : _quantile(rough, n, 50);
  final span = n == 0 ? 0 : _quantile(counts, n, 95) - _quantile(counts, n, 5);
  final median = n == 0 ? 0 : _quantile(counts, n, 50);
  final edge = sqrt(sharp / max(1, total));
  final density = n == 0 ? 0.0 : edgeN / (2 * n);
  final tails = n == 0 ? 1.0 : tailCount / n;

  // Compare the transition width of perpendicular edges independently
  // of how often each orientation occurs.
  final step2 = max(1, stride.ceil());
  final energy = List<double>.filled(4, 0);
  final coarse = List<int>.filled(4, 0);
  final samples = List<int>.filled(4, 0);
  int bias = 0;
  n = 0;
  for (int y = 3; y < h - 3; y += step2) {
    for (
      int x = 3 + (y * 13 % step2), i = w * y + x;
      x < w - 3;
      x += step2, i += step2
    ) {
      final k = i * 4;
      bias += bytes[k] - bytes[k + 2];
      n++;
      final gx = _luma(bytes, i + 3) - _luma(bytes, i - 3);
      final gy = _luma(bytes, i + 3 * w) - _luma(bytes, i - 3 * w);
      final u = gx.abs(), v = gy.abs();
      final e = gx * gx + gy * gy;
      if (e < 28 * 28) continue;
      final j = v < .414 * u
          ? 0
          : u < .414 * v
          ? 2
          : gx * gy > 0
          ? 1
          : 3;
      final f = _luma(bytes, i + 1) - _luma(bytes, i - 1);
      final g = _luma(bytes, i + w) - _luma(bytes, i - w);
      final weight = min(e, 120 * 120);
      energy[j] += min(1.0, (f * f + g * g) / e) * weight;
      coarse[j] += weight;
      samples[j]++;
    }
  }
  final ratios = List<double>.generate(
    4,
    (i) => sqrt(energy[i] / max(1, coarse[i])),
  );
  double spread = 0;
  for (int j = 0; j < 2; j++) {
    final i = j + 2;
    if (min(samples[i], samples[j]) < max(64, .003 * n)) continue;
    if (min(ratios[i], ratios[j]) > .45 || max(ratios[i], ratios[j]) < .47) {
      continue;
    }
    spread = max(spread, (ratios[i] - ratios[j]).abs());
  }
  final redBlue = bias / max(n, 1);
  final signals = Map<String, Object>.unmodifiable({
    'noise': noise,
    'span': span,
    'median': median,
    'edge': edge,
    'density': density,
    'tails': tails,
    'directionGap': spread,
    'widthRatios': List<double>.unmodifiable(ratios),
    'directionSamples': List<int>.unmodifiable(samples),
    'redBlue': redBlue,
  });

  final tone = tails < .35;
  final double strength = !tone
      ? .55
      : noise >= 8
      ? 1.35
      : noise <= 2 && span >= 200
      ? .55
      : 1;
  final value =
      65 - 200 * (edge - .48) - 2 * max(0, noise - 3) - (density > .3 ? 6 : 0);
  int detail = max(25, min(80, 5 * (value / 5).round()));
  if (!tone) {
    detail = 25;
  } else if (tails > .2) {
    detail = min(45, detail);
  }

  Plan90 choose(
    String kind,
    String label,
    String reason, {
    bool skip = false,
    int? cap,
    double? floor,
  }) => Plan90(
    kind: kind,
    label: label,
    reason: reason,
    signals: signals,
    strength: skip ? .55 : max(strength, floor ?? strength),
    detail: skip ? 0 : min(detail, cap ?? detail),
    tone: !skip && tone,
    skip: skip,
  );

  if (min(w, h) < 11 || span < 18 || density < .002) {
    return choose(
      'flat',
      'Ít đường nét',
      'Có quá ít đường nét để ước lượng độ mờ, Core chỉ căn kích thước.',
      skip: true,
    );
  }
  if (noise >= 7 || noise >= 5 && density > .29) {
    return choose(
      'noise',
      'Nhiều hạt',
      'Core ưu tiên làm dịu hạt và hạn chế tăng nét ở vùng nhiều chi tiết.',
      cap: 45,
      floor: 1,
    );
  }
  if (median < 44 || median < 70 && span < 155) {
    return choose(
      'dark',
      'Nhiều vùng tối',
      tails > .35
          ? 'Nhiều vùng đã gần đen hoặc trắng, Core giữ tông và chỉ tăng nét nhẹ.'
          : 'Core kiểm tra vùng tối trước khi nâng sáng và giới hạn độ nét để giữ nền mịn.',
      cap: 55,
    );
  }
  if (spread > .145 && noise <= 4) {
    return choose(
      'motion',
      'Có thể rung máy',
      'Một hướng có viền mềm hơn hẳn hướng kia, Core giới hạn độ nét để tránh viền kép.',
      cap: 60,
    );
  }
  if (noise <= 4 && edge < .448) {
    return choose(
      'blur',
      'Nét mềm',
      'Core làm rõ các đường viền còn thấy được và giới hạn mức tăng nét.',
    );
  }
  if (noise <= 2 &&
      edge >= .545 &&
      span >= 90 &&
      median >= 44 &&
      median <= 216 &&
      redBlue.abs() < 33) {
    return choose(
      'clear',
      'Nét đã rõ',
      'Đường viền đã rõ và ít nhiễu, Core giữ chi tiết gốc và chỉ căn kích thước.',
      skip: true,
    );
  }
  final reason = !tone
      ? 'Nhiều vùng gần đen hoặc trắng. Core giữ nguyên tông và chỉ làm nét nhẹ.'
      : noise >= 8 || density > .3
      ? 'Ảnh có nhiều hạt hoặc chi tiết nhỏ. Core hạn chế tăng nét để tránh làm nổi chấm.'
      : detail >= 75
      ? 'Đường viền hơi mềm. Core làm rõ nhẹ các nét còn thấy được.'
      : tails > .2 || span >= 200
      ? 'Độ tương phản đã cao. Core hạn chế tăng nét ở các đường viền.'
      : 'Core làm rõ đường nét vừa phải để giữ bề mặt ảnh tự nhiên.';
  return choose('balanced', 'Cân bằng', reason);
}

/// Source and render must use the same dimensions and pixel alignment.
/// Exclude padding and any framing from this check.
Check90 judge90(Uint8List source, Uint8List render, int w, int h, Plan90 plan) {
  if (w < 1 ||
      h < 1 ||
      source.length != 4 * w * h ||
      render.length != source.length) {
    throw ArgumentError('Hai ảnh kiểm tra cần cùng kích thước.');
  }
  final step = max(1, sqrt(w * h / 120000).ceil());
  final inset = min(w, h) > 4 ? 2 : 0;
  int n = 0,
      clip = 0,
      halo = 0,
      edges = 0,
      flat = 0,
      e0 = 0,
      e1 = 0,
      drift = 0,
      chroma = 0;
  double f0 = 0, f1 = 0;
  for (int y = inset; y < h - inset; y += step) {
    for (
      int x = inset + y * 13 % step, i = y * w + x;
      x < w - inset;
      x += step, i += step
    ) {
      final a = _luma(source, i), b = _luma(render, i), k = i * 4;
      n++;
      drift += (b - a).abs();
      if ((a >= 8 && b <= 2) || (a <= 247 && b >= 253)) clip++;
      final r = render[k] - source[k],
          g = render[k + 1] - source[k + 1],
          v = render[k + 2] - source[k + 2];
      chroma += max(max(r, g), v) - min(min(r, g), v);
      if (inset == 0) continue;
      final l = _luma(source, i - 2),
          q = _luma(source, i + 2),
          t = _luma(source, i - 2 * w),
          d = _luma(source, i + 2 * w);
      final gx = (l - q).abs(), gy = (t - d).abs();
      final hi = max(max(max(l, q), max(t, d)), a);
      final lo = min(min(min(l, q), min(t, d)), a);
      if (hi - lo <= 16) {
        final orig =
            _luma(source, i - 1) +
            _luma(source, i + 1) +
            _luma(source, i - w) +
            _luma(source, i + w);
        final dest =
            _luma(render, i - 1) +
            _luma(render, i + 1) +
            _luma(render, i - w) +
            _luma(render, i + w);
        f0 += min(16.0, (a - orig * .25).abs());
        f1 += min(16.0, (b - dest * .25).abs());
        flat++;
      }
      if (max(gx, gy) < 36) continue;
      final j = gx >= gy ? 2 : 2 * w;
      final s = gx >= gy ? l : t,
          z = gx >= gy ? q : d,
          sl = _luma(render, i - j),
          sr = _luma(render, i + j);
      final before = max(0, max(a - max(s, z), min(s, z) - a));
      final after = max(0, max(b - max(sl, sr), min(sl, sr) - b));
      if (after - before >= 6) halo++;
      e0 += (s - z).abs();
      e1 += (sl - sr).abs();
      edges++;
    }
  }
  final edgeGain = e1 / max(1, e0),
      lumaShift = drift / max(1, n),
      chromaShift = chroma / max(1, n);
  final metrics = <String, num>{
    'samples': n,
    'clipped': clip / max(1, n),
    'halos': halo / max(1, edges),
    'grainBefore': f0 / max(1, flat),
    'grainAfter': f1 / max(1, flat),
    'edgeGain': edgeGain,
    'lumaShift': lumaShift,
    'chromaShift': chromaShift,
    'edgeSamples': edges,
    'flatSamples': flat,
  };
  final cast = plan.tone && plan.redBlue.abs() > 33;
  final risks = <(double, String)>[
    (clip / max(3, .0012 * n), 'Vùng cháy sáng hoặc mất chi tiết tối tăng.'),
    (halo / max(6, .020 * edges), 'Quầng ở đường viền tăng.'),
    (
      flat >= 64 ? max(0.0, f1 - f0) / (.65 * flat + .15 * f0) : 0.0,
      'Hạt nổi lên ở vùng phẳng.',
    ),
    (
      edges >= 64 ? (edgeGain - 1).abs() / (edgeGain > 1 ? .30 : .22) : 0.0,
      'Tương phản đường viền thay đổi quá nhiều.',
    ),
    (lumaShift / (cast ? 26 : 19), 'Độ sáng lệch nhiều so với nguồn.'),
    (chromaShift / (cast ? 112 : 25), 'Màu lệch nhiều so với nguồn.'),
  ];
  final worst = risks.reduce((a, b) => b.$1 > a.$1 ? b : a);
  return Check90(
    retry: worst.$1 > 1,
    score: worst.$1,
    reason: worst.$1 > 1 ? worst.$2 : 'Trong giới hạn kiểm tra.',
    metrics: Map.unmodifiable(metrics),
  );
}

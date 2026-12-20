import 'dart:math' as math;
import 'dart:typed_data';

import 'base.dart';
import 'edge.dart';
import 'guard.dart';

/// All dimensions are post-orientation. The working raster, AI handoff,
/// content rectangle and PNG frame have separate lifetimes.
class Geometry100 {
  const Geometry100(
    this.u,
    this.v,
    this.aw,
    this.ah,
    this.w,
    this.h,
    this.fw,
    this.fh,
  );
  final int u, v, aw, ah, w, h, fw, fh;
}

Geometry100 geometry100(int W, int H, bool qhd) {
  if (W <= 0 || H <= 0) {
    throw ArgumentError('Kích thước ảnh không hợp lệ.');
  }
  final long = qhd ? 2560 : 1920, short = qhd ? 1440 : 1080;
  final fw = W >= H ? long : short, fh = W >= H ? short : long;
  final k = math.min(fw / W, fh / H);
  final small = math.min(1.0, 1440 / math.max(W, H));
  final pre = math.min(1.0, math.max(small, k));
  final aw = (W * small).round(), ah = (H * small).round();
  if (math.min(aw, ah) < 3) {
    throw ArgumentError('Ảnh quá hẹp để phân tích.');
  }
  return Geometry100(
    (W * pre).round(),
    (H * pre).round(),
    aw,
    ah,
    math.max(1, (W * k).round()),
    math.max(1, (H * k).round()),
    fw,
    fh,
  );
}

class Restored100 {
  const Restored100(
    this.pixels,
    this.plan,
    this.note,
    this.first,
    this.last,
    this.retried,
    this.fallback,
    this.mix,
  );
  final Uint8List pixels;
  final Plan90 plan;
  final String note;
  final Check90 first, last;
  final bool retried, fallback;
  final double mix;
}

Uint8List source100(Uint8List raw, Geometry100 g) {
  if (raw.length != g.u * g.v * 4) {
    throw ArgumentError('Sai kích thước nguồn RGBA8.');
  }
  if (g.u == g.aw && g.v == g.ah) {
    return Uint8List.fromList(raw);
  }
  return align07(raw, g.u, g.v, g.aw, g.ah);
}

Restored100 runCore100(
  Uint8List raw,
  Geometry100 g, {
  int? detail,
  bool? tone,
  double? strength,
  int? style,
}) {
  if (raw.length != 4 * g.u * g.v) {
    throw ArgumentError('Sai kích thước nguồn RGBA8.');
  }
  final auto =
      detail == null && tone == null && strength == null && style == null;
  final same = g.aw == g.u && g.ah == g.v;
  final measured = classify90(same ? raw : source100(raw, g), g.aw, g.ah);
  var p = auto
      ? measured
      : measured.copyWith(
          detail: detail,
          style: style,
          tone: tone,
          strength: strength,
          skip: false,
        );
  if (!const [.55, 1.0, 1.35].contains(p.strength) ||
      p.detail < 0 ||
      p.detail > 150 ||
      p.style < 0 ||
      p.style > 1) {
    throw ArgumentError('Thông số nằm ngoài khoảng cho phép.');
  }
  if (p.skip) {
    final identity = judge90(raw, raw, g.u, g.v, p);
    return Restored100(
      align07(raw, g.u, g.v, g.w, g.h),
      p,
      p.reason,
      identity,
      identity,
      false,
      false,
      1,
    );
  }
  final base = process06(raw, g.u, g.v, p.strength, p.tone);
  final fields = structure83(base.base, g.u, g.v, base.noise, p.style);
  Uint8List render(int gain) =>
      adjust83(base.base, fields.field, fields.boost, gain);
  var current = render(p.detail);
  final first = judge90(raw, current, g.u, g.v, p);
  var last = first;
  var mix = 1.0;
  var fallback = false;
  final retry = auto && first.retry;
  if (retry) {
    // Only one retry. Start from the same unsharpened base.
    p = p.copyWith(detail: 5 * (p.detail * .7 / 5).round());
    mix = math.min(.65, .85 / first.score);
    current = render(p.detail);
    for (int i = 0; i < current.length; i += 4) {
      for (int k = i; k < i + 3; k++) {
        current[k] = (raw[k] + mix * (current[k] - raw[k])).round();
      }
    }
    last = judge90(raw, current, g.u, g.v, p);
    if (last.retry) {
      current = raw;
      mix = 0;
      fallback = true;
      p = p.copyWith(detail: 0);
    }
  }
  final note = fallback
      ? 'Đã giữ ảnh gốc sau hai lần kiểm tra. ${last.reason}'
      : retry
      ? '${first.reason} Đã giảm mức xử lý một lần.'
      : auto
      ? '${p.reason} ${base.action}'.trim()
      : first.retry
      ? 'Chỉnh tay. ${first.reason}'
      : 'Đã áp dụng tùy chỉnh.';
  return Restored100(
    align07(current, g.u, g.v, g.w, g.h),
    p,
    note,
    first,
    last,
    retry,
    fallback,
    mix,
  );
}

/// Apply only a bounded change relative to the unprocessed source. Never
/// feed a rendered image, the PNG border or manual adjustments into AI.
Uint8List? fuse100(
  Uint8List core,
  Uint8List aiSource,
  Uint8List aiOutput,
  Geometry100 g,
  String id,
) {
  final n = 4 * g.w * g.h;
  if (!const ['sr', 'dn', 'deb'].contains(id) ||
      core.length != n ||
      aiSource.length != 4 * g.aw * g.ah ||
      aiOutput.length != (id == 'sr' ? n : aiSource.length)) {
    throw ArgumentError('Kích thước dữ liệu AI không khớp.');
  }
  final a = align07(aiSource, g.aw, g.ah, g.w, g.h);
  final b = id == 'sr' ? aiOutput : align07(aiOutput, g.aw, g.ah, g.w, g.h);
  final result = Uint8List.fromList(core);
  final weight = id == 'dn'
      ? .30
      : id == 'deb'
      ? .32
      : .22;
  var any = false;
  for (int i = 0; i < n; i += 4) {
    for (int j = i; j < i + 3; j++) {
      final d = b[j] - a[j];
      final change = (d * weight / (1 + d.abs() / 36) + .5).floor();
      if (change != 0) {
        final low = math.min(3, core[j]), high = math.max(252, core[j]);
        result[j] = (core[j] + change).clamp(low, high);
        if (result[j] != core[j]) {
          any = true;
        }
      }
    }
  }
  if (!any) {
    return null;
  }
  final p = classify90(core, g.w, g.h).copyWith(tone: false);
  return judge90(core, result, g.w, g.h, p).retry ? null : result;
}

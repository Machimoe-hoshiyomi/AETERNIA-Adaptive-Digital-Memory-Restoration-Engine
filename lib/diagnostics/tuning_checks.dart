// 40 tình huống cố định cho v0.4. Ảnh sạch chỉ dùng để chấm kết quả.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../core/restoration.dart';
import 'denoise_checks.dart' show sampleScene;

class TuningCase {
  const TuningCase(this.group, this.name, this.note, this.passed,
      this.before, this.after, this.maeBefore, this.maeAfter);
  final String group;
  final String name;
  final String note;
  final bool passed;
  final Uint8List before;
  final Uint8List after;
  final double maeBefore;
  final double maeAfter;
}

const _w = 192;
const _h = 128;
const _groups = [
  'Hỗn hợp', 'Hạt màu', 'Đốm', 'Nét mảnh',
  'Thiếu sáng', 'Phai tương phản', 'Ám ấm', 'Ảnh sạch',
];

int _clip(int v) => v.clamp(0, 255).toInt();

int _reference(int g, int k, int x, int y) {
  if (g == 3 || (g == 7 && k == 2)) {
    if (x < 96) return x % 12 == 0 ? 0xe2e2e2 : 0x282828;
    return (x ~/ 12).isEven ? 0xca3a3a : 0x327038;
  }
  if (g == 7 && k == 1) return 0x808080;
  if (g == 7 && k == 3) return (x + y < 156) ? 0x000000 : 0xffffff;
  if (g == 7 && k == 4) return (y ~/ 16).isEven ? 0x3c829e : 0xd2a658;
  // Gam xám ở chân ảnh để kiểm tra tương phản, sắc trắng và dải sáng.
  if (g >= 4 && g < 7 && y >= 96) {
    final level = 24 + (x ~/ 24) * 29;
    return level * 65793;
  }
  return sampleScene(x, y);
}

TuningCase _one(int g, int k) {
  final image = img.Image(width: _w, height: _h);
  final grain = 8 + 4 * k;
  final factor = 50 + 6 * k;
  final tint = 10 + 5 * k;
  var seed = 1009 + 197 * g + 113 * k;
  int next(int bound) {
    seed = (seed * 48271) % 2147483647;
    return seed % bound;
  }

  int jitter() => next(2 * grain + 1) - grain;
  int transform(int v) {
    if (g == 4) return (v * factor + 50) ~/ 100;
    if (g == 5) return ((v - 128) * factor + 12850) ~/ 100;
    return v;
  }

  var err0 = 0;
  for (var y = 0; y < _h; y++) {
    for (var x = 0; x < _w; x++) {
      final color = _reference(g, k, x, y);
      final r = color >> 16;
      final green = (color >> 8) & 255;
      final b = color & 255;
      final delta = (g == 0 || g == 3) ? jitter() : 0;
      var rr = _clip(transform(r) + delta + (g == 1 ? jitter() : 0) + (g == 6 ? tint : 0));
      var gg = _clip(transform(green) + delta + (g == 1 ? jitter() : 0));
      var bb = _clip(transform(b) + delta + (g == 1 ? jitter() : 0) - (g == 6 ? tint : 0));
      if ((g == 0 || g == 2) && next(100) < 2 + k) {
        rr = next(2) * 255;
        gg = rr;
        bb = rr;
      }
      image.setPixelRgb(x, y, rr, gg, bb);
      err0 += (r - rr).abs() + (green - gg).abs() + (b - bb).abs();
    }
  }
  final result = restorePreviewSync(img.encodePng(image),
      recoverTone: (g >= 4 && g <= 6) || (g == 7 && k == 1));
  final out = img.decodePng(result.after);
  if (out == null || out.width != _w || out.height != _h) {
    throw StateError('Ảnh sau xử lý không đúng kích thước.');
  }
  var err1 = 0;
  var maxError = 0;
  for (var y = 0; y < _h; y++) {
    for (var x = 0; x < _w; x++) {
      final color = _reference(g, k, x, y);
      final px = out.getPixel(x, y);
      final a = ((color >> 16) - px.r.toInt()).abs();
      final b = (((color >> 8) & 255) - px.g.toInt()).abs();
      final c = ((color & 255) - px.b.toInt()).abs();
      err1 += a + b + c;
      maxError = math.max(maxError, math.max(a, math.max(b, c)));
    }
  }

  final passed = g == 7
      ? maxError == 0
      : err1 * 10 <= err0 * 9 && err0 > 0 && (g != 3 || maxError <= grain);
  final name = [
    '±$grain và ${k + 2}% đốm', '±$grain mỗi kênh', '${k + 2}% điểm ảnh',
    'Nét 1 px, hạt ±$grain', 'Còn $factor% độ sáng', 'Còn $factor% tương phản',
    'Đỏ +$tint, xanh lam −$tint',
    ['Phong cảnh', 'Xám đều', 'Biên màu', 'Trắng đen', 'Dải màu'][k],
  ][g];
  final note = g == 7
      ? 'Ảnh sạch phải giữ nguyên mọi pixel. Sai lệch lớn nhất là $maxError mức.'
      : 'Yêu cầu giảm MAE ít nhất 10%.' +
          (g == 3 ? ' Lệch tối đa $maxError mức trên giới hạn $grain.' : '');
  const n = _w * _h * 3;
  return TuningCase(_groups[g], name, note, passed, result.before,
      result.after, err0 / n, err1 / n);
}

List<TuningCase> runTuningChecks() => [
  for (var group = 0; group < _groups.length; group++)
    for (var index = 0; index < 5; index++) _one(group, index),
];

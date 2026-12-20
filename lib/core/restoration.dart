// AETERNIA v0.4 • Xử lý bản xem trước RGB trong bộ nhớ.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv.dart' as cv;

import 'adaptive_denoise.dart';
import 'image_quality_analyzer.dart';

class RestorationPreview {
  const RestorationPreview(this.before, this.after, this.width, this.height,
      this.noiseLevel, this.impulses, this.exposureGain, this.contrastGain,
      this.colorShift);

  final Uint8List before;
  final Uint8List after;
  final int width;
  final int height;
  final int noiseLevel;
  final int impulses;
  final double exposureGain;
  final double contrastGain;
  final double colorShift;
}

Future<RestorationPreview> restorePreview(
  Uint8List data, {
  double strength = 1.0,
  bool recoverTone = false,
}) => Isolate.run(() => restorePreviewSync(data,
    strength: strength, recoverTone: recoverTone));

/// Giữ riêng hai PNG cùng hướng và kích thước cho thanh so sánh.
/// Dùng trong isolate với ảnh xem trước đã giới hạn kích thước.
RestorationPreview restorePreviewSync(
  Uint8List data, {
  double strength = 1.0,
  bool recoverTone = false,
}) {
  if (data.isEmpty || data.length > 14 * 1024 * 1024) {
    throw const FormatException('Chọn ảnh xem trước không quá 14 MiB.');
  }
  if (!strength.isFinite || strength <= 0 || strength > 1.35) {
    throw ArgumentError('Cường độ phải lớn hơn 0 và tối đa 1.35.');
  }
  // Kiểm tra kích thước trước khi cấp phát Mat, cả khi gọi trực tiếp.
  final decoder = img.findDecoderForData(data);
  if (decoder == null || (decoder is! img.JpegDecoder &&
      decoder is! img.PngDecoder && decoder is! img.WebPDecoder)) {
    throw const FormatException('Chọn ảnh JPEG, PNG hoặc WebP tĩnh.');
  }
  final info = decoder.startDecode(data);
  if (info == null || info.width < 3 || info.height < 3 ||
      info.width > 1440 || info.height > 1440 || info.numFrames > 1) {
    throw const FormatException('Cần ảnh tĩnh có mỗi cạnh từ 3 đến 1.440 pixel.');
  }
  final mat = cv.imdecode(data, cv.IMREAD_COLOR);
  try {
    final w = mat.cols;
    final h = mat.rows;
    if (mat.isEmpty || w < 3 || h < 3 || w > 1440 || h > 1440) {
      throw const FormatException('Cần ảnh JPEG hoặc PNG đã thu nhỏ, mỗi cạnh 3–1440 px.');
    }
    final pixels = mat.data;
    final q = measureBgr(pixels, w, h);
    final (ok, before) = cv.imencode('.png', mat);
    if (!ok || before.isEmpty) throw StateError('Không tạo được ảnh đối chứng.');
    final range = denoiseRange(q.noiseMedian, strength: strength);
    final hits = filterBgr(pixels, w, h, range, q.noiseMedian);
    final tone = recoverTone
        ? _treatTone(pixels, strength)
        : const _Tone(1.0, 1.0, 0.0);
    final (saved, after) = cv.imencode('.png', mat);
    if (!saved || after.isEmpty) throw StateError('Không tạo được ảnh kết quả.');
    return RestorationPreview(before, after, w, h, q.noiseMedian, hits,
        tone.gain, tone.contrast, tone.shift);
  } finally {
    mat.dispose();
  }
}

class _Tone {
  const _Tone(this.gain, this.contrast, this.shift);
  final double gain;
  final double contrast;
  final double shift;
}

// Ước lượng lệch màu từ vùng gần trung tính ở nhiều mức sáng.
// Không suy ra ám vàng chỉ dựa trên trung bình đỏ trừ xanh lam toàn ảnh.
_Tone _treatTone(Uint8List p, double strength) {
  final hist = List<int>.filled(256, 0);
  final cast = List<int>.filled(257, 0);
  final bands = List<int>.filled(4, 0);
  var candidates = 0;
  var sum = 0;
  final n = p.length ~/ 3;
  for (var i = 0; i < p.length; i += 3) {
    final b = p[i];
    final g = p[i + 1];
    final r = p[i + 2];
    final y = (77 * r + 150 * g + 29 * b + 128) >> 8;
    hist[y]++;
    sum += y;
    final diff = r - b;
    if (y >= 24 && y <= 232 && diff.abs() <= 112 &&
        (r + b - 2 * g).abs() <= 14) {
      cast[diff + 128]++;
      bands[y >> 6]++;
      candidates++;
    }
  }
  final low = _rank(hist, n, 2);
  final high = _rank(hist, n, 98);
  final span = high - low;
  final mid = sum / n;
  if (span < 35) return const _Tone(1.0, 1.0, 0.0);
  final dim = high < 192 && low < 24 && mid < 112;
  final faded = !dim && low > 22 && high < 235 && span < 172 &&
      mid > 72 && mid < 185;
  final gain = dim ? math.min(1.65, 232 / high) : 1.0;
  final contrast = faded ? math.min(1.7, 214 / span) : 1.0;
  var shift = 0.0;
  var supported = 0;
  for (final v in bands) {
    if (v > n * 0.012) supported++;
  }
  if (!dim && !faded && supported >= 2 && candidates >= n * 0.08) {
    final median = _rank(cast, candidates, 50) - 128;
    final spread = _rank(cast, candidates, 75) - _rank(cast, candidates, 25);
    if (median >= 14 && median <= 76 && spread <= 50) {
      shift = math.min(32.0, median * 0.43);
    }
  }

  // Mức mạnh chỉ tăng phạm vi lọc hạt, giới hạn hiệu chỉnh màu ở mức cân bằng.
  final amount = math.min(1.0, strength);
  final gainUsed = 1.0 + (gain - 1.0) * amount;
  final contrastUsed = 1.0 + (contrast - 1.0) * amount;
  final shiftUsed = shift * amount;
  if (gainUsed != 1.0 || contrastUsed != 1.0 || shiftUsed != 0.0) {
    // Bảng tra cứu theo kênh, hạn chế tính số thực trong vòng lặp theo pixel.
    final lut = Uint8List(768);
    for (var c = 0; c < 3; c++) {
      for (var v = 0; v < 256; v++) {
        final adjusted = (v + (1 - c) * shiftUsed) * gainUsed;
        final out = (adjusted - 128) * contrastUsed + 128;
        lut[c * 256 + v] = out.round().clamp(0, 255).toInt();
      }
    }
    for (var i = 0; i < p.length; i += 3) {
      p[i] = lut[p[i]];
      p[i + 1] = lut[256 + p[i + 1]];
      p[i + 2] = lut[512 + p[i + 2]];
    }
  }
  return _Tone(gainUsed, contrastUsed, shiftUsed);
}

int _rank(List<int> histogram, int total, int percent) {
  var rank = (total * percent + 99) ~/ 100;
  for (var i = 0; i < histogram.length; i++) {
    rank -= histogram[i];
    if (rank <= 0) return i;
  }
  throw StateError('Histogram thiếu dữ liệu.');
}

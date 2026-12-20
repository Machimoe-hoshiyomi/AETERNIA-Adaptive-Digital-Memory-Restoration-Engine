// AETERNIA Core v0.4 — khử đốm đơn lẻ và hạt nhỏ trên ảnh màu 8-bit.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opencv_dart/opencv.dart' as cv;

import 'image_quality_analyzer.dart';

class DenoiseResult {
  const DenoiseResult(this.png, this.quality, this.impulses, this.colorRange);

  /// PNG RGB mới, không mang theo metadata hay kênh alpha của ảnh nguồn.
  final Uint8List png;
  final ImageQuality quality;
  final int impulses;

  /// Ngưỡng chênh lệch màu của bộ lọc hạt. 0 nghĩa là bỏ qua bước này.
  final int colorRange;
}

/// Dùng trên Android. Không ghi tệp và không chuyển Mat qua isolate.
Future<DenoiseResult> denoisePhoto(Uint8List encoded) =>
    Isolate.run(() => denoisePhotoSync(encoded));

/// Dùng khi đã ở trong isolate xử lý ảnh.
DenoiseResult denoisePhotoSync(Uint8List encoded) {
  if (encoded.isEmpty) throw const FormatException('Dữ liệu ảnh rỗng.');
  final mat = cv.imdecode(encoded, cv.IMREAD_COLOR);
  try {
    if (mat.isEmpty) throw const FormatException('Không giải mã được ảnh.');
    final pixels = mat.data;
    final w = mat.cols;
    final h = mat.rows;
    final quality = measureBgr(pixels, w, h);
    final range = denoiseRange(quality.noiseMedian);
    final count = filterBgr(pixels, w, h, range, quality.noiseMedian);
    final (ok, bytes) = cv.imencode('.png', mat);
    if (!ok || bytes.isEmpty) throw StateError('Không mã hóa được PNG.');
    return DenoiseResult(bytes, quality, count, range);
  } finally {
    mat.dispose();
  }
}

// Chọn trên 72 cấu hình khử nhiễu. Mức nhẹ thu hẹp cửa sổ màu.
// Không khuếch đại khi chỉ số quá thấp để phân biệt hạt với chi tiết.
int denoiseRange(int level, {double strength = 1.0}) {
  if (level < 4) return 0;
  final base = math.min(72, 5 * level + 8);
  return (base * strength).round().clamp(1, 90).toInt();
}

/// Chỉ dùng trên bộ đệm làm việc BGR 8-bit, không truyền dữ liệu gốc vào.
int filterBgr(Uint8List pixels, int w, int h, int range, int noiseLevel) {
  if (w < 3 || h < 3 || pixels.length != w * h * 3 || range < 0 || range > 90) {
    throw ArgumentError('Thông số lọc BGR không hợp lệ.');
  }
  final stride = w * 3;
  final offsets = <int>[
    -stride - 3, -stride, -stride + 3, -3, 3,
    stride - 3, stride, stride + 3,
  ];
  final stage = Uint8List.fromList(pixels);
  final samples = List<int>.filled(8, 0);
  var count = 0;

  // Đọc lân cận từ cùng một bản gốc để tránh lan truyền lỗi theo hướng quét.
  // Không sửa đường viền ngoài cùng. Giữ điểm có ít nhất hai láng giềng cùng sáng/tối,
  // ví dụ dây điện, nét chữ hoặc cạnh khung ảnh.
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final p = (y * w + x) * 3;
      final dark = pixels[p] <= 8 && pixels[p + 1] <= 8 && pixels[p + 2] <= 8;
      final light = pixels[p] >= 247 && pixels[p + 1] >= 247 && pixels[p + 2] >= 247;
      if (!dark && !light) continue;
      var matches = 0;
      for (var k = 0; k < 8; k++) {
        final j = p + offsets[k];
        final sum = pixels[j] + pixels[j + 1] + pixels[j + 2];
        // Bảo vệ nét mảnh bị nhiễu: hai điểm cùng hướng ở hai phía
        // có thể khác cường độ nhưng vẫn thuộc cùng một nét.
        if (k < 4 && ((dark && sum <= 180) || (light && sum >= 585))) {
          final opposite = p - offsets[k];
          final across = pixels[opposite] + pixels[opposite + 1] + pixels[opposite + 2];
          if ((dark && across <= 180) || (light && across >= 585)) {
            matches = 2;
            break;
          }
        }
        if ((dark && sum <= 108) || (light && sum >= 657)) {
          matches++;
          if (matches > 1) break;
        }
      }
      if (matches > 1) continue;
      for (var c = 0; c < 3; c++) {
        for (var k = 0; k < 8; k++) {
          samples[k] = pixels[p + offsets[k] + c];
        }
        samples.sort();
        stage[p + c] = (samples[3] + samples[4] + 1) >> 1;
      }
      count++;
    }
  }

  // Một vài điểm trắng / đen trên ảnh lớn có thể là chi tiết thật.
  // Không thay khi mật độ ứng viên rất thấp.
  if (count > 0 && w * h > 10000 && count * 1500 < w * h) {
    stage.setAll(0, pixels);
    count = 0;
  }
  if (count > 0) pixels.setAll(0, stage);
  // Đốm dày có thể đẩy chỉ số hạt lên cao. Đo lại sau bước khử đốm.
  if (range > 0 && count * 100 > w * h &&
      measureBgr(stage, w, h).noiseMedian < 4) return count;
  if (range == 0) return count;
  // Hạt liên tục: trung bình có trọng số trên vùng màu gần giống.
  // So từng kênh giúp tách hai vùng màu có cùng độ sáng.
  final centerWeight = range;
  // Khi hạt nặng, không nhầm mọi dao động lớn với đường biên.
  final edgeLimit = (noiseLevel * 2 + 4).clamp(36, 54).toInt();
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final p = (y * w + x) * 3;
      final b = stage[p];
      final g = stage[p + 1];
      final r = stage[p + 2];
      var sb = b * centerWeight;
      var sg = g * centerWeight;
      var sr = r * centerWeight;
      var total = centerWeight;
      var used = 0;
      var peak = 0;
      for (var k = 0; k < 8; k++) {
        final j = p + offsets[k];
        final db = (stage[j] - b).abs();
        final dg = (stage[j + 1] - g).abs();
        final dr = (stage[j + 2] - r).abs();
        final distance = math.max(db, math.max(dg, dr));
        peak = math.max(peak, distance);
        if (distance >= range) continue;
        final weight = range - distance;
        sb += weight * stage[j];
        sg += weight * stage[j + 1];
        sr += weight * stage[j + 2];
        total += weight;
        used++;
      }
      if (used < 3) continue;
      // Giảm trộn tại biên kể cả khi vẫn còn đủ hàng xóm gần màu.
      if (peak > edgeLimit) {
        final keep = total * 5;
        sb += b * keep;
        sg += g * keep;
        sr += r * keep;
        total += keep;
      }
      final half = total >> 1;
      pixels[p] = (sb + half) ~/ total;
      pixels[p + 1] = (sg + half) ~/ total;
      pixels[p + 2] = (sr + half) ~/ total;
    }
  }
  return count;
}

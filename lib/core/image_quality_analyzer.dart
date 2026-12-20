// AETERNIA Core v0.2 — đo ảnh 8-bit, không chỉnh sửa ảnh đầu vào.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opencv_dart/opencv.dart' as cv;

/// Các phép đo mô tả ảnh. Không suy ra độ mờ hay ố vàng chỉ từ một số đo.
/// So sánh các phiên bản của cùng một ảnh ở cùng độ phân giải.
final class ImageQuality {
  const ImageQuality({
    required this.width,
    required this.height,
    required this.meanLuma,
    required this.contrastSpan,
    required this.laplacianVariance,
    required this.noiseMedian,
    required this.redMinusBlue,
  });

  final int width;
  final int height;

  /// Độ sáng trung bình trên thang 0..255.
  final double meanLuma;

  /// Khoảng mức sáng P95 - P05, giảm ảnh hưởng của điểm quá sáng/tối.
  final int contrastSpan;

  /// Phương sai Laplacian 4 hướng. Cả nhiễu và cạnh sắc đều có thể làm tăng.
  final double laplacianVariance;

  /// Trung vị trị tuyệt đối của sai phân chéo 2x2. Kết cấu cũng có thể làm tăng.
  final int noiseMedian;

  /// Trung bình R - B. Giá trị dương cũng có thể do màu thật của cảnh.
  final double redMinusBlue;
}

/// Gọi từ Flutter với dữ liệu ảnh nén. Chỉ trả về số đo, không truyền Mat
/// giữa các isolate. OpenCV giải mã ở độ phân giải gốc, bỏ kênh alpha.
Future<ImageQuality> analyzeImage(Uint8List encoded) =>
    Isolate.run(() => analyzeImageSync(encoded));

/// Dùng cho xử lý theo lô bên trong một isolate đã có sẵn.
ImageQuality analyzeImageSync(Uint8List encoded) {
  if (encoded.isEmpty) {
    throw const FormatException('Dữ liệu ảnh rỗng.');
  }
  final src = cv.imdecode(encoded, cv.IMREAD_COLOR);
  try {
    if (src.isEmpty || src.cols < 3 || src.rows < 3) {
      throw const FormatException('Không đọc được ảnh hoặc ảnh nhỏ hơn 3x3.');
    }
    return measureBgr(src.data, src.cols, src.rows);
  } finally {
    src.dispose();
  }
}

/// Phân tích trực tiếp vùng nhớ BGR liên tục, không giải mã ảnh lần hai.
/// Bộ đệm chỉ được đọc trong lúc hàm chạy, không giữ tham chiếu tới Mat.
ImageQuality measureBgr(Uint8List bgr, int width, int height) {
  if (width < 3 || height < 3) {
    throw const FormatException('Cần ảnh từ 3x3 pixel.');
  }
  if (bgr.length != width * height * 3) {
    throw const FormatException('Cần dữ liệu BGR 8-bit, ba kênh liên tục.');
  }

  final tones = List<int>.filled(256, 0);
  final differences = List<int>.filled(511, 0);
  // Ba hàng luân phiên giúp tránh tạo thêm một ảnh xám toàn kích thước.
  final rows = List.generate(3, (_) => Uint8List(width));
  var sumY = 0;
  var sumRB = 0;
  var sumLap = 0;
  var sumLap2 = 0;
  var i = 0;

  for (var y = 0; y < height; y++) {
    final bottom = rows[y % 3];
    for (var x = 0; x < width; x++) {
      final b = bgr[i++];
      final g = bgr[i++];
      final r = bgr[i++];
      final luma = (77 * r + 150 * g + 29 * b + 128) >> 8;
      bottom[x] = luma;
      tones[luma]++;
      sumY += luma;
      sumRB += r - b;
    }
    if (y < 2) continue;
    final top = rows[(y - 2) % 3];
    final mid = rows[(y - 1) % 3];
    for (var x = 1; x < width - 1; x++) {
      final lap = mid[x - 1] + mid[x + 1] + top[x] + bottom[x] - 4 * mid[x];
      sumLap += lap;
      sumLap2 += lap * lap;
      final diff = mid[x] - mid[x + 1] - bottom[x] + bottom[x + 1];
      differences[diff.abs()]++;
    }
  }
  final n = width * height;
  final interior = (width - 2) * (height - 2);
  final avgLap = sumLap / interior;
  return ImageQuality(
    width: width,
    height: height,
    meanLuma: sumY / n,
    contrastSpan: _quantile(tones, n, 95) - _quantile(tones, n, 5),
    laplacianVariance: math.max(0.0, sumLap2 / interior - avgLap * avgLap),
    noiseMedian: _quantile(differences, interior, 50),
    redMinusBlue: sumRB / n,
  );
}

// Phân vị theo hạng gần nhất, đánh số từ 1.
int _quantile(List<int> counts, int total, int percent) {
  var remaining = (total * percent + 99) ~/ 100;
  for (var i = 0; i < counts.length; i++) {
    remaining -= counts[i];
    if (remaining <= 0) return i;
  }
  throw StateError('Histogram không đủ mẫu.');
}

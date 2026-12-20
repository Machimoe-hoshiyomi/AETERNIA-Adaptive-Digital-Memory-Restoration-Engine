// AETERNIA — Kiểm tra OpenCV ngay trên Android.
// Đặt file này cạnh lib/main.dart, chạy từ thư mục gốc dự án:
// flutter run -d emulator-5554 lib/opencv_smoke.dart
// Chạy lại flutter run -d emulator-5554 để dùng ứng dụng bình thường.

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsFlutterBinding;
import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv.dart' as cv;

import 'main.dart' as app;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  app.main();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    debugPrint('[AETERNIA] OpenCV START');
    try {
      _verifyMedianFilter();
      debugPrint('[AETERNIA] OpenCV PASS | 2/2 repaired | 61/61 unchanged');
    } catch (error, stack) {
      debugPrint('[AETERNIA] OpenCV FAIL | $error');
      debugPrintStack(stackTrace: stack);
    }
  });
}

// Hai mảng màu có ranh giới thẳng. Lọc trung vị 3x3 phải giữ nguyên
// ranh giới và thay hai điểm nhiễu đơn lẻ bằng màu của vùng xung quanh.
(int, int, int) _referenceRgb(int x) =>
    x < 4 ? (90, 60, 35) : (205, 175, 130);

void _verifyMedianFilter() {
  const width = 9;
  const height = 7;
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (r, g, b) = _referenceRgb(x);
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  image.setPixelRgb(2, 3, 255, 255, 255);
  image.setPixelRgb(6, 3, 0, 0, 0);

  final input = cv.imdecode(img.encodePng(image), cv.IMREAD_COLOR);
  try {
    if (input.isEmpty || input.cols != width || input.rows != height) {
      throw StateError('OpenCV không giải mã được ảnh PNG 9 x 7.');
    }
    // IMREAD_COLOR cho ma trận 8-bit, 3 kênh. Kiểm tra cả ba kênh
    // tại hai điểm lỗi trên ảnh đã được OpenCV giải mã.
    final bytes = input.data;
    for (var c = 0; c < 3; c++) {
      if (bytes[(3 * width + 2) * 3 + c] != 255 ||
          bytes[(3 * width + 6) * 3 + c] != 0) {
        throw StateError('Hai điểm nhiễu đầu vào không đúng giá trị.');
      }
    }
    final filtered = cv.medianBlur(input, 3);
    try {
      final (ok, png) = cv.imencode('.png', filtered);
      if (!ok || png.isEmpty) {
        throw StateError('OpenCV không mã hóa được PNG.');
      }
      final result = img.decodePng(png);
      if (result == null || result.width != width || result.height != height) {
        throw StateError('Ảnh PNG đầu ra sai kích thước hoặc không đọc được.');
      }
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final pixel = result.getPixel(x, y);
          final (r, g, b) = _referenceRgb(x);
          if (pixel.r != r || pixel.g != g || pixel.b != b) {
            throw StateError(
              'Pixel ($x, $y) cần RGB ($r, $g, $b), '
              'nhận (${pixel.r}, ${pixel.g}, ${pixel.b}).',
            );
          }
        }
      }
    } finally {
      filtered.dispose();
    }
  } finally {
    input.dispose();
  }
}

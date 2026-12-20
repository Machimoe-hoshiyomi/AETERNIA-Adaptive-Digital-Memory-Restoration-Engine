// Mẫu tổng hợp để đo sai số khi biết ảnh sạch. Không cần mạng, tệp hay ảnh cá nhân.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../core/adaptive_denoise.dart';

class DenoiseCase {
  const DenoiseCase(this.name, this.note, this.before, this.after,
      this.maeBefore, this.maeAfter, this.impulses, this.noiseLevel, this.passed);

  final String name;
  final String note;
  final Uint8List before;
  final Uint8List after;
  final double maeBefore;
  final double maeAfter;
  final int impulses;
  final int noiseLevel;
  final bool passed;
}

const _width = 192;
const _height = 128;

// Các mảng phẳng, chuyển sắc, cạnh xiên, đường tròn và chi tiết nhỏ.
int sampleScene(int x, int y) {
  if (y < 80) {
    if ((x - 131) * (x - 131) + (y - 36) * (y - 36) <= 289) return 0xffdf95;
    if (y >= 64 - (x * 3 % 23) ~/ 14 && x < 8) return 0x204449;
    if (y >= 76 - (x - 15).abs() ~/ 12 && x < 120) return 0x234950;
    if (y >= 47 + (x - 18).abs() * 2 ~/ 7 && x < 130) return 0x285760;
    if (y >= 42 + (x - 184).abs() * 2 ~/ 5) return 0x326261;
    if (y >= 26 + (x - 60).abs() * 4 ~/ 9) return 0x607f85;
    if (y >= 53 + (x - 90).abs() ~/ 4) return 0xbb8577;
    final r = 103 + y * 19 ~/ 10;
    final g = 149 + y * 3 ~/ 5;
    final b = 172 - y ~/ 4;
    return (r << 16) | (g << 8) | b;
  }
  if ((x - 132).abs() < 12 + y % 11 && y % 5 < 2) return 0xf4c986;
  if ((x + y * 9) % 63 < 16 && y % 7 == 3) return 0x94bab0;
  if (y > 110 + x ~/ 7 || y > 150 - x ~/ 5) return 0x203c42;
  return 0x387681;
}

int _target(int kind, int x, int y) {
  if (kind == 1) return (x ~/ 12).isEven ? 0xca3a3a : 0x327038;
  if (kind == 2) return x % 12 == 0 ? 0xe2e2e2 : 0x282828;
  if (kind == 3) return 0x858585;
  return sampleScene(x, y);
}

int _channel(int v) => v.clamp(0, 255).toInt();

// Chuỗi số cố định để hai lần chạy trên cùng bộ mẫu có thể đối chiếu.
class _Noise {
  _Noise(this.seed);
  int seed;
  int next(int n) {
    seed = (seed * 48271) % 2147483647;
    return seed % n;
  }
}

DenoiseCase _check(String name, String note, int seed, {
  int kind = 0,
  int grain = 0,
  int speckRate = 0,
  bool chroma = false,
}) {
  final rng = _Noise(seed);
  final input = img.Image(width: _width, height: _height);
  var beforeError = 0;
  var specks = 0;
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < _width; x++) {
      final ref = _target(kind, x, y);
      final r = ref >> 16;
      final g = (ref >> 8) & 255;
      final b = ref & 255;
      final delta = rng.next(grain * 2 + 1) - grain;
      var rr = _channel(r + delta);
      var gg = _channel(g + (chroma ? rng.next(grain * 2 + 1) - grain : delta));
      var bb = _channel(b + (chroma ? rng.next(grain * 2 + 1) - grain : delta));
      if (speckRate > 0 && rng.next(speckRate) == 0) {
        rr = rng.next(2) * 255;
        gg = rr;
        bb = rr;
        specks++;
      }
      input.setPixelRgb(x, y, rr, gg, bb);
      beforeError += (rr - r).abs() + (gg - g).abs() + (bb - b).abs();
    }
  }

  final before = img.encodePng(input);
  final restored = denoisePhotoSync(before);
  final output = img.decodePng(restored.png);
  if (output == null || output.width != _width || output.height != _height) {
    throw StateError('$name — ảnh đầu ra không đúng kích thước.');
  }
  var afterError = 0;
  var worst = 0;
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < _width; x++) {
      final ref = _target(kind, x, y);
      final pixel = output.getPixel(x, y);
      final er = (pixel.r.toInt() - (ref >> 16)).abs();
      final eg = (pixel.g.toInt() - ((ref >> 8) & 255)).abs();
      final eb = (pixel.b.toInt() - (ref & 255)).abs();
      afterError += er + eg + eb;
      worst = math.max(worst, math.max(er, math.max(eg, eb)));
    }
  }
  const n = _width * _height * 3;
  // Các ngưỡng này chỉ là tiêu chí cho bộ mẫu tổng hợp ở đây.
  // Với biên và nét mảnh, kiểm tra từng pixel để MAE không che mất lỗi cục bộ.
  final clean = grain == 0 && specks == 0;
  final passed = clean
      ? afterError == 0 && restored.impulses == 0
      : afterError * 10 <= beforeError * 9 &&
          (specks == 0 || restored.impulses > 0) &&
          (grain == 0 || restored.colorRange > 0) &&
          ((kind != 1 && kind != 2) || worst <= grain);
  return DenoiseCase(name, note, before, restored.png, beforeError / n,
      afterError / n, restored.impulses, restored.quality.noiseMedian, passed);
}

List<DenoiseCase> runDenoiseChecks() => [
  _check('Nhiễu hỗn hợp', 'Hạt sáng tối và đốm đen trắng cùng xuất hiện. '
      'Cần xử lý cả hai loại và giảm sai số ít nhất 10%.', 41, grain: 22, speckRate: 24),
  _check('Hạt nhẹ', 'Giảm sai số ít nhất 10% với hạt nhẹ ±9 mức sáng.', 42, grain: 9),
  _check('Hạt mạnh', 'Giảm sai số ít nhất 10% với hạt mạnh ±29 mức sáng.', 43, grain: 29),
  _check('Đốm đen trắng', 'Phát hiện các điểm tách biệt với nền. '
      'Đốm liền nhau và đốm sát mép có thể còn lại.', 44, speckRate: 20),
  _check('Biên màu', 'Các dải màu kề nhau có nhiễu riêng trên từng kênh. '
      'Mọi kênh phải nằm trong ±18 mức so với mẫu sạch.', 45, kind: 1, grain: 18, chroma: true),
  _check('Nét mảnh', 'Giữ các nét sáng rộng một pixel. Không điểm nào được '
      'lệch quá 18 mức so với mẫu sạch.', 46, kind: 2, grain: 18),
  _check('Ảnh sạch', 'Không thêm nhiễu. Từng pixel phải được giữ nguyên.', 47),
  _check('Nền đều', 'Không được tạo chi tiết giả trên nền xám đồng nhất.', 48, kind: 3),
];

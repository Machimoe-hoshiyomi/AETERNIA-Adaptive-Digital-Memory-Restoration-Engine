<h1 align="center">AETERNIA</h1>

<p align="center">
  <strong>Adaptive Digital Memory Restoration Engine</strong><br>
  <em>Đánh thức những ký ức.</em>
</p>

<p align="center">v1.0.0 &nbsp;·&nbsp; Android 8.0+ &nbsp;·&nbsp; Flutter &amp; Dart</p>

AETERNIA giúp bạn phục hồi những tấm ảnh gia đình bị mờ, nhiễu hoặc bạc màu. Chọn một tấm ảnh, kéo vạch so sánh để xem từng thay đổi rồi lưu bản mới. **Mọi bước phục hồi, kể cả AI, đều chạy trên điện thoại.** Ảnh gốc vẫn được giữ nguyên.

<p align="center">
  <img src="docs/images/welcome.png" width="31%" alt="Màn chào Aeternia với ảnh tư liệu Việt Nam">
  <img src="docs/images/home.png" width="31%" alt="So sánh hai nửa bưu ảnh Nhà thờ Đức Bà Sài Gòn trên trang chủ">
  <img src="docs/images/studio.png" width="31%" alt="Aeternia Studio đang chỉnh ánh sáng cho ảnh nhà thờ năm 1930">
</p>

## Thử với một bưu ảnh Sài Gòn

Trên **Trang chủ**, kéo vạch dọc qua hai tháp chuông của Nhà thờ Đức Bà để so sánh các đường nét trước và sau khi phục hồi. Chạm vào tên nhà thờ bên dưới ảnh để thử chỉnh sửa mà chưa cần chọn ảnh cá nhân.

[Bưu ảnh gốc đầu thế kỷ XX](assets/archive/saigon.jpg) · [Bản Full HD do Core tự động phục hồi, chưa qua AI](assets/archive/saigon-core.png)

## Phục hồi ảnh của bạn

1. **Chọn ảnh từ máy.** Core tự phân tích ảnh và tạo bản phục hồi đầu tiên. Nhấn giữ ảnh để xem lại bản gốc.
2. **Tinh chỉnh nếu cần.** Thay đổi mức phục hồi, độ nét và cân bằng tông. Mục **Chuyên sâu** có 19 công cụ, từ chỉnh sáng và khử bạc màu đến giảm xước và chỉnh phối cảnh. Bạn có thể hoàn tác hoặc làm lại từng thay đổi.
3. **Thử hậu kỳ AI.** Chạm biểu tượng lấp lánh cạnh **Chuyên sâu**. Dùng gợi ý **Tự động** hoặc tự chọn mô hình rồi nhấn **Chạy AI**. Chọn **Dùng lại ảnh Core** để quay về kết quả trước khi chạy AI.
4. **Chọn độ phân giải** Full HD (1920 × 1080) hoặc 2K (2560 × 1440) rồi nhấn **Lưu ảnh** để xuất tệp PNG vào thư viện máy. Khung ảnh tự xoay theo chiều ảnh và có thể có viền để giữ đúng tỷ lệ.

**Kỷ niệm** giữ một bản sao riêng để bạn đánh dấu yêu thích và xếp ảnh vào album cá nhân.

Để gửi ảnh cho người thân, chọn **Chia sẻ**. Bạn có thể gửi riêng ảnh đã phục hồi hoặc chọn **Trước và sau** để ghép hai phiên bản vào cùng một ảnh.

## Core và AI phối hợp thế nào?

[Core v1.1.0](lib/engine/core.dart) ước lượng độ mờ và mức nhiễu để chọn cách xử lý cho từng ảnh. Với ảnh đã rõ, [chế độ tự động](lib/engine/chain.dart) có thể đề xuất bỏ qua AI.

Mỗi lần bạn nhấn **Chạy AI**, [bộ xử lý](lib/restoration_service.dart) bắt đầu lại từ ảnh gốc. Các mô hình chạy lần lượt, xử lý [từng ô ảnh](lib/engine/ai.dart) để tiết kiệm bộ nhớ. Sau mỗi bước, hệ thống kiểm tra độ sáng, màu sắc và các lỗi cục bộ. Nếu phát hiện bất thường, hệ thống giảm hiệu ứng hoặc giữ kết quả hợp lệ gần nhất. Cuối cùng, phần thay đổi được kết hợp với bản Core.

| Thứ tự | Mô hình | Tác dụng |
| --- | --- | --- |
| 1 | NAFNet SIDD | Giảm nhiễu hạt |
| 2 | NAFNet GoPro | Giảm nhòe do chuyển động |
| 3 | Real-ESRGAN General x4v3 | Phóng ảnh để đạt kích thước đầu ra đã chọn |

Ba mô hình LiteRT FP16 được đóng gói [cùng ứng dụng](assets/mark_i). Bạn có thể dùng một mô hình, kết hợp hai mô hình hoặc chạy cả ba.

> Với khuôn mặt bị che khuất hoặc chữ đã mất nét, AI có thể tạo ra chi tiết khác với thực tế. Hãy đối chiếu với bản gốc trước khi dùng ảnh phục hồi làm tư liệu.

## Chạy trên Android

Dự án được phát triển với Flutter 3.50.3 và Dart 3.14.3. [Cấu hình dự án](pubspec.yaml) yêu cầu Dart `^3.14.3`. Cài Android SDK và NDK qua Android Studio, sau đó thêm CMake vào `PATH`. Khởi động máy ảo hoặc kết nối điện thoại Android 8.0 trở lên đã bật gỡ lỗi USB.

Trong PowerShell, chạy các lệnh sau từ thư mục bạn muốn chứa dự án.

```powershell
git clone https://github.com/Machimoe-hoshiyomi/AETERNIA-Adaptive-Digital-Memory-Restoration-Engine.git AETERNIA
Set-Location AETERNIA
flutter doctor
flutter pub get
flutter devices
```

Thay `emulator-5554` bằng mã thiết bị Android trong danh sách vừa hiện.

```powershell
flutter run -d emulator-5554
```

Lần đầu chạy, `dartcv4` có thể cần vài phút để biên dịch OpenCV. Trong thời gian đó, Flutter có thể chỉ hiển thị `Running Gradle task 'assembleDebug'...`.

### Kiểm thử và tạo APK gỡ lỗi

```powershell
flutter test
flutter build apk --debug
```

Flutter ghi tệp APK vào `build/app/outputs/flutter-apk/app-debug.apk`.

Trên Linux có thư viện TensorFlow Lite, dùng `flutter test --dart-define=TEST_NATIVE_AI=true` để chạy thêm [các bài kiểm thử với mô hình thật](test/service_test.dart).

## Nguồn tư liệu và giấy phép

- [Bưu ảnh và ảnh chụp Nhà thờ Đức Bà Sài Gòn](assets/archive/SOURCES.md) · [25 ảnh tư liệu Việt Nam trên màn chào](assets/welcome/sources.txt)
- [Nguồn và giấy phép các mô hình AI](MODEL-LICENSES.txt)
- Phông chữ [Inter](assets/type/OFL.txt), [Cormorant Garamond](assets/welcome/cormorant-garamond-OFL.txt) và [Lora](assets/welcome/lora-OFL.txt)

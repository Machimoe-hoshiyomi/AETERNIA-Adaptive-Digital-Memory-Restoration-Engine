import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

const _channel = MethodChannel('aeternia/share');

Future<void> shareRestoration(
  BuildContext context,
  Uint8List after, {
  Uint8List? before,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _SharePanel(after, before),
);

Future<ui.Image> _readImage(Uint8List data, int limit) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(data),
    getTargetSize: (w, h) {
      if (math.max(w, h) <= limit) return const ui.TargetImageSize();
      return w >= h
          ? ui.TargetImageSize(width: limit)
          : ui.TargetImageSize(height: limit);
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Fit both images into identical, uncropped frames. Keep the long edge
/// of the comparison inside the output resolution chosen in the editor.
Future<Uint8List> comparisonPng(Uint8List before, Uint8List after) async {
  final result = await _readImage(after, 2560);
  try {
    final original = await _readImage(
      before,
      math.max(result.width, result.height),
    );
    try {
      final vertical = result.width >= result.height;
      final width = result.height, height = result.width;
      final short = math.min(width, height).toDouble();
      final padding = short * .026, caption = short * .076;
      final boxWidth =
          (width - padding * (vertical ? 2 : 3)) / (vertical ? 1 : 2);
      final boxHeight =
          (height - padding * (vertical ? 3 : 2)) / (vertical ? 2 : 1);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(const Color(0xff151413), BlendMode.src);
      for (int i = 0; i < 2; i++) {
        final photo = i == 0 ? original : result;
        final x = padding + (vertical ? 0 : i * (boxWidth + padding));
        final y = padding + (vertical ? i * (boxHeight + padding) : 0);
        final label = TextPainter(
          text: TextSpan(
            text: i == 0 ? 'Ảnh gốc' : 'Sau chỉnh sửa',
            style: TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.bold,
              fontSize: short * .035,
              color: i == 0 ? const Color(0xfff5f1eb) : const Color(0xffecd6b3),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: boxWidth);
        label.paint(canvas, Offset(x, y + (caption - label.height) / 2));
        label.dispose();
        final frame = Rect.fromLTWH(
          x,
          y + caption,
          boxWidth,
          boxHeight - caption,
        );
        final ratio = math.min(
          frame.width / result.width,
          frame.height / result.height,
        );
        final bounds = Rect.fromCenter(
          center: frame.center,
          width: result.width * ratio,
          height: result.height * ratio,
        );
        canvas.drawRect(bounds, Paint()..color = const Color(0xff141615));
        paintImage(
          canvas: canvas,
          rect: bounds,
          image: photo,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        );
      }
      final pic = recorder.endRecording();
      try {
        final png = await pic.toImage(width, height);
        try {
          final bytes = await png.toByteData(format: ui.ImageByteFormat.png);
          if (bytes == null) {
            throw const FormatException('Chưa tạo được ảnh so sánh.');
          }
          return Uint8List.sublistView(bytes);
        } finally {
          png.dispose();
        }
      } finally {
        pic.dispose();
      }
    } finally {
      original.dispose();
    }
  } finally {
    result.dispose();
  }
}

// The receiving app may open the URI later. Use unique names, prune old
// exports on the next share and never expose the user's album directory.
Future<void> _send(Uint8List png) async {
  final cache = await getTemporaryDirectory();
  final dir = await Directory('${cache.path}/aeternia-share')
      .create(recursive: true);
  final now = DateTime.now();
  final expiry = now.subtract(const Duration(hours: 24));
  await for (final f in dir.list(followLinks: false)) {
    if (f is File && f.path.endsWith('.png')) {
      try {
        if ((await f.lastModified()).isBefore(expiry)) await f.delete();
      } on FileSystemException {
        /* The OS can evict cached files at any time. */
      }
    }
  }
  final name = 'AETERNIA-${now.microsecondsSinceEpoch}.png';
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(png, flush: true);
  await _channel.invokeMethod<void>('sharePng', name);
}

class _SharePanel extends StatefulWidget {
  const _SharePanel(this.after, this.before);
  final Uint8List after;
  final Uint8List? before;
  @override
  State<_SharePanel> createState() => _SharePanelState();
}

class _SharePanelState extends State<_SharePanel> {
  bool _pair = false, _busy = false;
  Uint8List? _comparison;
  String? _message;
  Uint8List? get _image => _pair ? _comparison : widget.after;

  Future<void> _select(bool pair) async {
    if (_busy) return;
    setState(() {
      _pair = pair;
      _message = null;
    });
    if (!pair || _comparison != null) return;
    setState(() => _busy = true);
    try {
      _comparison = await comparisonPng(widget.before!, widget.after);
    } catch (_) {
      _pair = false;
      _message = 'Không tạo được ảnh so sánh. Hãy chia sẻ riêng ảnh kết quả.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(bool share) async {
    final bytes = _image;
    if (bytes == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (share) {
        await _send(bytes);
        if (mounted) Navigator.pop(context);
      } else {
        await Gal.putImageBytes(
          bytes,
          name: 'AETERNIA_${DateTime.now().millisecondsSinceEpoch}',
        );
        _message = 'Đã lưu PNG vào thư viện máy.';
      }
    } catch (_) {
      _message = share
          ? 'Chưa mở được bảng chia sẻ. Hãy lưu PNG rồi gửi từ thư viện máy.'
          : 'Chưa thể lưu ảnh. Hãy kiểm tra dung lượng và quyền lưu.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _image;
    final meta = data == null || data.length < 24
        ? null
        : ByteData.sublistView(data);
    final c = Theme.of(context).colorScheme;
    final h = MediaQuery.sizeOf(context).height;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Chia sẻ ảnh',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: 'Đóng chia sẻ',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: (h * .39).clamp(144.0, 390.0),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xff141414),
                borderRadius: BorderRadius.circular(18),
              ),
              child: data == null
                  ? const Center(child: CircularProgressIndicator())
                  : Image.memory(
                      data,
                      fit: BoxFit.contain,
                      cacheWidth: 800,
                      semanticLabel: 'Xem trước bản chia sẻ',
                    ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                meta == null
                    ? 'Đang tạo ảnh…'
                    : '${meta.getUint32(16)} × ${meta.getUint32(20)} · PNG',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.onSurfaceVariant, fontSize: 13),
              ),
            ),
            if (widget.before != null)
              SegmentedButton<bool>(
                showSelectedIcon: false,
                selected: {_pair},
                segments: const [
                  ButtonSegment(value: false, label: Text('Ảnh kết quả')),
                  ButtonSegment(value: true, label: Text('Trước và sau')),
                ],
                onSelectionChanged: _busy ? null : (s) => _select(s.first),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                _message ?? 'Chọn ứng dụng và người nhận ở bước tiếp theo.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: c.onSurfaceVariant,
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _export(true),
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Chọn ứng dụng'),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.outlined(
                  tooltip: 'Lưu PNG',
                  onPressed: _busy ? null : () => _export(false),
                  icon: const Icon(Icons.download_outlined),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

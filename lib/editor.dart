import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'restoration_service.dart';
import 'studio_finish.dart';
import 'studio_share.dart';
import 'studio_tools.dart';

typedef RestoreRequest = Future<RestorationResult> Function(
  Uint8List encoded, {
  bool qhd,
  int? detail,
  bool? tone,
  double? strength,
  int? style,
  String? ai,
  void Function(String stage)? onStage,
  void Function(int done, int total, int held)? onProgress,
  bool Function()? cancelled,
});

const _models = {'dn': 'Khử nhiễu', 'deb': 'Giảm mờ', 'sr': 'Phóng ảnh'};

const _modes = {
  'auto': 'Tự động',
  'all': 'Cả 3 mô hình',
  'dn+deb': 'Khử nhiễu → Giảm mờ',
  'dn+sr': 'Khử nhiễu → Phóng ảnh',
  'deb+sr': 'Giảm mờ → Phóng ảnh',
  ..._models,
};
const _modelNames = {
  'dn': 'NAFNet · SIDD',
  'deb': 'NAFNet · GoPro',
  'sr': 'Real-ESRGAN · x4v3',
};

class RestorationEditor extends StatefulWidget {
  const RestorationEditor({
    super.key,
    required this.initialPhoto,
    this.initialQhd = false,
    this.isSample = false,
    this.restore = restorePhoto,
    this.pick,
    this.save,
    this.onSaved,
    this.showSaved,
  });

  final Uint8List initialPhoto;
  final bool initialQhd;
  final bool isSample;
  final RestoreRequest restore;
  final Future<Uint8List?> Function()? pick;
  final Future<void> Function(Uint8List)? save;
  final Future<void> Function(Uint8List png)? onSaved;
  final Future<void> Function(
    BuildContext editorContext,
    Uint8List before,
    Uint8List after,
  )?
  showSaved;

  @override
  State<RestorationEditor> createState() => _EditorState();
}

// A history entry contains only scalar settings. The original is immutable;
// at most one Core and one AI result are reused across manual adjustments.
typedef _Recipe = ({
  bool qhd,
  int? detail,
  double? strength,
  bool? tone,
  int? style,
});

_Recipe _auto(bool qhd) =>
    (qhd: qhd, detail: null, strength: null, tone: null, style: null);

class _Edit {
  const _Edit(this.recipe, {this.raw = false, this.ai, this.fine = const {}});
  final _Recipe recipe;
  final bool raw;
  final String? ai;
  final Map<String, double> fine;
  bool matches(_Edit other) =>
      recipe == other.recipe &&
      raw == other.raw &&
      ai == other.ai &&
      mapEquals(fine, other.fine);
  _Edit withAI(String? mode) => _Edit(recipe, ai: mode, fine: fine);
  _Edit changed(Map<String, double> values) => _Edit(
    recipe,
    raw: raw,
    ai: ai,
    fine: {...fine, ...values}..removeWhere((_, v) => v == 0),
  );
  double get(String key) => fine[key] ?? 0;
}

class _EditorState extends State<RestorationEditor> {
  ColorScheme get _colors => Theme.of(context).colorScheme;
  Color get _accent => _colors.primary;
  Color get _card => _colors.surfaceContainer;
  Color get _muted => _colors.onSurfaceVariant;
  Color get _page => _colors.surface;
  final _picker = ImagePicker();
  late Uint8List _encoded = widget.initialPhoto;
  late bool _sample = widget.isSample;
  late _Edit _edit = _Edit(_auto(widget.initialQhd));
  _Edit? _approved, _stroke;
  final List<_Edit> _undo = [], _redo = [];
  RestorationResult? _core, _ai;
  _Recipe? _recipe;
  String? _appliedAI;
  FinishedPhoto? _final, _preview;
  String _aiMode = 'auto', _tool = 'exposure', _stage = '';
  String? _status;
  bool _advanced = false, _split = true, _holding = false, _review = false;
  bool _locked = false,
      _running = false,
      _pending = false,
      _runningAI = false,
      _stop = false;
  double _divider = .48;
  int _revision = 0, _done = 0, _total = 0;
  final _zoom = TransformationController();

  List<String> get _recommended => _core?.recommended ?? const [];
  String get _suggestion => _recommended.isEmpty
      ? 'Ảnh này chỉ cần Core'
      : 'Gợi ý · ${_recommended.map((id) => _models[id] ?? id).join(' → ')}';

  bool get _editable => !_locked && !_runningAI && _final != null;
  bool get _canExport =>
      _editable &&
      !_running &&
      !_pending &&
      _stroke == null &&
      (_approved?.matches(_edit) ?? false);

  @override
  void initState() {
    super.initState();
    _load(_encoded, _sample);
  }

  @override
  void dispose() {
    _revision++;
    _zoom.dispose();
    _dismiss?.cancel();
    super.dispose();
  }

  Timer? _dismiss;
  String? _notice;

  void _message(String text) {
    if (!mounted) return;
    _dismiss?.cancel();
    setState(() => _notice = text);
    _dismiss = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  Future<void> _open() async {
    if (_locked || _running || _stroke != null) return;
    setState(() {
      _locked = true;
      _status = 'Đang mở ảnh…';
    });
    try {
      final pick = widget.pick;
      final data = pick != null
          ? await pick()
          : await (await _picker.pickImage(
              source: ImageSource.gallery,
              requestFullMetadata: false,
            ))?.readAsBytes();
      if (mounted && data != null) await _load(data, false);
    } catch (_) {
      _message('Không mở được ảnh. Hãy chọn lại từ thư viện.');
    } finally {
      if (mounted) {
        setState(() {
          _locked = false;
          _status = null;
        });
      }
    }
  }

  Future<void> _load(Uint8List data, bool sample) async {
    setState(() {
      _notice = null;
      _locked = true;
      _status = 'Đang phục hồi…';
    });
    try {
      final recipe = _auto(widget.initialQhd);
      final result = await widget.restore(
        data,
        qhd: recipe.qhd,
        cancelled: () => !mounted,
      );
      if (!mounted) return;
      final frame = await finishPhoto(data, result, const {}, qhd: recipe.qhd);
      if (!mounted) return;
      _undo.clear();
      _redo.clear();
      _resetView();
      _sample = sample;
      _encoded = data;
      _ai = null;
      _appliedAI = null;
      _aiMode = 'auto';
      _core = result;
      _recipe = recipe;
      _edit = _Edit(recipe);
      _approved = _edit;
      _final = frame;
      _preview = null;
      _stroke = null;
      _advanced = false;
      _tool = 'exposure';
      _split = true;
      _divider = .48;
    } catch (_) {
      _message('Không xử lý được ảnh. Hãy thử ảnh JPEG hoặc PNG khác.');
    } finally {
      if (mounted) {
        setState(() {
          _locked = false;
          _status = null;
        });
      }
    }
  }

  Future<void> _save() async {
    if (!_canExport) return;
    final result = _final!;
    setState(() {
      _locked = true;
      _status = 'Đang lưu ảnh…';
    });
    try {
      final save = widget.save;
      if (save == null) {
        await Gal.putImageBytes(
          result.after,
          name: 'AETERNIA_${DateTime.now().millisecondsSinceEpoch}',
        );
      } else {
        await save(result.after);
      }
      try {
        await widget.onSaved?.call(result.after);
      } catch (_) {
        _message('Đã lưu PNG vào thư viện máy. Chưa thể thêm vào Kỷ niệm.');
        return;
      }
      final sheet = widget.showSaved;
      if (sheet == null) {
        _message('Đã lưu một bản PNG vào thư viện ảnh.');
      } else if (mounted) {
        setState(() => _status = null);
        try {
          await sheet(context, result.before, result.after);
        } catch (_) {
          _message('Đã lưu ảnh. Chưa mở được bảng chia sẻ.');
        }
      }
    } catch (_) {
      _message(
        'Không lưu được ảnh. Hãy kiểm tra quyền lưu và dung lượng trống.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _locked = false;
          _status = null;
        });
      }
    }
  }

  void _start() {
    if (!_editable || _stroke != null) return;
    setState(() => _stroke = _edit);
  }

  void _record(_Edit prior) {
    if (prior.matches(_edit)) return;
    _undo.add(prior);
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  void _end() {
    final prior = _stroke;
    if (prior == null) return;
    setState(() {
      _stroke = null;
      _record(prior);
    });
    _enqueue();
  }

  void _change(_Edit next) {
    if (!_editable || _edit.matches(next)) return;
    final prior = _edit;
    setState(() {
      _edit = next;
      if (_stroke == null) _record(prior);
    });
    // A Core slider invokes a full restoration on release only.
    if (_stroke == null || _edit.recipe == _stroke!.recipe) _enqueue();
  }

  void _rewind(bool redo) {
    final list = redo ? _redo : _undo;
    if (!_editable || list.isEmpty) return;
    _end();
    if (list.isEmpty) return;
    setState(() {
      (redo ? _undo : _redo).add(_edit);
      _edit = list.removeLast();
    });
    _enqueue();
  }

  void _basic({
    int? detail,
    bool? tone,
    double? strength,
    int? style,
    bool? qhd,
  }) {
    final o = _edit.recipe, base = _core!;
    final recipe = qhd != null
        ? (
            qhd: qhd,
            detail: o.detail,
            tone: o.tone,
            strength: o.strength,
            style: o.style,
          )
        : (
            qhd: o.qhd,
            detail: detail ?? o.detail ?? base.detail,
            tone: tone ?? o.tone ?? base.tone,
            strength: strength ?? o.strength ?? base.strength,
            style: style ?? o.style ?? base.style,
          );
    if (o == recipe && qhd != null) return;
    _change(_Edit(recipe, raw: qhd != null && _edit.raw, fine: _edit.fine));
  }

  void _manual(String key, num value) {
    final v = _edit.get;
    final delta = <String, double>{key: value.toDouble()};
    if (key == 'shape') delta.addAll({'offsetX': 0, 'offsetY': 0});
    if (key == 'turns') {
      delta.addAll({
        'turns': (v('turns') + (v('mirror') == 0 ? 1 : 3)) % 4,
        'shape': v('shape') == 0 ? 0 : 1 / v('shape'),
        'offsetX': -v('offsetY'),
        'offsetY': v('offsetX'),
        'horizontal': -v('vertical'),
        'vertical': v('horizontal'),
      });
    }
    if (key == 'mirror') {
      delta.addAll({'offsetX': -v('offsetX'), 'horizontal': -v('horizontal')});
    }
    _change(_edit.changed(delta));
  }

  void _clearOne() => _change(
    _edit.changed(
      _tool == 'zoom'
          ? {'shape': 0, 'zoom': 0, 'offsetX': 0, 'offsetY': 0}
          : {_tool: 0},
    ),
  );

  // Coalesce fast drag events. Only a completed full-size frame may reach
  // export. A new revision cancels previous work without overlapping isolates.
  void _enqueue() {
    _pending = true;
    if (_stroke == null || !_running) _revision++;
    if (!_running) _renderLatest();
  }

  Future<void> _renderLatest() async {
    _running = true;
    while (mounted && _pending) {
      _pending = false;
      final id = ++_revision;
      final target = _edit, quick = _stroke != null;
      final o = target.recipe, mode = target.ai;
      final cached = _recipe == o;
      final needAI =
          mode != null && (!cached || mode != _appliedAI || _ai == null);
      bool stale() => !mounted || id != _revision;
      bool cancelled() => stale() || _stop;
      if (target.matches(_approved!)) {
        _preview = null;
        break;
      }
      setState(() {
        _stop = false;
        _runningAI = needAI;
        _stage = 'Đang chuẩn bị AI…';
        _done = _total = 0;
        _status = needAI
            ? _stage
            : quick
            ? 'Xem trước…'
            : 'Đang cập nhật…';
      });
      try {
        Future<RestorationResult> run(String? ai) => widget.restore(
          _encoded,
          qhd: o.qhd,
          detail: o.detail,
          style: o.style,
          tone: o.tone,
          strength: o.strength,
          ai: ai,
          cancelled: cancelled,
          onStage: (label) {
            if (cancelled() || !_runningAI) return;
            setState(() {
              _stage = label;
              _done = _total = 0;
            });
          },
          onProgress: (done, total, held) {
            if (cancelled() || !_runningAI) return;
            setState(() {
              _done = done;
              _total = total;
            });
          },
        );
        final core = target.raw
            ? null
            : cached
            ? _core
            : await run(null);
        if (cancelled()) throw const RestorationCancelled();
        final ai = needAI
            ? await run(mode)
            : cached
            ? _ai
            : null;
        if (cancelled()) throw const RestorationCancelled();
        final frame = await finishPhoto(
          _encoded,
          mode == null ? core : ai,
          target.fine,
          quick: quick,
          qhd: o.qhd,
          cancelled: cancelled,
        );
        if (cancelled()) throw const RestorationCancelled();
        if (quick) {
          setState(() => _preview = frame);
        } else {
          if (core != null) {
            _core = core;
            _recipe = o;
            _ai = ai;
            _appliedAI = needAI
                ? mode
                : cached
                ? _appliedAI
                : null;
          }
          _approved = target;
          _final = frame;
          _preview = null;
        }
      } catch (e) {
        if (stale()) continue;
        if (quick) continue;
        _preview = null;
        _edit = _approved!;
        if (_undo.isNotEmpty && _edit.matches(_undo.last)) _undo.removeLast();
        _message(
          _stop
              ? 'Đã dừng AI. Đã giữ bản trước.'
              : 'Chưa thể áp dụng thay đổi. Đã giữ bản trước.',
        );
      }
    }
    if (mounted) {
      setState(() {
        _revision++;
        _running = false;
        _runningAI = false;
        _stop = false;
        _status = null;
      });
    }
  }

  void _resetView() {
    _review = false;
    _holding = false;
    _zoom.value = Matrix4.identity();
  }

  void _scale(double factor) {
    final box = _viewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final center = box.size.center(Offset.zero);
    _zoom.value = Matrix4.identity()
      ..translateByDouble(
        center.dx * (1 - factor),
        center.dy * (1 - factor),
        0,
        1,
      )
      ..scaleByDouble(factor, factor, 1, 1);
  }

  final _viewKey = GlobalKey();
  void _reviewPhoto() {
    _end();
    if (_review) {
      setState(_resetView);
    } else {
      setState(() => _review = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _review) _scale(2);
      });
    }
  }

  Widget _icon(
    String name,
    IconData icon,
    VoidCallback? tap, {
    Color? color,
    Key? key,
  }) {
    return SizedBox.square(
      dimension: 36,
      child: IconButton(
        key: key,
        tooltip: name,
        icon: Icon(icon, size: 20),
        color: color,
        padding: EdgeInsets.zero,
        onPressed: tap,
      ),
    );
  }

  Widget _top(bool compact) => SizedBox(
    height: compact ? 49 : 59,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          _icon(
            'Quay lại',
            Icons.close_rounded,
            _locked && _final != null
                ? null
                : () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _advanced ? 'Aeternia Studio' : 'Phục hồi ảnh',
                  style: TextStyle(
                    fontSize: compact ? 15 : 18,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -.55,
                  ),
                ),
              ),
            ),
          ),
          _icon(
            'Hoàn tác',
            Icons.undo_rounded,
            _editable && _undo.isNotEmpty ? () => _rewind(false) : null,
          ),
          _icon(
            'Làm lại',
            Icons.redo_rounded,
            _editable && _redo.isNotEmpty ? () => _rewind(true) : null,
          ),
          SizedBox.square(
            dimension: 36,
            child: PopupMenuButton<bool>(
              enabled: _editable,
              tooltip: 'Đặt lại',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.restart_alt_rounded, size: 21),
              itemBuilder: (_) => const [
                PopupMenuItem(value: false, child: Text('Về bản tự động')),
                PopupMenuItem(value: true, child: Text('Về ảnh gốc')),
              ],
              onSelected: (raw) =>
                  _change(_Edit(_auto(widget.initialQhd), raw: raw)),
            ),
          ),
          _icon(
            'Đổi ảnh',
            Icons.add_photo_alternate_outlined,
            _locked || _running ? null : _open,
            key: const Key('open'),
            color: _accent,
          ),
        ],
      ),
    ),
  );

  Widget _actions(bool compact) {
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, compact ? 44 : 49)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 6),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, compact ? 6 : 10, 16, compact ? 7 : 14),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: style,
              key: const Key('share'),
              onPressed: _canExport
                  ? () => shareRestoration(
                      context,
                      _final!.after,
                      before: _final!.before,
                    )
                  : null,
              icon: const Icon(Icons.share_outlined, size: 18),
              label: const Text('Chia sẻ'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: style,
              key: const Key('save'),
              onPressed: _canExport ? _save : null,
              icon: const Icon(Icons.download_rounded, size: 19),
              label: const Text('Lưu ảnh'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _readout(bool compact) {
    final frame = _final;
    final text =
        _status ??
        (frame == null
            ? 'Chọn ảnh khác'
            : '${frame.width} × ${frame.height}${_edit.raw
                  ? ' · Gốc'
                  : _edit.ai != null
                  ? ' · AI'
                  : ''}');
    return Container(
      height: compact ? 39 : 44,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _colors.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 5),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    text,
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
          if (!_review) ...[
            _icon(
              'Hậu kỳ AI',
              Icons.auto_awesome_outlined,
              _canExport ? _showAI : null,
              key: const Key('ai-tools'),
              color: _edit.ai == null ? null : _accent,
            ),
            TextButton.icon(
              key: const Key('advanced'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 32),
                textStyle: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: _editable
                  ? () {
                      _end();
                      setState(() {
                        _advanced = !_advanced;
                        _split = !_advanced;
                      });
                    }
                  : null,
              icon: Icon(
                _advanced ? Icons.chevron_left_rounded : Icons.tune_rounded,
                size: 17,
              ),
              label: Text(_advanced ? 'Cơ bản' : 'Chuyên sâu'),
            ),
          ],
          _icon(
            'So sánh trước và sau',
            Icons.compare_rounded,
            _editable ? () => setState(() => _split = !_split) : null,
            color: _split ? _accent : null,
          ),
          if (_review)
            ValueListenableBuilder(
              valueListenable: _zoom,
              builder: (_, m, _) {
                final z = m.getMaxScaleOnAxis();
                return TextButton(
                  onPressed: () => _scale(z >= 1.5 ? 1 : 2),
                  child: Text('${z.toStringAsFixed(z % 1 == 0 ? 0 : 1)}×'),
                );
              },
            ),
          _icon(
            _review ? 'Thu nhỏ ảnh' : 'Phóng to ảnh',
            _review ? Icons.fullscreen_exit : Icons.fullscreen,
            _editable ? _reviewPhoto : null,
          ),
        ],
      ),
    );
  }

  Widget _tools(bool compact) {
    final core = _core;
    final o = _edit.recipe;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            primary: false,
            child: IgnorePointer(
              ignoring: !_editable,
              child: _advanced
                  ? StudioFineTools(
                      values: _edit.fine,
                      tool: _tool,
                      onTool: (t) {
                        _end();
                        setState(() => _tool = t);
                      },
                      onEdit: _manual,
                      onStart: _start,
                      onEnd: _end,
                      onReset: _clearOne,
                    )
                  : StudioBasicTools(
                      sharpness: _edit.raw
                          ? 0
                          : o.detail ?? core?.detail ?? 100,
                      strength: _edit.raw
                          ? 1
                          : o.strength ?? core?.strength ?? 1,
                      tone: !_edit.raw && (o.tone ?? core?.tone ?? true),
                      qhd: o.qhd,
                      onSharpness: (v) => _basic(detail: v),
                      onStrength: (v) => _basic(strength: v),
                      onTone: (v) => _basic(tone: v),
                      onQhd: (v) => _basic(qhd: v),
                      onStart: _start,
                      onEnd: _end,
                    ),
            ),
          ),
        ),
        _actions(compact),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_review && !(_locked && _final != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _review) setState(_resetView);
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () =>
              _rewind(false),
          const SingleActivator(
            LogicalKeyboardKey.keyZ,
            control: true,
            shift: true,
          ): () =>
              _rewind(true),
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): () =>
              _rewind(true),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: _card,
            body: SafeArea(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: LayoutBuilder(
                  builder: (_, box) {
                    final wide =
                        box.maxWidth >= 640 && box.maxWidth > box.maxHeight;
                    final compact = box.maxHeight < 700 || wide;
                    final area = Column(
                      children: [
                        Expanded(child: _canvas()),
                        _readout(compact),
                      ],
                    );
                    return Column(
                      children: [
                        _top(compact),
                        Expanded(
                          child: _review
                              ? area
                              : wide
                              ? Row(
                                  children: [
                                    Expanded(child: area),
                                    SizedBox(
                                      width: (box.maxWidth * .43)
                                          .clamp(308, 430)
                                          .toDouble(),
                                      child: Center(child: _tools(compact)),
                                    ),
                                  ],
                                )
                              : Column(
                                  children: [
                                    Expanded(child: area),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight: math.max(
                                          100,
                                          box.maxHeight - 173,
                                        ),
                                        maxWidth: 620,
                                      ),
                                      child: _tools(compact),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _image(
    Uint8List bytes, {
    bool ambient = false,
    bool padded = true,
    Key? key,
  }) {
    final limit = ambient ? 96 : 1440;
    return Image(
      key: key,
      image: ResizeImage(
        MemoryImage(bytes),
        width: limit,
        height: limit,
        policy: ResizeImagePolicy.fit,
      ),
      gaplessPlayback: true,
      fit: ambient || padded ? BoxFit.cover : BoxFit.fill,
      excludeFromSemantics: ambient,
      errorBuilder: (_, _, _) => ambient
          ? const SizedBox.shrink()
          : const Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.white),
            ),
    );
  }

  Widget _canvas() {
    final photo = _preview ?? _final;
    final pending = _status != null;
    return ColoredBox(
      color: const Color(0xff141414),
      child: Stack(
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [
          if (photo != null)
            ClipRect(
              child: Opacity(
                opacity: .32,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: 24,
                    sigmaY: 24,
                    tileMode: TileMode.clamp,
                  ),
                  child: _image(_encoded, ambient: true),
                ),
              ),
            ),
          if (photo == null)
            Center(
              child: Image(
                image: ResizeImage(
                  MemoryImage(_encoded),
                  width: 960,
                  height: 960,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white,
                ),
              ),
            )
          else
            InteractiveViewer(
              key: _viewKey,
              transformationController: _zoom,
              scaleEnabled: _review,
              panEnabled: _review,
              maxScale: 6,
              child: Center(
                child: AspectRatio(
                  aspectRatio: photo.contentWidth / photo.contentHeight,
                  child: _photo(photo),
                ),
              ),
            ),
          if (pending)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                minHeight: 2,
                value: _runningAI && _total > 0
                    ? (_done / _total).clamp(0, 1)
                    : null,
              ),
            ),
          if (_notice != null && !_runningAI)
            Positioned(
              bottom: 12,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xe6201e1b),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Text(
                        _notice!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_runningAI)
            Center(
              child: Material(
                borderRadius: BorderRadius.circular(16),
                color: _card,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _stop
                            ? 'Đang dừng AI…'
                            : _total == 0
                            ? _stage
                            : '$_stage · $_done/$_total ô',
                      ),
                      TextButton(
                        onPressed: _stop
                            ? null
                            : () => setState(() => _stop = true),
                        child: const Text('Dừng AI'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _label(String text, {bool gold = false}) => DecoratedBox(
    decoration: BoxDecoration(
      color: gold ? const Color(0xffe6cfa9) : const Color(0xd5221e1a),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(
        text,
        style: TextStyle(
          color: gold ? const Color(0xff211b13) : Colors.white,
          fontWeight: FontWeight.w700,
          letterSpacing: .3,
          fontSize: 10,
        ),
      ),
    ),
  );

  void _pan(Offset delta, Size size) {
    final base = _core!;
    final ratio =
        (base.contentWidth ?? base.width) / (base.contentHeight ?? base.height);
    final v = _edit.get;
    final source = v('turns').round().isOdd ? 1 / ratio : ratio;
    final output = v('shape') > 0 ? v('shape') : source;
    final z = 1 + v('zoom') / 100;
    double slide(String key, double dt, double fraction) => fraction >= 1
        ? 0
        : (v(key) - 2 * dt * fraction / (1 - fraction)).clamp(-1, 1).toDouble();
    _change(
      _edit.changed({
        'offsetX': slide(
          'offsetX',
          delta.dx / size.width,
          math.min(1.0, output / source) / z,
        ),
        'offsetY': slide(
          'offsetY',
          delta.dy / size.height,
          math.min(1.0, source / output) / z,
        ),
      }),
    );
  }

  Widget _photo(FinishedPhoto p) {
    final crop = _advanced && _tool == 'zoom' && !_split && !_review;
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth, x = w * _divider;
        void split(double dx) =>
            setState(() => _divider = (dx / w).clamp(0, 1));
        final gesture = _split && !_review;
        return GestureDetector(
          key: const Key('compare'),
          onLongPressStart: (_) => setState(() => _holding = true),
          onLongPressEnd: (_) => setState(() => _holding = false),
          onLongPressCancel: () {
            if (_holding) setState(() => _holding = false);
          },
          onTapUp: gesture ? (e) => split(e.localPosition.dx) : null,
          onHorizontalDragUpdate: gesture
              ? (e) => split(e.localPosition.dx)
              : null,
          onPanStart: crop ? (_) => _start() : null,
          onPanEnd: crop ? (_) => _end() : null,
          onPanCancel: crop ? _end : null,
          onPanUpdate: crop ? (e) => _pan(e.delta, box.biggest) : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _image(p.after, key: const Key('restored-image')),
              if (_split || _holding)
                Align(
                  alignment: Alignment.centerLeft,
                  child: ClipRect(
                    child: SizedBox(
                      width: _holding ? w : x,
                      height: box.maxHeight,
                      child: OverflowBox(
                        alignment: Alignment.centerLeft,
                        minWidth: w,
                        maxWidth: w,
                        child: _image(
                          p.before,
                          padded: p.beforePadded,
                          key: const Key('source-image'),
                        ),
                      ),
                    ),
                  ),
                ),
              if (crop && !_holding)
                for (final f in [1 / 3, 2 / 3]) ...[
                  Positioned(
                    left: w * f,
                    width: 1,
                    top: 0,
                    bottom: 0,
                    child: const ColoredBox(color: Colors.white54),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: box.maxHeight * f,
                    height: 1,
                    child: const ColoredBox(color: Colors.white54),
                  ),
                ],
              if (_holding)
                Positioned(left: 10, top: 10, child: _label('Ảnh gốc')),
              if (_split && !_holding) ...[
                if (!_review && x >= 82)
                  Positioned(left: 10, top: 10, child: _label('ẢNH GỐC')),
                if (!_review && w - x >= 85)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: _label('PHỤC HỒI', gold: true),
                  ),
                Positioned(
                  left: x - .7,
                  width: 1.4,
                  top: 0,
                  bottom: 0,
                  child: const ColoredBox(color: Colors.white70),
                ),
                Positioned(
                  left: x - 20,
                  width: 40,
                  top: 0,
                  bottom: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: _review
                        ? (e) => split(x + e.localPosition.dx - 20)
                        : null,
                    child: Center(
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xe6201e1b),
                          border: Border.all(color: Colors.white54),
                        ),
                        child: const RotatedBox(
                          quarterTurns: 1,
                          child: Icon(
                            Icons.unfold_more_rounded,
                            color: Colors.white,
                            size: 20,
                            textDirection: TextDirection.ltr,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _showAI() async {
    if (!_canExport) return;
    final image = _edit.ai == null ? _core! : _ai!;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (_, refresh) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Hậu kỳ AI',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 5),
                  Text(_suggestion, style: TextStyle(color: _accent)),
                  const SizedBox(height: 15),
                  ..._aiTools(sheet, refresh),
                  if (_edit.ai != null) ...[
                    const SizedBox(height: 12),
                    for (final (i, step) in image.steps.indexed)
                      Text(
                        step.replaceFirst(RegExp(r'^(dn|deb|sr)\s*·\s*'), ''),
                        key: Key('step-$i'),
                      ),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(sheet, 'core'),
                      icon: const Icon(Icons.undo_rounded),
                      label: const Text('Dùng lại ảnh Core'),
                    ),
                  ],
                  const SizedBox(height: 8),
                  ExpansionTile(
                    title: const Text('Chi tiết xử lý'),
                    tilePadding: EdgeInsets.zero,
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_sample)
                        const Text('Ảnh mẫu · Nhà thờ Đức Bà Sài Gòn'),
                      Text(
                        '${_edit.recipe.detail == null ? "Tự động" : "Chỉnh tay"} · ${image.label}',
                      ),
                      ..._metrics(image),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final s in [0, 1])
                            ChoiceChip(
                              label: Text(s == 0 ? 'Dịu hơn' : 'Tự nhiên'),
                              selected: image.style == s,
                              onSelected: (_) =>
                                  Navigator.pop(sheet, 'style$s'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || choice == null) return;
    if (choice.startsWith('style')) {
      _basic(style: choice == 'style0' ? 0 : 1);
    } else if (choice == 'core') {
      _change(_edit.withAI(null));
    } else {
      _change(_edit.withAI(choice));
    }
  }

  List<Widget> _aiTools(BuildContext sheet, StateSetter refresh) {
    final routes = switch (_aiMode) {
      'auto' => _recommended,
      'all' => _models.keys.toList(),
      _ => _aiMode.split('+'),
    };
    return [
      Text('Chọn cách xử lý', style: TextStyle(color: _muted, fontSize: 13)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: _page,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _colors.outlineVariant),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            key: const Key('ai-mode'),
            isExpanded: true,
            value: _aiMode,
            borderRadius: BorderRadius.circular(14),
            iconEnabledColor: _accent,
            dropdownColor: _card,
            items: [
              for (final entry in _modes.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text(
                    entry.value,
                    key: Key('ai-${entry.key}'),
                    style: const TextStyle(fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _editable
                ? (value) {
                    if (value != null) refresh(() => _aiMode = value);
                  }
                : null,
          ),
        ),
      ),
      const SizedBox(height: 10),
      for (final (index, id) in routes.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '${index + 1}. ${_models[id] ?? id} · ${_modelNames[id] ?? id}',
            key: Key('route-$index'),
            style: const TextStyle(fontSize: 13),
          ),
        ),
      Text(
        routes.isEmpty
            ? 'Có thể lưu ảnh Core ngay hoặc chọn mô hình để thử thêm.'
            : 'Các mô hình chạy lần lượt trên máy. Mỗi bước nhận kết quả đã kiểm tra của bước trước. Chạy lại sẽ bắt đầu từ ảnh gốc.',
        style: TextStyle(color: _muted, fontSize: 13),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const Key('run-ai'),
          onPressed: _editable && routes.isNotEmpty
              ? () => Navigator.pop(sheet, _aiMode)
              : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(
            routes.isEmpty
                ? 'Đã có ảnh Core'
                : 'Chạy AI · ${routes.length} bước',
          ),
        ),
      ),
    ];
  }

  List<Widget> _metrics(RestorationResult image) => [
    if (image.note.isNotEmpty) ...[
      Text(image.note),
      const SizedBox(height: 10),
    ],
    Text('Core · ${image.coreMs} ms'),
    if (_edit.ai != null) ...[
      Text('AI · ${image.aiMs} ms'),
      if (image.total > 0) Text('Giữ đầu vào · ${image.held}/${image.total} ô'),
    ],
    Text('Tổng thời gian · ${image.elapsedMs} ms'),
    Text(
      'RSS tăng tối đa · ${(image.rssDeltaBytes / 1048576).toStringAsFixed(1)} MiB',
    ),
    const SizedBox(height: 6),
    Text(
      'Mức tăng bộ nhớ của tiến trình được lấy mẫu trong lượt xử lý trên máy này. Các ứng dụng khác và bộ nhớ đệm có thể làm kết quả thay đổi.',
      style: TextStyle(color: _muted, fontSize: 13),
    ),
  ];
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show rootBundle;
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'album_carousel.dart';
import 'editor.dart';
import 'memory_store.dart';
import 'restoration_service.dart';

import 'studio_share.dart';
import 'welcome.dart';

part 'album_page.dart';
part 'album_edit.dart';
part 'archive_ui.dart';
part 'home_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 24 * 1024 * 1024;
  MemoryStore? store;
  try {
    final data = await getApplicationSupportDirectory();
    final local = MemoryStore(Directory('${data.path}/memories'));
    await local.load();
    store = local;
  } catch (_) {
    // A damaged local catalogue must never block restoration or Gallery export.
  }
  runApp(AeterniaApp(store: store, showWelcome: !(store?.welcomed ?? false)));
}

const _gold = Color(0xffe6cfa9);
const _ink = Color(0xff211b13);
const _black = Color(0xff141414);
const _paper = Color(0xfffaf7f1);
const _postcard = 'assets/archive/saigon.jpg';
const _aerial = 'assets/archive/saigon-1930.jpg';
const _after = 'assets/archive/saigon-core.png';

ThemeData archiveTheme(bool light) {
  final fg = light ? const Color(0xff241f19) : const Color(0xfffaf7f0);
  final muted = light ? const Color(0xff6e6559) : const Color(0xffbcb7ae);
  final surface = light ? _paper : _black;
  final panel = light ? const Color(0xfffffdf9) : const Color(0xff1b1b1b);
  final accent = light ? const Color(0xff825820) : _gold;
  final line = light ? const Color(0xffe4dace) : const Color(0xff353432);
  final colors =
      ColorScheme.fromSeed(
        seedColor: _gold,
        brightness: light ? Brightness.light : Brightness.dark,
      ).copyWith(
        surface: surface,
        surfaceContainer: panel,
        surfaceContainerLow: panel,
        primary: accent,
        onPrimary: light ? Colors.white : _ink,
        onSurface: fg,
        onSurfaceVariant: muted,
        outlineVariant: line,
        outline: light ? const Color(0xffb7a892) : const Color(0xff59564f),
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: surface,
    useMaterial3: true,
    fontFamily: 'Inter',
    dividerColor: line,
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: fg,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: shape,
        backgroundColor: _gold,
        foregroundColor: _ink,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: fg,
        minimumSize: const Size(0, 48),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    ),
  );
}

class AeterniaApp extends StatefulWidget {
  const AeterniaApp({
    super.key,
    this.store,
    this.showWelcome = false,
    this.pick,
    this.save,
    this.restore = restorePhoto,
  });
  final MemoryStore? store;
  final bool showWelcome;
  final Future<Uint8List?> Function()? pick;
  final Future<void> Function(Uint8List)? save;
  final RestoreRequest restore;

  @override
  State<AeterniaApp> createState() => _AppState();
}

class _AppState extends State<AeterniaApp> {
  late bool light = widget.store?.light ?? false;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AETERNIA',
    debugShowCheckedModeBanner: false,
    theme: archiveTheme(light),
    home: _Home(
      app: widget,
      light: light,
      onTheme: (v) => setState(() => light = v),
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.app, required this.light, required this.onTheme});
  final AeterniaApp app;
  final bool light;
  final ValueChanged<bool> onTheme;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _picker = ImagePicker();
  final _scroll = ScrollController();
  late bool _welcome = widget.app.showWelcome;
  bool _picking = false, _library = false;
  late bool _qhd = widget.app.store?.qhd ?? false;
  MemoryStore? get _store => widget.app.store;
  List<MemoryPhoto> get _photos => _store?.photos ?? const [];
  ColorScheme get colors => Theme.of(context).colorScheme;

  @override
  void initState() {
    super.initState();
    if (widget.app.pick == null &&
        defaultTargetPlatform == TargetPlatform.android) {
      _picking = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recover();
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _note(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _recover() async {
    Uint8List? data;
    try {
      final lost = await _picker.retrieveLostData();
      if (lost.files?.isNotEmpty ?? false) {
        data = await lost.files!.first.readAsBytes();
      } else if (lost.exception != null) {
        _note('Hãy chọn lại ảnh từ thư viện máy.');
      }
    } catch (_) {
      _note('Không lấy lại được ảnh trước đó. Hãy chọn lại ảnh.');
    }
    if (!mounted) return;
    setState(() => _picking = false);
    if (data != null) {
      if (_welcome) await _finishWelcome();
      if (mounted) await _edit(data);
    }
  }

  Future<void> _open([String? asset]) async {
    if (_picking) return;
    setState(() => _picking = true);
    Uint8List? data;
    try {
      if (asset != null) {
        data = Uint8List.sublistView(await rootBundle.load(asset));
      } else if (widget.app.pick != null) {
        data = await widget.app.pick!();
      } else {
        final file = await _picker.pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        );
        data = await file?.readAsBytes();
      }
    } catch (_) {
      _note('Không mở được ảnh. Hãy chọn lại từ thư viện máy.');
    }
    if (!mounted) return;
    setState(() => _picking = false);
    if (data != null) await _edit(data, sample: asset != null);
  }

  Future<void> _edit(Uint8List data, {bool sample = false}) async {
    final app = widget.app;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RestorationEditor(
          initialPhoto: data,
          initialQhd: _qhd,
          isSample: sample,
          pick: app.pick,
          save: app.save,
          restore: app.restore,
          showSaved: _savedSheet,
          onSaved: (png) async {
            final store = app.store;
            if (store == null) throw StateError('Không mở được Kỷ niệm.');
            await store.add(png);
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }

  String? _albumFilter;
  String _focusKey = 'all';
  int _photoPosition = 0;
  void _refresh() => setState(() {});
  void _focusAlbum(String name) {
    _go(library: true);
    _focusKey = name;
    _albumFilter = name;
  }

  void _go({bool library = false}) {
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _albumFilter = null;
      _focusKey = 'all';
      _photoPosition = 0;
      _library = library;
    });
  }

  Future<void> _finishWelcome() async {
    setState(() => _welcome = false);
    try {
      await _store?.markWelcomed();
    } catch (_) {
      _note('Chưa lưu được tùy chọn màn chào.');
    }
  }

  Future<void> _savedSheet(
    BuildContext editor,
    Uint8List before,
    Uint8List after,
  ) async {
    final photo = _savedPhotos.firstOrNull;
    if (photo == null) return;
    final info = ByteData.sublistView(after);
    final size = after.length >= 24
        ? '${info.getUint32(16)} × ${info.getUint32(20)} · PNG'
        : 'PNG';
    final action = await showModalBottomSheet<String>(
      context: editor,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _Sheet(
        children: [
          const _Heading('Đã lưu vào Kỷ niệm'),
          const SizedBox(height: 16),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  after,
                  width: 80,
                  height: 70,
                  cacheWidth: 180,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(photo.title, style: _bold),
                    const SizedBox(height: 5),
                    _Muted(size),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: () => Navigator.pop(ctx, 'album'),
            label: const Text('Thêm vào album'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.share_outlined),
            onPressed: () => Navigator.pop(ctx, 'share'),
            label: const Text('Chia sẻ'),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Xong'),
          ),
        ],
      ),
    );
    if (!mounted || !editor.mounted) return;
    if (action == 'album') {
      await _assignSaved(photo, fromContext: editor);
    } else if (action == 'share') {
      await shareRestoration(editor, after, before: before);
    }
  }

  Future<void> _brand() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _Sheet(
      children: [
        const _Heading('Biểu tượng AETERNIA'),
        const SizedBox(height: 22),
        Row(
          children: [
            for (final color in [_black, _gold])
              Expanded(
                child: Container(
                  height: 132,
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: _logo(color == _black ? _gold : _black, 82),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        const Center(
          child: _Muted('Champagne  #E6CFA9     ·     Obsidian  #141414'),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Xong'),
        ),
      ],
    ),
  );

  Future<void> _settings() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (ctx, refresh) {
          final light = Theme.of(ctx).brightness == Brightness.light;
          return _Sheet(
            children: [
              const _Heading('Cài đặt'),
              const SizedBox(height: 20),
              const Text('Giao diện', style: _bold),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Tối'),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Sáng'),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                ],
                selected: {light},
                onSelectionChanged: (s) {
                  widget.onTheme(s.first);
                },
              ),
              const SizedBox(height: 18),
              const Text('Độ phân giải mặc định', style: _bold),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Full HD')),
                  ButtonSegment(value: true, label: Text('2K')),
                ],
                selected: {_qhd},
                onSelectionChanged: (s) {
                  refresh(() => _qhd = s.first);
                },
              ),
              const SizedBox(height: 10),
              _Muted(_qhd ? '2560 × 1440 px · PNG' : '1920 × 1080 px · PNG'),
              const SizedBox(height: 22),
              const Divider(),
              const SizedBox(height: 12),
              const Text('Lưu trữ trên thiết bị', style: _bold),
              const SizedBox(height: 6),
              const _Muted(
                'Ảnh PNG được lưu vào thư viện máy. Kỷ niệm giữ bản sao riêng của ảnh đã phục hồi và ảnh nhập vào album.',
              ),
              const WelcomeCredits(),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Xong'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    try {
      if (_store == null) throw StateError('No storage');
      await _store!.preferences(light: widget.light, qhd: _qhd);
    } catch (_) {
      _note('Thay đổi chỉ áp dụng cho lần mở này.');
    }
  }

  Future<void> _choose() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (c) => _Sheet(
        children: [
          const _Heading('Phục hồi ảnh'),
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const Key('device'),
            onPressed: () => Navigator.pop(c, 'device'),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Chọn ảnh từ máy'),
          ),
          const SizedBox(height: 24),
          const Text('Thử với ảnh tư liệu', style: _bold),
          const SizedBox(height: 14),
          for (final item in const [
            (_postcard, 'Bưu ảnh Sài Gòn', 'Đầu thế kỷ XX · Planté'),
            (_aerial, 'Nhà thờ nhìn từ trên cao', '1930 · Humazur'),
          ]) ...[
            _AlbumRow(
              title: item.$2,
              subtitle: item.$3,
              cover: Image.asset(item.$1, fit: BoxFit.cover, cacheWidth: 220),
              onTap: () => Navigator.pop(c, item.$1),
            ),
            const SizedBox(height: 10),
          ],
          const _Muted('Nhà thờ Đức Bà Sài Gòn · Wikimedia Commons'),
        ],
      ),
    );
    if (mounted && choice != null) {
      await _open(choice == 'device' ? null : choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = Scaffold(
      bottomNavigationBar: _BottomBar(
        library: _library,
        home: () => _go(),
        restore: _picking ? null : () => _choose(),
        memories: () => _go(library: true),
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Column(
              children: [
                _TopBar(onSettings: _settings, onLogo: _brand),
                if (_picking) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: CustomScrollView(
                    controller: _scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (_library) ..._memorySlivers() else ..._homeSlivers(),
                      if (!_library)
                        const SliverToBoxAdapter(child: SizedBox(height: 26)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: _welcome || !_library,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _welcome) return;
        if (_albumFilter != null) {
          setState(() => _albumFilter = null);
        } else {
          _go();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: _welcome,
            child: IgnorePointer(
              ignoring: _welcome,
              child: TickerMode(enabled: !_welcome, child: shell),
            ),
          ),
          if (_welcome) WelcomeScreen(onStart: _finishWelcome),
        ],
      ),
    );
  }
}

part of 'main.dart';

extension _BookActions on _HomeState {
  Future<void> _assignSaved(MemoryPhoto m, {BuildContext? fromContext}) =>
      _assign(_Picture.saved(m), null, fromContext: fromContext);
  Future<void> _assign(
    _Picture photo,
    MemoryAlbum? from, {
    BuildContext? fromContext,
  }) async {
    final host = fromContext ?? context;
    final books = _books.where(
      (b) => b.personal != null && b.name != from?.title,
    );
    bool move = false;
    final action = await showModalBottomSheet<String>(
      context: host,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (c, update) => _Sheet(
          children: [
            _Heading(from == null ? 'Thêm vào album' : 'Sắp xếp ảnh'),
            const SizedBox(height: 14),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox.square(dimension: 54, child: photo.thumb()),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    photo.name,
                    style: _bold,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (from != null) ...[
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Thêm bản sao')),
                  ButtonSegment(value: true, label: Text('Chuyển ảnh')),
                ],
                selected: {move},
                onSelectionChanged: (v) => update(() => move = v.first),
              ),
            ],
            const SizedBox(height: 14),
            _AlbumRow(
              title: 'Tạo album mới',
              subtitle: 'Của bạn',
              cover: const Icon(Icons.add),
              onTap: () => Navigator.pop(c, 'new'),
            ),
            for (final b in books) ...[
              const SizedBox(height: 9),
              _AlbumRow(
                title: b.name,
                subtitle: b.personal!.ids.contains(photo.id)
                    ? 'Đã có ảnh này'
                    : b.count,
                cover:
                    b.front?.thumb() ??
                    const Icon(Icons.photo_library_outlined),
                onTap: () {
                  if (!move && b.personal!.ids.contains(photo.id)) return;
                  Navigator.pop(c, b.id);
                },
              ),
            ],
            if (from != null)
              TextButton(
                onPressed: () => Navigator.pop(c, 'drop'),
                child: Text(
                  'Gỡ ảnh khỏi album này',
                  style: TextStyle(color: colors.error),
                ),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted || !host.mounted) return;
    if (action == 'new') {
      await _editBook(
        initial: photo,
        moveFrom: move ? from?.title : null,
        host: host,
      );
    } else if (action == 'drop') {
      await _write(
        (s) => s.saveAlbum(from!.without(photo.id), previous: from.title),
        success: 'Ảnh vẫn còn trong Kỷ niệm.',
      );
    } else {
      final b = books.firstWhere((b) => b.id == action).personal!;
      await _write(
        (s) => s.saveAlbum(
          MemoryAlbum(b.title, [...b.ids, photo.id], b.cover),
          previous: b.title,
          moveFrom: move ? from?.title : null,
          moveId: photo.id,
        ),
        success: '${move ? "Đã chuyển" : "Đã thêm"} vào ${b.title}',
      );
    }
  }

  Future<void> _editBook({
    MemoryAlbum? existing,
    _Picture? initial,
    String? moveFrom,
    BuildContext? host,
  }) async {
    if (_store == null) {
      _note('Không mở được Kỷ niệm.');
      return;
    }
    final books = _books;
    final name = await showModalBottomSheet<String>(
      context: host ?? context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _BookEditor(
        store: _store!,
        books: books,
        existing: existing,
        initial: initial,
        moveFrom: moveFrom,
      ),
    );
    if (!mounted || name == null) return;
    if (name.isEmpty) {
      _go(library: true);
      _note('Đã xóa album và giữ lại ảnh.');
    } else if (existing == null) {
      _go(library: true);
      _focusKey = _customId(name);
      _note('Đã tạo album $name');
    } else {
      _focusAlbum(_customId(name));
      _note('Đã cập nhật album.');
    }
  }
}

class _BookEditor extends StatefulWidget {
  const _BookEditor({
    required this.store,
    required this.books,
    this.existing,
    this.initial,
    this.moveFrom,
  });
  final MemoryStore store;
  final List<_Book> books;
  final MemoryAlbum? existing;
  final _Picture? initial;
  final String? moveFrom;
  @override
  State<_BookEditor> createState() => _BookEditorState();
}

class _BookEditorState extends State<_BookEditor> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _selected = <String>{
    ...?widget.existing?.ids,
    if (widget.initial != null) widget.initial!.id,
  };
  late String? _cover = widget.existing?.cover ?? widget.initial?.id;
  late final _pictures = <String, _Picture>{
    for (final p in widget.books.first.photos) p.id: p,
  };
  late final _order = [
    ..._selected,
    ..._pictures.keys.where((id) => !_selected.contains(id)),
  ];
  final _imports = <String, AlbumImport>{};
  final _scroll = ScrollController();
  bool _coverMode = false, _busy = false;
  String? _error;
  @override
  void dispose() {
    _title.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await ImagePicker().pickMultiImage(
        requestFullMetadata: false,
      );
      if (!mounted) return;
      final fresh = <String>[];
      for (final f in files) {
        final id = 'picked:${_imports.length}';
        final name = f.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
        final file = File(f.path);
        _imports[id] = (title: name.isEmpty ? 'Ảnh của tôi' : name, file: file);
        _pictures[id] = _Picture(id, name, FileImage(file), 'Của bạn');
        fresh.add(id);
        _selected.add(id);
        _cover ??= id;
      }
      _order.insertAll(0, fresh);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (_) {
      _error = 'Không mở được thư viện máy.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({bool delete = false}) async {
    if (_busy) return;
    final old = widget.existing;
    final name = _title.text.trim();
    if (delete) {
      final yes = await _confirmRemoval(
        context,
        'Xóa album?',
        'Album “${old!.title}” sẽ bị xóa. Tất cả ảnh vẫn nằm trong Kỷ niệm.',
        'Xóa album',
      );
      if (!yes || !mounted) return;
    } else {
      if (name.isEmpty) {
        setState(() => _error = 'Nhập tên album để tiếp tục.');
        return;
      }
      if (name != old?.title &&
          widget.books.any((b) => b.name.toLowerCase() == name.toLowerCase())) {
        setState(() => _error = 'Tên này đã được dùng. Hãy chọn tên khác.');
        return;
      }
    }
    setState(() => _busy = true);
    try {
      if (delete) {
        await widget.store.deleteAlbum(old!.title);
      } else {
        await widget.store.saveAlbum(
          MemoryAlbum(name, _selected, _cover),
          previous: old?.title,
          imports: _imports,
          moveFrom: widget.moveFrom,
          moveId: widget.initial?.id,
        );
      }
      if (mounted) Navigator.pop(context, delete ? '' : name);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Không lưu được album. Kiểm tra ảnh đã chọn và dung lượng máy.';
        });
      }
    }
  }

  void _toggle(String id) {
    setState(() {
      _error = null;
      if (_coverMode) {
        _cover = id;
        _selected.add(id);
        _coverMode = false;
      } else {
        if (!_selected.add(id)) _selected.remove(id);
        if (!_selected.contains(_cover)) _cover = _selected.firstOrNull;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final edit = widget.existing != null;
    final cover = _pictures[_cover];
    final size = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, keyboard),
          child: SingleChildScrollView(
            child: AbsorbPointer(
              absorbing: _busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _Heading(
                          edit ? 'Chỉnh sửa album' : 'Tạo album cá nhân',
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: 'Chọn ảnh bìa',
                        child: GestureDetector(
                          onTap: _order.isEmpty
                              ? null
                              : () => setState(() => _coverMode = !_coverMode),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.square(
                              dimension: 68,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  cover?.thumb() ??
                                      ColoredBox(
                                        color: c.surface,
                                        child: const Icon(
                                          Icons.photo_library_outlined,
                                        ),
                                      ),
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      width: double.infinity,
                                      color: Colors.black54,
                                      padding: const EdgeInsets.all(3),
                                      child: Text(
                                        _coverMode
                                            ? 'Hủy'
                                            : cover == null
                                            ? 'Ảnh bìa'
                                            : 'Đổi bìa',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: TextField(
                          controller: _title,
                          maxLength: 44,
                          onChanged: (_) {
                            if (_error != null) setState(() => _error = null);
                          },
                          decoration: const InputDecoration(
                            labelText: 'Tên album',
                            hintText: 'Mùa hè ở Huế',
                            border: OutlineInputBorder(),
                            counterText: '',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _coverMode
                              ? 'Chọn ảnh bìa'
                              : _selected.isEmpty
                              ? 'Chọn ảnh'
                              : 'Đã chọn ${_selected.length} ảnh',
                          style: _bold,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _pick,
                        icon: const Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 18,
                        ),
                        label: const Text('Thêm từ máy'),
                      ),
                    ],
                  ),
                  if (_order.isNotEmpty)
                    SizedBox(
                      height: (size.height * .40 - keyboard * .4).clamp(
                        150.0,
                        440.0,
                      ),
                      child: GridView.builder(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: _order.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                            ),
                        itemBuilder: (context, i) {
                          final id = _order[i], pic = _pictures[id]!;
                          final checked = _selected.contains(id);
                          return Semantics(
                            label: pic.name,
                            button: true,
                            selected: checked,
                            child: GestureDetector(
                              onTap: () => _toggle(id),
                              child: Container(
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    pic.thumb(240),
                                    if (checked)
                                      DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: _gold,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        width: 21,
                                        height: 21,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: checked
                                              ? _gold
                                              : Colors.black26,
                                          border: Border.all(
                                            color: checked
                                                ? _gold
                                                : Colors.white70,
                                          ),
                                        ),
                                        child: checked
                                            ? const Icon(
                                                Icons.check,
                                                color: _ink,
                                                size: 15,
                                              )
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 10),
                  if (_busy)
                    const LinearProgressIndicator()
                  else if (_error != null)
                    Text(_error!, style: TextStyle(color: c.error))
                  else
                    _Muted(
                      _coverMode
                          ? 'Chạm vào một ảnh để đặt làm bìa album.'
                          : edit
                          ? 'Bỏ chọn để gỡ ảnh. Ảnh vẫn còn trong Kỷ niệm.'
                          : _selected.isEmpty
                          ? 'Bạn có thể tạo album trống.'
                          : 'Ảnh bìa sẽ xuất hiện trong Bộ sưu tập.',
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (edit)
                        IconButton(
                          tooltip: 'Xóa album',
                          onPressed: () => _save(delete: true),
                          icon: Icon(Icons.delete_outline, color: c.error),
                        ),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _save(),
                          icon: const Icon(Icons.check),
                          label: Text(edit ? 'Lưu thay đổi' : 'Tạo album'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

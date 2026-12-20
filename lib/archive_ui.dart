part of 'main.dart';

class _AlbumRow extends StatelessWidget {
  const _AlbumRow({
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.onTap,
  });
  final String title, subtitle;
  final Widget cover;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.surfaceContainer,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: c.outlineVariant),
        borderRadius: BorderRadius.circular(15),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 9, 12, 9),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(dimension: 58, child: cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _bold,
                    ),
                    const SizedBox(height: 3),
                    _Muted(subtitle),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 21, color: c.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
Widget _thumb(MemoryPhoto m) => Image.file(
  m.file,
  fit: BoxFit.cover,
  cacheWidth: 380,
  errorBuilder: (_, _, _) =>
      const Center(child: Icon(Icons.broken_image_outlined)),
);

class _Picture {
  const _Picture(this.id, this.name, this.provider, this.meta, {this.local});
  final String id, name, meta;
  final ImageProvider<Object> provider;
  final MemoryPhoto? local;
  factory _Picture.saved(MemoryPhoto m) => _Picture(
    m.id,
    m.title,
    FileImage(m.file),
    m.source == null ? 'Của bạn · Đã phục hồi' : 'Của bạn · Ảnh gốc',
    local: m,
  );
  ImageProvider<Object> resize(int width) => ResizeImage(
    provider,
    width: width,
    height: width * 2,
    policy: ResizeImagePolicy.fit,
  );
  Widget thumb([int width = 200]) => Image(
    image: resize(width),
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) =>
        const Center(child: Icon(Icons.broken_image_outlined)),
  );
}

class _Book {
  const _Book(
    this.id,
    this.name,
    this.owner,
    this.icon,
    this.photos, {
    this.personal,
    this.cover,
  });
  final String id, name, owner;
  final IconData icon;
  final List<_Picture> photos;
  final _Picture? cover;
  final MemoryAlbum? personal;
  String get count => '${photos.length} ảnh';
  String get subtitle => '$owner · $count';
  _Picture? get front => cover ?? photos.firstOrNull;
}

String _customId(String title) => 'book:$title';

extension _Archive on _HomeState {
  List<MemoryPhoto> get _savedPhotos =>
      _photos.where((p) => p.source == null).toList();
  Set<String> get _favorites => _store?.favorites ?? const <String>{};
  List<_Book> get _books {
    final all = _photos.map(_Picture.saved).toList();
    final index = {for (final p in all) p.id: p};
    List<_Picture> pick(Iterable<String> ids) =>
        ids.map((k) => index[k]).whereType<_Picture>().toList();
    return [
      _Book('all', 'Kỷ niệm', 'Của bạn', Icons.photo_library_outlined, all),
      _Book(
        'liked',
        'Mục yêu thích',
        'Của bạn',
        Icons.favorite_border,
        pick(_favorites),
      ),
      for (final b in _store?.albums ?? const <MemoryAlbum>[])
        _Book(
          _customId(b.title),
          b.title,
          'Của bạn',
          Icons.book_outlined,
          pick(b.ids),
          personal: b,
          cover: index[b.cover],
        ),
    ];
  }

  List<Widget> _albumRows({int? limit}) {
    final books = _books;
    final own = books.where((b) => b.personal != null).toList().reversed;
    return [
      if (own.isEmpty && _store != null)
        _AlbumRow(
          title: 'Tạo album cá nhân',
          subtitle: 'Thêm ảnh từ máy hoặc Kỷ niệm',
          cover: Icon(Icons.add, color: colors.primary),
          onTap: () => _editBook(),
        ),
      for (final b in own.take(limit ?? books.length)) ...[
        _AlbumRow(
          title: b.name,
          subtitle: b.count,
          cover: b.front?.thumb() ?? const Icon(Icons.photo_library_outlined),
          onTap: () => _focusAlbum(b.id),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  SliverGridDelegateWithFixedCrossAxisCount get _layout {
    final scaler = MediaQuery.textScalerOf(context);
    final width = MediaQuery.sizeOf(context).width.clamp(200.0, 650.0);
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      mainAxisExtent: (width - 44) / 3.5 + 38 + scaler.scale(14) * 2.8,
    );
  }

  Widget _grid(List<MemoryPhoto> entries) => GridView.builder(
    physics: const NeverScrollableScrollPhysics(),
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    gridDelegate: _layout,
    itemCount: entries.length,
    itemBuilder: (_, i) => _tile(entries[i]),
  );
  Widget _tile(MemoryPhoto m) => Material(
    color: colors.surfaceContainer,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: BorderSide(color: colors.outlineVariant),
    ),
    child: InkWell(
      onTap: () => _detail(_Picture.saved(m)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _thumb(m)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.title,
                  style: _bold,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '${_date(m.date)} · Đã phục hồi',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _write(
    Future<void> Function(MemoryStore) save, {
    String? success,
  }) async {
    if (_store == null) {
      _note('Không mở được Kỷ niệm.');
      return;
    }
    try {
      await save(_store!);
      if (!mounted) return;
      _refresh();
      if (success != null) _note(success);
    } catch (_) {
      if (mounted) _note('Không cập nhật được Kỷ niệm.');
    }
  }

  Future<void> _detail(_Picture p, [_Book? book]) async {
    final m = p.local;
    final own = book?.personal;
    if (m == null) return;
    final full = await m.restored.exists();
    if (!mounted) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _Sheet(
        children: [
          _Heading(p.name),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: _black,
              child: SizedBox(
                height: MediaQuery.sizeOf(c).height * .38,
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Image(
                    image: p.resize(1280),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _Muted(
            [
              p.meta,
              _date(m.date),
              if (m.source == null && !full) 'Bản xem trước',
            ].join(' · '),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.pop(c, 'album'),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(own == null ? 'Thêm vào album' : 'Sắp xếp ảnh'),
          ),
          if (own != null)
            TextButton.icon(
              onPressed: () => Navigator.pop(c, 'cover'),
              label: const Text('Đặt làm ảnh bìa'),
              icon: const Icon(Icons.bookmark_outline),
            ),
          if (m.source != null)
            TextButton.icon(
              onPressed: () => Navigator.pop(c, 'restore'),
              label: const Text('Phục hồi'),
              icon: const Icon(Icons.tune),
            ),
          if (m.source == null) ...[
            TextButton.icon(
              onPressed: () => Navigator.pop(c, 'share'),
              label: Text(full ? 'Chia sẻ' : 'Chia sẻ bản xem trước'),
              icon: const Icon(Icons.share_outlined),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, 'gallery'),
              child: const Text('Mở thư viện máy'),
            ),
          ],
          TextButton(
            onPressed: () => Navigator.pop(c, 'rename'),
            child: const Text('Đổi tên ảnh'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'remove'),
            child: Text(
              'Gỡ khỏi Kỷ niệm',
              style: TextStyle(color: colors.error),
            ),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    try {
      switch (action) {
        case 'album':
          await _assign(p, own);
        case 'cover':
          await _write(
            (s) => s.saveAlbum(
              MemoryAlbum(own!.title, own.ids, p.id),
              previous: own.title,
            ),
            success: 'Đã đặt làm ảnh bìa',
          );
        case 'restore':
          final data = await m.source!.readAsBytes();
          if (mounted) await _edit(data);
        case 'gallery':
          await Gal.open();
        case 'share':
          final bytes = await (full ? m.restored : m.file).readAsBytes();
          if (mounted) await shareRestoration(context, bytes);
        case 'rename':
          String title = m.title;
          final value = await showDialog<String>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Đổi tên ảnh'),
              scrollable: true,
              content: TextFormField(
                initialValue: title,
                maxLength: 55,
                onChanged: (v) => title = v,
                decoration: const InputDecoration(labelText: 'Tên ảnh'),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Hủy'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, title),
                  child: const Text('Xong'),
                ),
              ],
            ),
          );
          if (mounted && value != null) {
            await _write((s) => s.edit(m, title: value));
          }
        case 'remove':
          final yes = await _confirmRemoval(
            context,
            'Gỡ khỏi Kỷ niệm?',
            'Bản sao trong ứng dụng sẽ bị xóa khỏi tất cả album. Ảnh trong thư viện máy vẫn được giữ lại.',
            'Gỡ',
          );
          if (yes && mounted) await _write((s) => s.remove(m));
      }
    } catch (_) {
      if (mounted) _note('Không mở được ảnh hoặc thư viện máy.');
    }
  }
}

Future<bool> _confirmRemoval(
  BuildContext context,
  String title,
  String message,
  String action,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(message),
          scrollable: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Hủy'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(
                action,
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
            ),
          ],
        ),
      ) ??
      false;
}

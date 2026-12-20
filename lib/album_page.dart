part of 'main.dart';

extension _Shelf on _HomeState {
  List<Widget> _memorySlivers() {
    final books = _books;
    final wheel = _albumFilter == null;
    final index = math.max(
      0,
      books.indexWhere((b) => b.id == (_albumFilter ?? _focusKey)),
    );
    final book = books[index];
    final pics = book.photos;
    final total = wheel ? books.length : pics.length;
    final current = wheel
        ? index
        : _photoPosition.clamp(0, math.max(0, total - 1)).toInt();
    final photo = wheel || total == 0 ? null : pics[current];
    final active = _favorites.contains(photo?.id);
    final c = colors;
    final owned = book.personal;
    void select(int i) {
      if (!mounted || !_library) return;
      if (wheel) {
        _focusKey = books[i].id;
      } else {
        _photoPosition = i;
      }
      _refresh();
    }

    void open(int i, [int at = 0]) {
      if (wheel) {
        _focusAlbum(books[i].id);
        _photoPosition = at;
      } else {
        _detail(pics[i], book);
      }
    }

    Widget number() => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: (current + 1).toString().padLeft(2, '0'),
            style: _bold.copyWith(color: c.primary, fontSize: 16),
          ),
          TextSpan(
            text: '   /   ${total.toString().padLeft(2, '0')}',
            style: TextStyle(color: c.onSurfaceVariant, fontSize: 13),
          ),
        ],
      ),
    );
    Widget control(
      String hint,
      IconData icon,
      VoidCallback tap, {
      bool filled = false,
    }) => IconButton(
      tooltip: hint,
      onPressed: tap,
      style: IconButton.styleFrom(
        backgroundColor: filled ? _gold : c.surfaceContainer,
        foregroundColor: filled ? _ink : c.primary,
        side: filled ? null : BorderSide(color: c.outlineVariant),
        minimumSize: const Size.square(44),
      ),
      icon: Icon(icon, size: 22),
    );
    Widget label(String title, String subtitle, double size) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _bold.copyWith(fontSize: size, letterSpacing: -.7),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: c.onSurfaceVariant),
        ),
      ],
    );
    Widget padded(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: child,
    );
    final dense = MediaQuery.sizeOf(context).height < 720;
    return [
      SliverLayoutBuilder(
        builder: (context, limits) {
          final side = ((limits.crossAxisExtent - 68) / 5).clamp(0.0, 65.0);
          final available =
              limits.viewportMainAxisExtent - limits.precedingScrollExtent;
          final header = dense ? 62.0 : 82.0;
          final bottom = wheel ? (dense ? 136.0 : 158.0) + side : 144.0;
          final stage = (available - header - bottom).clamp(
            wheel ? 172.0 : 205.0,
            600.0,
          );
          return SliverToBoxAdapter(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Column(
                children: [
                  padded(
                    SizedBox(
                      height: header,
                      child: Row(
                        children: [
                          if (wheel) ...[
                            const Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Bộ sưu tập',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: -1,
                                    fontSize: 28,
                                  ),
                                ),
                              ),
                            ),
                            number(),
                            const SizedBox(width: 12),
                            control(
                              'Tạo album cá nhân',
                              Icons.add,
                              () => _editBook(),
                              filled: true,
                            ),
                          ] else ...[
                            Expanded(
                              child: label(book.name, book.subtitle, 23),
                            ),
                            if (owned != null)
                              control(
                                'Chỉnh sửa album',
                                Icons.edit_outlined,
                                () => _editBook(existing: owned),
                              ),
                            const SizedBox(width: 8),
                            control('Về bộ sưu tập', Icons.close, () {
                              _albumFilter = null;
                              _refresh();
                            }),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (total == 0)
                    SizedBox(
                      height: math.max(235.0, stage),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(book.icon, size: 44, color: c.primary),
                            const SizedBox(height: 12),
                            _Heading(
                              book.id == 'all'
                                  ? 'Chưa có ảnh trong Kỷ niệm'
                                  : owned != null
                                  ? 'Album chưa có ảnh'
                                  : 'Chưa có ảnh yêu thích',
                            ),
                            const SizedBox(height: 8),
                            if (book.id == 'all') ...[
                              const _Muted(
                                'Ảnh đã lưu và ảnh thêm vào album sẽ hiện ở đây.',
                              ),
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                ),
                                onPressed: _picking ? null : () => _open(),
                                label: const Text('Chọn ảnh từ máy'),
                              ),
                            ] else if (owned != null) ...[
                              const _Muted(
                                'Chọn ảnh trong Kỷ niệm hoặc thêm từ máy.',
                              ),
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                icon: const Icon(Icons.add),
                                onPressed: () => _editBook(existing: owned),
                                label: const Text('Thêm ảnh'),
                              ),
                            ] else
                              const _Muted(
                                'Chạm vào trái tim trên ảnh để đánh dấu.',
                              ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    Container(
                      height: stage,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: .50,
                          colors: [
                            c.primary.withValues(alpha: .18),
                            c.primary.withValues(alpha: 0),
                          ],
                        ),
                      ),
                      child: AlbumCarousel(
                        key: ValueKey(wheel ? 'shelf' : book.id),
                        albums: wheel,
                        count: total,
                        index: current,
                        image: (i) => wheel
                            ? books[i].front?.resize(460)
                            : pics[i].resize(800),
                        title: (i) => wheel ? books[i].name : pics[i].name,
                        icon: wheel ? (i) => books[i].icon : null,
                        onChanged: select,
                        onTap: open,
                      ),
                    ),
                    if (wheel)
                      SizedBox(
                        height: dense ? 33 : 55,
                        child: Center(
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              for (
                                int i = math.max(0, index - 5);
                                i < math.min(books.length, index + 6);
                                i++
                              )
                                Semantics(
                                  label: books[i].name,
                                  button: true,
                                  selected: index == i,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => select(i),
                                    child: SizedBox(
                                      height: 30,
                                      width: index == i ? 36 : 21,
                                      child: Center(
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          height: 6,
                                          width: index == i ? 22 : 6,
                                          decoration: BoxDecoration(
                                            color: index == i
                                                ? c.primary
                                                : c.outline,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (wheel) padded(const Divider(height: 1)),
                    padded(
                      SizedBox(
                        height: wheel ? 76 : 78,
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => open(current),
                                child: label(
                                  wheel ? book.name : photo!.name,
                                  wheel ? book.subtitle : photo!.meta,
                                  wheel ? 22 : 19,
                                ),
                              ),
                            ),
                            if (wheel)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 19,
                                  ),
                                  minimumSize: const Size(60, 44),
                                ),
                                onPressed: () => open(index),
                                child: const Text('Mở'),
                              )
                            else ...[
                              control(
                                'Thêm vào album',
                                Icons.add_photo_alternate_outlined,
                                () => _assign(photo!, owned),
                              ),
                              const SizedBox(width: 8),
                              control(
                                active
                                    ? 'Bỏ yêu thích'
                                    : 'Thêm vào Mục yêu thích',
                                active ? Icons.favorite : Icons.favorite_border,
                                () =>
                                    _write((s) => s.toggleFavorite(photo!.id)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (wheel)
                      padded(
                        SizedBox(
                          height: side,
                          child: pics.isEmpty
                              ? Align(
                                  alignment: Alignment.centerLeft,
                                  child: _Muted(
                                    book.id == 'all'
                                        ? 'Ảnh đã lưu và ảnh thêm vào album sẽ hiện ở đây.'
                                        : owned != null
                                        ? 'Chọn Mở để thêm ảnh.'
                                        : 'Chưa có ảnh yêu thích.',
                                  ),
                                )
                              : Row(
                                  children: [
                                    for (
                                      int i = 0;
                                      i < math.min(5, pics.length);
                                      i++
                                    ) ...[
                                      if (i != 0) const SizedBox(width: 8),
                                      Semantics(
                                        button: true,
                                        label: 'Mở ảnh ${pics[i].name}',
                                        child: GestureDetector(
                                          onTap: () => open(index, i),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            child: SizedBox.square(
                                              dimension: side,
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  pics[i].thumb(),
                                                  if (i == 4 && pics.length > 5)
                                                    ColoredBox(
                                                      color: Colors.black54,
                                                      child: Center(
                                                        child: Text(
                                                          '+${pics.length - 4}',
                                                          style: _bold.copyWith(
                                                            color: Colors.white,
                                                            fontSize: 17,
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
                                    ],
                                  ],
                                ),
                        ),
                      )
                    else ...[
                      padded(const Divider(height: 1)),
                      const SizedBox(height: 12),
                      number(),
                    ],
                    const SizedBox(height: 21),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ];
  }
}

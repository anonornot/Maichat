import 'package:flutter/material.dart';

import '../models/view_prefs.dart';
import 'avatar_image.dart';
import 'photo_surface.dart';

/// Opens one picture full screen — pinchable, and flickable away — for the
/// places that hold a bare picture *reference* rather than a gallery record: a
/// photograph attached to a message, the picture the image studio has just made.
///
/// The gallery has its own viewer ([ImageViewerScreen]) because it can also
/// rename, star, delete and set an avatar; none of that applies to a picture that
/// is part of a transcript, so this stays a viewer and nothing else.
Future<void> showPictureViewer(
  BuildContext context, {
  required List<String> refs,
  int index = 0,
  String title = '',
  AppSkin? messenger,
  Object? flightGroup,
  String? portrait,
}) {
  final pictures = refs.where((r) => r.trim().isNotEmpty).toList();
  if (pictures.isEmpty) return Future<void>.value();
  return Navigator.of(context).push(
    // See-through, so a picture flicked away leaves the chat visible behind it.
    photoRoute<void>(
      (_) => PictureViewerScreen(
        refs: pictures,
        initialIndex: index.clamp(0, pictures.length - 1),
        title: title,
        messenger: messenger,
        flightGroup: flightGroup,
        portrait: portrait,
      ),
    ),
  );
}

class PictureViewerScreen extends StatefulWidget {
  const PictureViewerScreen({
    super.key,
    required this.refs,
    this.initialIndex = 0,
    this.title = '',
    this.messenger,
    this.flightGroup,
    this.portrait,
  });

  final List<String> refs;
  final int initialIndex;
  final String title;
  final AppSkin? messenger;
  final Object? flightGroup;
  final String? portrait;

  @override
  State<PictureViewerScreen> createState() => _PictureViewerScreenState();
}

class _PictureViewerScreenState extends State<PictureViewerScreen> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late final PhotoPager _pager = PhotoPager(
    controller: _pages,
    pageCount: widget.refs.length,
  );
  late int _index = widget.initialIndex;

  /// How near the picture is to being flicked away, 0 → 1.
  final ValueNotifier<double> _leaving = ValueNotifier<double>(0);

  @override
  void dispose() {
    _pages.dispose();
    _leaving.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.refs.length > 1;
    return Scaffold(
      // Painted by [PhotoBackdrop] instead, so it thins out as the picture goes.
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: widget.messenger != null
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: PhotoFade(
                leaving: _leaving,
                child: AppBar(
                  backgroundColor: Colors.black.withValues(alpha: 0.35),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  title: Text(widget.title),
                  actions: [
                    if (many)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Center(
                          child: Text(
                            '${_index + 1} / ${widget.refs.length}',
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
      body: Stack(
        children: [
          Positioned.fill(child: PhotoBackdrop(leaving: _leaving)),
          if (widget.messenger == AppSkin.instagram)
            Positioned.fill(
              child: PhotoFade(
                leaving: _leaving,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xff100910), Color(0xff151422)],
                    ),
                  ),
                ),
              ),
            ),
          PageView.builder(
            controller: _pages,
            // Switched off and driven by hand, so each picture's own surface owns
            // every touch on it — see [PhotoSurface].
            physics: const NeverScrollableScrollPhysics(),
            itemCount: widget.refs.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => _Page(
              key: ValueKey('picture-page-${widget.refs[i]}'),
              ref: widget.refs[i],
              flightTag: widget.flightGroup == null
                  ? null
                  : (widget.flightGroup, i),
              instagram: widget.messenger == AppSkin.instagram,
              leaving: _leaving,
              onDismiss: () => Navigator.of(context).maybePop(),
              onPageDrag: many ? _pager.drag : null,
              onPageSettle: many ? _pager.settle : null,
            ),
          ),
          if (widget.messenger case final skin?)
            Align(
              alignment: Alignment.topCenter,
              child: PhotoFade(
                leaving: _leaving,
                child: _MessengerHeader(
                  skin: skin,
                  title: widget.title,
                  portrait: widget.portrait,
                  index: _index,
                  count: widget.refs.length,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({
    super.key,
    required this.ref,
    required this.instagram,
    required this.flightTag,
    required this.leaving,
    required this.onDismiss,
    this.onPageDrag,
    this.onPageSettle,
  });

  final String ref;
  final bool instagram;
  final Object? flightTag;
  final ValueNotifier<double> leaving;
  final VoidCallback onDismiss;
  final ValueChanged<double>? onPageDrag;
  final ValueChanged<double>? onPageSettle;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final provider = avatarImage(
      ref,
      displaySize: media.size.longestSide,
      devicePixelRatio: media.devicePixelRatio,
    );
    final picture = Center(
      child: provider == null
          ? const Icon(
              Icons.broken_image_outlined,
              color: Colors.white38,
              size: 64,
            )
          : Padding(
              padding: EdgeInsets.symmetric(horizontal: instagram ? 10 : 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(instagram ? 18 : 0),
                child: Image(
                  image: provider,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white38,
                    size: 64,
                  ),
                ),
              ),
            ),
    );
    return PhotoSurface(
      dismissProgress: leaving,
      onDismiss: onDismiss,
      onPageDrag: onPageDrag,
      onPageSettle: onPageSettle,
      child: flightTag == null
          ? picture
          : Hero(
              tag: flightTag!,
              child: SizedBox.expand(child: picture),
            ),
    );
  }
}

class _MessengerHeader extends StatelessWidget {
  const _MessengerHeader({
    required this.skin,
    required this.title,
    required this.portrait,
    required this.index,
    required this.count,
  });
  final AppSkin skin;
  final String title;
  final String? portrait;
  final int index, count;

  @override
  Widget build(BuildContext context) {
    final ig = skin == AppSkin.instagram;
    final tg = skin == AppSkin.telegram;
    final avatar = ig
        ? avatarImage(
            portrait ?? '',
            displaySize: 30,
            devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          )
        : null;
    final icons = ig
        ? [Icons.add_circle_outline, Icons.file_download_outlined]
        : tg
        ? [Icons.brush, Icons.forward, Icons.more_vert]
        : [
            Icons.file_download_outlined,
            Icons.shortcut,
            Icons.add_circle_outline,
            Icons.more_vert,
          ];
    return ColoredBox(
      color: ig
          ? Colors.transparent
          : tg
          ? Colors.black
          : const Color(0xff081012),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: ig ? 'Close' : 'Back',
                  icon: Icon(
                    ig ? Icons.close : Icons.arrow_back,
                    color: Colors.white,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                if (ig)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: CircleAvatar(
                      radius: 15,
                      foregroundImage: avatar,
                      child: const Icon(Icons.person, size: 18),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const Text(
                        'Photo',
                        style: TextStyle(fontSize: 13, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                for (final icon in icons)
                  SizedBox(
                    width: 38,
                    child: Icon(icon, size: 22, color: Colors.white),
                  ),
              ],
            ),
            if (tg)
              Text(
                '${index + 1} of $count',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
          ],
        ),
      ),
    );
  }
}

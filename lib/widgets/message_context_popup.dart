import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/view_prefs.dart';

@immutable
class MessengerMenuItem<T> {
  const MessengerMenuItem({
    required this.value,
    required this.label,
    required this.icon,
    this.enabled = true,
    this.primary = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool enabled;
  final bool primary;
}

/// Shows actions for a single turn. [anchor] is the bubble's paint bounds in
/// the root navigator's overlay, not the bounds of the list row or avatar.
Future<T?> showMessengerMessageMenu<T extends Object>({
  required BuildContext context,
  required AppSkin skin,
  required Rect anchor,
  required List<MessengerMenuItem<T>> items,
  required bool outgoing,
}) {
  if (items.isEmpty) return Future<T?>.value();
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push<T>(
    _MessageMenuRoute<T>(
      skin: skin,
      anchor: anchor,
      outgoing: outgoing,
      items: List.unmodifiable(items),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      // Stealing focus from an open composer would hide its keyboard and move
      // the selected turn away from the supplied anchor on some layouts.
      requestFocus: MediaQuery.viewInsetsOf(context).bottom == 0,
    ),
  );
}

class _MessageMenuRoute<T extends Object> extends PopupRoute<T> {
  _MessageMenuRoute({
    required this.skin,
    required this.anchor,
    required this.outgoing,
    required this.items,
    required this.themes,
    required this.barrierLabel,
    required this.reducedMotion,
    required super.requestFocus,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final AppSkin skin;
  final Rect anchor;
  final bool outgoing;
  final List<MessengerMenuItem<T>> items;
  final CapturedThemes themes;
  final bool reducedMotion;

  @override
  final String barrierLabel;
  @override
  bool get barrierDismissible => true;
  @override
  Color? get barrierColor => null; // Paint around, not over, the selected turn.
  @override
  Duration get transitionDuration => reducedMotion
      ? Duration.zero
      : Duration(milliseconds: skin == AppSkin.instagram ? 200 : 160);
  @override
  Duration get reverseTransitionDuration =>
      reducedMotion || skin == AppSkin.instagram
      ? Duration.zero
      : const Duration(milliseconds: 160);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(_MessageMenu<T>(route: this));
}

class _MessageMenu<T extends Object> extends StatefulWidget {
  const _MessageMenu({required this.route});
  final _MessageMenuRoute<T> route;

  @override
  State<_MessageMenu<T>> createState() => _MessageMenuState<T>();
}

class _MessageMenuState<T extends Object> extends State<_MessageMenu<T>> {
  _MessageMenuRoute<T> get route => widget.route;
  bool more = false;

  // Telegram's panel lingers after the scrim clears. During a pop the route
  // clock runs backwards: at 40, 80 and 120 ms its values are .75, .5 and .25.
  static final _telegramExit = CatmullRomCurve(const [
    Offset(.25, .08),
    Offset(.5, .25),
    Offset(.75, .63),
  ]);
  late final _panelOpacity = CurvedAnimation(
    parent: route.animation!,
    curve: Curves.linear,
    reverseCurve: route.skin == AppSkin.telegram ? _telegramExit : null,
  );
  late final _backdropOpacity = CurvedAnimation(
    parent: route.animation!,
    curve: Curves.linear,
    reverseCurve: route.skin == AppSkin.telegram ? const Interval(.8, 1) : null,
  );

  @override
  void dispose() {
    _panelOpacity.dispose();
    _backdropOpacity.dispose();
    super.dispose();
  }

  void _choose(T? value) {
    if (route.isCurrent) Navigator.pop<T>(context, value);
  }

  void _toggleMore() => setState(() => more = !more);

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final ime = MediaQuery.viewInsetsOf(context);
    final insets = EdgeInsets.fromLTRB(
      math.max(padding.left, ime.left),
      math.max(padding.top, ime.top),
      math.max(padding.right, ime.right),
      math.max(padding.bottom, ime.bottom),
    );
    final wa = route.skin == AppSkin.whatsapp;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: FadeTransition(
            opacity: _backdropOpacity,
            child: CustomPaint(
              painter: _SelectionPaint(
                route.anchor,
                route.skin,
                route.outgoing,
                insets,
              ),
            ),
          ),
        ),
        Padding(
          padding: insets + (wa ? EdgeInsets.zero : const EdgeInsets.all(8)),
          child: LayoutBuilder(
            builder: (context, bounds) {
              if (bounds.biggest.isEmpty) return const SizedBox.shrink();
              final localizations = MaterialLocalizations.of(context);
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              final panelWidth = math.min(
                bounds.maxWidth,
                (route.skin == AppSkin.instagram ? 176.0 : 204.0) *
                    scale.clamp(1.0, 1.6),
              );
              if (wa) {
                return Align(
                  alignment: Alignment.topCenter,
                  child: _menuSemantics(_toolbar(bounds, panelWidth)),
                );
              }
              final items = route.items;
              final primary = items.where((item) => item.primary).toList();
              // With no quick actions configured, don't open onto an empty menu.
              final split =
                  route.skin == AppSkin.instagram &&
                  primary.isNotEmpty &&
                  primary.length < items.length;
              final visible = !split
                  ? items
                  : more
                  ? items.where((i) => !i.primary)
                  : primary;
              final anchor = route.anchor.shift(
                Offset(-insets.left - 8, -insets.top - 8),
              );
              return CustomSingleChildLayout(
                delegate: _BubbleMenuLayout(
                  anchor,
                  panelWidth,
                  route.outgoing,
                  beside: route.skin == AppSkin.telegram,
                ),
                child: _menuSemantics(
                  _panel(
                    visible,
                    footer: split
                        ? _row(
                            more
                                ? localizations.backButtonTooltip
                                : localizations.moreButtonTooltip,
                            more ? Icons.arrow_back : Icons.more_horiz,
                            _toggleMore,
                          )
                        : null,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _menuSemantics(Widget child) {
    final surface = Semantics(
      key: const Key('messenger-message-menu'),
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: MaterialLocalizations.of(context).popupMenuLabel,
      child: child,
    );
    if (route.reducedMotion) return surface;
    if (route.skin == AppSkin.instagram) {
      // The backdrop enters alone; the full-sized panel appears in one frame.
      // Don't leave invisible controls in the hit-test or semantics tree.
      return AnimatedBuilder(
        animation: route.animation!,
        child: surface,
        builder: (_, child) =>
            route.animation!.isCompleted ? child! : const SizedBox.shrink(),
      );
    }
    return FadeTransition(opacity: _panelOpacity, child: surface);
  }

  Widget _toolbar(BoxConstraints bounds, double panelWidth) {
    final loc = MaterialLocalizations.of(context);
    final slots = bounds.maxWidth ~/ kMinInteractiveDimension;
    final primary = route.items.where((item) => item.primary);
    final needsMore =
        primary.length != route.items.length ||
        primary.length > math.min(4, slots - 1);
    final quick = primary
        .take((slots - (needsMore ? 2 : 1)).clamp(0, 4))
        .toList();
    final rest = route.items.where((item) => !quick.contains(item));
    final back = _icon(
      loc.backButtonTooltip,
      Icons.arrow_back,
      () => _choose(null),
    );
    final buttons = [
      back,
      if (slots > quick.length + (rest.isEmpty ? 1 : 2))
        Text('1', style: TextStyle(color: _ink, fontSize: 18)),
      const Spacer(),
      for (final item in quick)
        _icon(
          item.label,
          item.icon,
          item.enabled ? () => _choose(item.value) : null,
        ),
      if (rest.isNotEmpty)
        _icon(loc.moreButtonTooltip, Icons.more_vert, _toggleMore),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // If the keyboard leaves room for only one row, give that row to the
        // overflow list once it's opened; system back and outside still dismiss.
        if (!more || bounds.maxHeight >= 112)
          Material(
            color: _surface,
            elevation: 3,
            child: SizedBox(
              height: math.min(56, bounds.maxHeight),
              child: slots >= 2
                  ? Row(children: buttons)
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(width: 96, child: Row(children: buttons)),
                    ),
            ),
          ),
        if (more && rest.isNotEmpty)
          Flexible(
            child: SizedBox(width: panelWidth, child: _panel(rest)),
          ),
      ],
    );
  }

  Color get _surface {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (!dark) return Colors.white;
    return switch (route.skin) {
      AppSkin.telegram => const Color(0xff253342),
      AppSkin.whatsapp => const Color(0xff202c33),
      AppSkin.instagram => const Color(0xff22262c),
      AppSkin.maichat => const Color(0xff262626),
    };
  }

  Color get _ink => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xfff2f4f6)
      : const Color(0xff191c1e);

  Widget _icon(String label, IconData icon, VoidCallback? tap) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        onPressed: tap,
        color: _ink,
        icon: Icon(icon, semanticLabel: label),
      ),
    ),
  );

  Widget _panel(Iterable<MessengerMenuItem<T>> items, {Widget? footer}) =>
      Material(
        color: _surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        borderRadius: BorderRadius.circular(
          route.skin == AppSkin.instagram ? 20 : 12,
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in items)
                _row(
                  item.label,
                  item.icon,
                  item.enabled ? () => _choose(item.value) : null,
                ),
              if (footer != null) ...[const Divider(height: 1), footer],
            ],
          ),
        ),
      );

  Widget _row(String label, IconData icon, VoidCallback? tap) {
    final ink = tap == null ? _ink.withValues(alpha: .42) : _ink;
    return Semantics(
      button: true,
      enabled: tap != null,
      child: InkWell(
        onTap: tap,
        canRequestFocus: tap != null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Icon(icon, size: 21, color: ink),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(color: ink, fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Work in the inset-safe viewport. Prefer below, then above. If the message
/// fills the screen, overlap it rather than squeezing the menu to zero height.
class _BubbleMenuLayout extends SingleChildLayoutDelegate {
  const _BubbleMenuLayout(
    this.anchor,
    this.width,
    this.outgoing, {
    required this.beside,
  });
  final bool beside;
  bool _fitsBeside(double viewport) =>
      beside &&
      (outgoing ? anchor.left : viewport - anchor.right) >= width + gap;
  final Rect anchor;
  final double width;
  final bool outgoing;
  static const gap = 6.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final h = constraints.maxHeight;
    final outside = math.max(anchor.top - gap, h - anchor.bottom - gap);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: !_fitsBeside(constraints.maxWidth) && outside >= 144
          ? math.min(outside, h)
          : h,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (_fitsBeside(size.width)) {
      return Offset(
        outgoing ? anchor.left - gap - width : anchor.right + gap,
        (anchor.center.dy - childSize.height / 2).clamp(
          0.0,
          size.height - childSize.height,
        ),
      );
    }
    final x = outgoing ? anchor.right - childSize.width : anchor.left;
    final below = anchor.bottom + gap;
    final above = anchor.top - gap - childSize.height;
    final end = size.height - childSize.height;
    final y = below <= end
        ? below
        : above >= 0
        ? above
        : end;
    return Offset(x.clamp(0, size.width - childSize.width), y.clamp(0, end));
  }

  @override
  bool shouldRelayout(_BubbleMenuLayout old) =>
      anchor != old.anchor ||
      width != old.width ||
      outgoing != old.outgoing ||
      beside != old.beside;
}

class _SelectionPaint extends CustomPainter {
  const _SelectionPaint(this.anchor, this.skin, this.outgoing, this.insets);
  final Rect anchor;
  final AppSkin skin;
  final bool outgoing;
  final EdgeInsets insets;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    final safe = insets.deflateRect(screen);
    if (skin == AppSkin.whatsapp) {
      final row = Rect.fromLTRB(
        0,
        anchor.top,
        size.width,
        anchor.bottom,
      ).intersect(Rect.fromLTRB(0, safe.top, size.width, safe.bottom));
      if (!row.isEmpty) {
        canvas.drawRect(row, Paint()..color = const Color(0x5034b777));
      }
      return;
    }
    // Clip out the real bubble rather than rebuilding or taking a screenshot
    // of its text. Large, partially visible messages cost no extra memory.
    final radius = BorderRadius.circular(skin == AppSkin.instagram ? 21 : 16);
    final shape = skin != AppSkin.telegram
        ? radius
        : radius.copyWith(
            bottomLeft: outgoing ? null : Radius.zero,
            bottomRight: outgoing ? Radius.zero : null,
          );
    final scrim = Path()..addRect(screen);
    if (!anchor.isEmpty && anchor.overlaps(safe)) {
      final cutout = Path()..addRRect(shape.toRRect(anchor));
      scrim
        ..fillType = PathFillType.evenOdd
        ..addPath(
          Path.combine(PathOperation.intersect, cutout, Path()..addRect(safe)),
          Offset.zero,
        );
    }
    canvas.drawPath(
      scrim,
      Paint()
        ..color = skin == AppSkin.telegram
            ? const Color(0x26000000)
            : const Color(0x80000000),
    );
  }

  @override
  bool shouldRepaint(_SelectionPaint old) =>
      anchor != old.anchor ||
      skin != old.skin ||
      outgoing != old.outgoing ||
      insets != old.insets;
}

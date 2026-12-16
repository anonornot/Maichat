import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart' show MaiChatApp;
import '../models/appearance.dart';
import '../models/view_prefs.dart';
import '../state/app_state.dart';
import '../widgets/messenger_bubble_colors.dart';
import '../widgets/telegram_wallpaper.dart';
import '../widgets/wa_bubble_shape.dart';

class SkinsScreen extends StatelessWidget {
  const SkinsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final selected = context.select((AppState s) => s.viewPrefs.skin);
    final appearance = context.select((AppState s) => s.appearance);
    return Scaffold(
      appBar: AppBar(title: const Text('Skins')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final skin in AppSkin.values)
              _SkinCard(
                skin: skin,
                selected: skin == selected,
                theme: MaiChatApp.themeFor(
                  null,
                  Theme.of(context).brightness,
                  Color(appearance.seedColor),
                  skin: skin,
                  expressive: appearance.expressive,
                  palette: appearance.palette,
                  fontFamily: appearance.fontFamily,
                  amoled: appearance.mode == AppThemeMode.amoled,
                ),
                onTap: () => context.read<AppState>().setSkin(skin),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({
    required this.skin,
    required this.selected,
    required this.theme,
    required this.onTap,
  });
  final AppSkin skin;
  final bool selected;
  final ThemeData theme;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final label = switch (skin) {
      AppSkin.maichat => 'MaiChat',
      AppSkin.whatsapp => 'WhatsApp',
      AppSkin.telegram => 'Telegram',
      AppSkin.instagram => 'Instagram',
    };
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      key: ValueKey('skin-${skin.name}'),
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        margin: const EdgeInsets.only(bottom: 16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              Theme(data: theme, child: _ConversationPreview(skin)),
              ListTile(
                title: Text(label),
                trailing: Icon(
                  selected ? Icons.check_circle : Icons.radio_button_off,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConversationPreview extends StatelessWidget {
  const _ConversationPreview(this.skin);
  final AppSkin skin;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return ColoredBox(
      color: skin == AppSkin.whatsapp
          ? Color(dark ? 0xff0b141a : 0xffefeae2)
          : scheme.surface,
      child: Stack(
        children: [
          if (skin == AppSkin.telegram)
            Positioned.fill(child: CustomPaint(painter: ChatWallpaper(dark))),
          if (skin == AppSkin.whatsapp)
            Positioned.fill(
              child: Image.asset(
                'assets/chat/doodles.png',
                fit: BoxFit.cover,
                color: dark ? Colors.white24 : Colors.black26,
                colorBlendMode: BlendMode.srcIn,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _PreviewBubble(
                  skin: skin,
                  outgoing: false,
                  text: 'Coffee after the walk?',
                ),
                const SizedBox(height: 8),
                _PreviewBubble(
                  skin: skin,
                  outgoing: true,
                  text: 'Meet you at the café.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.skin,
    required this.outgoing,
    required this.text,
  });
  final AppSkin skin;
  final bool outgoing;
  final String text;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final (fill, ink) = switch (skin) {
      AppSkin.maichat =>
        outgoing
            ? (scheme.primaryContainer, scheme.onPrimaryContainer)
            : (scheme.surfaceContainerHighest, scheme.onSurface),
      AppSkin.whatsapp => (
        Color(
          outgoing
              ? (dark ? 0xff005c4b : 0xffd9fdd3)
              : (dark ? 0xff1f272a : 0xffffffff),
        ),
        Color(dark ? 0xffe9edef : 0xff111b21),
      ),
      AppSkin.telegram => (
        Color(
          dark
              ? 0xff25303c
              : outgoing
              ? 0xffeffedd
              : 0xffffffff,
        ),
        dark ? Colors.white : Colors.black,
      ),
      AppSkin.instagram => (
        Color(dark ? 0xff262626 : 0xffeeeeee),
        dark || outgoing ? Colors.white : Colors.black,
      ),
    };
    final gradient = switch (skin) {
      AppSkin.instagram when outgoing => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: instagramOutgoingColors,
      ),
      AppSkin.telegram when dark && outgoing => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: telegramOutgoingDarkColors,
      ),
      _ => null,
    };
    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: gradient == null ? fill : null,
          gradient: gradient,
          shape: skin == AppSkin.whatsapp
              ? WaBubbleShape(fromMe: outgoing, showTail: true)
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    skin == AppSkin.instagram ? 22 : 12,
                  ),
                ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ink),
          ),
        ),
      ),
    );
  }
}

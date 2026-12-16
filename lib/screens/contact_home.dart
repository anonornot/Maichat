import 'dart:convert';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/conversation.dart';
import '../models/view_prefs.dart';
import '../state/app_state.dart';
import '../widgets/app_drawer.dart';
import '../widgets/character_avatar.dart';
import '../widgets/character_start_picker.dart';
import '../widgets/startup_screen.dart';
import 'chat_screen.dart';
import 'home_screen.dart' show ProviderSetupBanner;

class ContactHome extends StatefulWidget {
  const ContactHome({super.key});
  @override
  State<ContactHome> createState() => _ContactHomeState();
}

class _ContactHomeState extends State<ContactHome> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final skin = state.viewPrefs.skin;
    final custom = skin != AppSkin.maichat;
    final instagram = skin == AppSkin.instagram;
    final telegram = skin == AppSkin.telegram;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final diameter = switch (skin) {
      AppSkin.telegram => 54.0,
      AppSkin.instagram => 52.0,
      AppSkin.whatsapp => 48.0,
      AppSkin.maichat => 48.0,
    };
    final direct = <String, Conversation>{};
    final groups = <String, Conversation>{};
    for (final chat in state.conversations) {
      final index = chat.isGroup ? groups : direct;
      final key = chat.isGroup
          ? jsonEncode(chat.memberIds.toList()..sort())
          : chat.characterId;
      if (key != null &&
          (index[key] == null ||
              chat.updatedAt.isAfter(index[key]!.updatedAt))) {
        index[key] = chat;
      }
    }
    final people =
        state.characters
            .where((c) => c.displayName.toLowerCase().contains(query))
            .toList()
          ..sort((a, b) {
            final recent = (direct[b.id]?.updatedAt.microsecondsSinceEpoch ?? 0)
                .compareTo(direct[a.id]?.updatedAt.microsecondsSinceEpoch ?? 0);
            return recent != 0
                ? recent
                : a.displayName.toLowerCase().compareTo(
                    b.displayName.toLowerCase(),
                  );
          });
    final teams =
        groups.values
            .where(
              (g) =>
                  g.title.toLowerCase().contains(query) ||
                  state
                      .participantsOf(g)
                      .any((c) => c.displayName.toLowerCase().contains(query)),
            )
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    void open() {
      Navigator.of(context).push(
        telegram
            ? _TelegramRoute(builder: (_) => const ChatScreen())
            : MaterialPageRoute<void>(builder: (_) => const ChatScreen()),
      );
    }

    Widget stamp(Conversation chat) {
      final date = chat.updatedAt.toLocal();
      return Text(
        DateUtils.isSameDay(date, DateTime.now())
            ? TimeOfDay.fromDateTime(date).format(context)
            : MaterialLocalizations.of(context).formatShortDate(date),
        style: Theme.of(context).textTheme.labelSmall,
      );
    }

    Widget heading(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 4),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
    Widget tile({
      required Widget leading,
      required Text title,
      required Text subtitle,
      required Widget? trailing,
      required VoidCallback? onTap,
    }) {
      if (!custom) {
        return ListTile(
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          onTap: onTap,
        );
      }
      Widget line(Text text, bool name) => Text(
        text.data!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: instagram
              ? 14
              : name
              ? 16
              : telegram
              ? 15
              : 14,
          height: instagram ? 1.25 : null,
          fontWeight: name && !instagram ? FontWeight.w600 : FontWeight.normal,
          color: name ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
      );
      return InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: telegram ? 72 : 76),
          padding: EdgeInsets.symmetric(
            horizontal: instagram ? 20 : 12,
            vertical: instagram
                ? 12
                : telegram
                ? 8
                : 14,
          ),
          child: Row(
            children: [
              leading,
              SizedBox(
                width: instagram
                    ? 20
                    : telegram
                    ? 16
                    : 12,
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: line(title, true)),
                        if (!instagram && trailing != null) ...[
                          const SizedBox(width: 8),
                          trailing,
                        ],
                      ],
                    ),
                    if (!instagram) const SizedBox(height: 3),
                    if (instagram && trailing != null)
                      Row(
                        children: [
                          Flexible(child: line(subtitle, false)),
                          const Text(' · '),
                          trailing,
                        ],
                      )
                    else
                      line(subtitle, false),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    Future<void> newChat() async {
      final choice = await pickStartingCharacter(
        context,
        title: 'New chat',
        blankLabel: 'Blank chat',
      );
      if (!mounted || choice == null) return;
      final character = choice.character;
      if (character == null) {
        state.newConversation();
      } else {
        state.startChatWithCharacter(character);
      }
      open();
    }

    return Scaffold(
      bottomNavigationBar: custom ? _InboxTabs(skin) : null,
      floatingActionButton: !custom || instagram
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (telegram)
                  const ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: CircleAvatar(
                        child: Icon(Icons.camera_alt_outlined),
                      ),
                    ),
                  ),
                FloatingActionButton(
                  tooltip: 'New chat',
                  backgroundColor: telegram
                      ? const Color(0xff209ef4)
                      : dark
                      ? const Color(0xff21c063)
                      : const Color(0xff1dab61),
                  foregroundColor: Colors.white,
                  shape: telegram ? const CircleBorder() : null,
                  onPressed: newChat,
                  child: const Icon(Icons.add_comment),
                ),
              ],
            ),
      drawer: custom ? null : const AppDrawer(),
      endDrawer: custom ? const AppDrawer() : null,
      appBar: custom
          ? AppBar(
              automaticallyImplyLeading: false,
              surfaceTintColor: Colors.transparent,
              foregroundColor: scheme.onSurface,
              centerTitle: instagram,
              toolbarHeight: instagram ? 64 : null,
              titleSpacing: telegram ? 4 : null,
              leadingWidth: telegram ? 52 : null,
              leading: telegram
                  ? const Padding(
                      padding: EdgeInsets.only(left: 12),
                      child: Icon(
                        Icons.telegram,
                        size: 40,
                        color: Color(0xff209ef4),
                      ),
                    )
                  : null,
              title: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Text(
                  switch (skin) {
                    AppSkin.telegram => 'Telegram',
                    AppSkin.whatsapp => 'WhatsApp',
                    AppSkin.instagram => 'Instagram',
                    AppSkin.maichat => 'MaiChat',
                  },
                  key: ValueKey(skin),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: telegram
                        ? 20
                        : instagram
                        ? 22
                        : 26,
                    color: switch (skin) {
                      AppSkin.whatsapp =>
                        dark
                            ? const Color(0xfff6f8fa)
                            : const Color(0xff21a164),
                      AppSkin.telegram =>
                        dark ? Colors.white : const Color(0xff209ef4),
                      _ => scheme.onSurface,
                    },
                  ),
                ),
              ),
              actions: [
                if (instagram)
                  IconButton(
                    tooltip: 'New chat',
                    onPressed: newChat,
                    icon: const Icon(Icons.edit_square),
                  ),
                Builder(
                  builder: (context) => IconButton(
                    tooltip: 'Open menu',
                    icon: const Icon(Icons.more_vert),
                    onPressed: Scaffold.of(context).openEndDrawer,
                  ),
                ),
              ],
            )
          : AppBar(title: const Text('MaiChat')),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            if (!state.isConfigured)
              const SliverToBoxAdapter(child: ProviderSetupBanner()),
            if (state.loadError case final error?)
              SliverToBoxAdapter(child: LoadErrorCard(message: error)),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: telegram ? 12 : 16,
                  vertical: custom ? 8 : 0,
                ),
                child: SearchBar(
                  constraints: custom
                      ? BoxConstraints(minHeight: instagram ? 44 : 48)
                      : null,
                  elevation: custom ? const WidgetStatePropertyAll(0) : null,
                  backgroundColor: custom
                      ? WidgetStatePropertyAll(scheme.surfaceContainerHigh)
                      : null,
                  shape: custom
                      ? const WidgetStatePropertyAll(StadiumBorder())
                      : null,
                  leading: const Icon(Icons.search),
                  hintText: 'Search characters and groups',
                  onChanged: (s) =>
                      setState(() => query = s.trim().toLowerCase()),
                ),
              ),
            ),
            if (teams.isNotEmpty) ...[
              SliverToBoxAdapter(child: heading('Groups')),
              SliverList.builder(
                itemCount: teams.length,
                itemBuilder: (_, i) {
                  final g = teams[i];
                  final members = state.participantsOf(g);
                  return tile(
                    leading: CircleAvatar(
                      radius: diameter / 2,
                      child: const Icon(Icons.groups),
                    ),
                    title: Text(g.title),
                    subtitle: Text(
                      'New group chat · ${members.map((c) => c.displayName).join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: stamp(g),
                    onTap: members.length != g.memberIds.length
                        ? null
                        : () {
                            state.startFreshGroup(g);
                            open();
                          },
                  );
                },
              ),
            ],
            if (people.isNotEmpty && (!custom || instagram || teams.isNotEmpty))
              SliverToBoxAdapter(
                child: heading(instagram ? 'Messages' : 'Characters'),
              ),
            SliverList.builder(
              itemCount: people.length,
              itemBuilder: (_, i) {
                final person = people[i];
                final chat = direct[person.id];
                return tile(
                  leading: CharacterAvatar(
                    character: person,
                    size: custom ? diameter : null,
                  ),
                  title: Text(person.displayName),
                  subtitle: Text(
                    chat == null
                        ? 'Start a chat'
                        : chat.messages.isEmpty
                        ? 'Empty chat'
                        : chat.messages.last.content,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: chat == null ? null : stamp(chat),
                  onTap: () {
                    if (chat == null) {
                      state.startChatWithCharacter(person);
                    } else {
                      state.selectConversation(chat.id);
                    }
                    open();
                  },
                );
              },
            ),
            if (people.isEmpty && teams.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    query.isEmpty
                        ? 'Open Characters from the menu to add someone.'
                        : 'No matches',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Reference-only tabs: never advertise an action to assistive technology.
class _InboxTabs extends StatelessWidget {
  const _InboxTabs(this.skin);
  final AppSkin skin;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final telegram = skin == AppSkin.telegram;
    final instagram = skin == AppSkin.instagram;
    final tabs = instagram
        ? const [
            (Icons.home_outlined, ''),
            (Icons.slideshow_rounded, ''),
            (Icons.send_rounded, ''),
            (Icons.search, ''),
            (Icons.account_circle_outlined, ''),
          ]
        : telegram
        ? const [
            (Icons.forum, 'Chats'),
            (Icons.account_circle_outlined, 'Contacts'),
            (Icons.settings_outlined, 'Settings'),
            (Icons.person, 'Profile'),
          ]
        : const [
            (Icons.inventory_2, 'Chats'),
            (Icons.motion_photos_on_outlined, 'Updates'),
            (Icons.groups_outlined, 'Communities'),
            (Icons.call_outlined, 'Calls'),
          ];
    return SafeArea(
      top: false,
      child: ExcludeSemantics(
        child: Container(
          margin: telegram ? const EdgeInsets.fromLTRB(16, 4, 16, 10) : null,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: telegram ? scheme.surfaceContainer : scheme.surface,
            border: instagram
                ? Border(
                    top: BorderSide(color: scheme.outlineVariant, width: 0),
                  )
                : null,
            borderRadius: telegram ? BorderRadius.circular(36) : null,
          ),
          child: Row(
            children: [
              for (final (i, tab) in tabs.indexed)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 32,
                        decoration: BoxDecoration(
                          color: i == (instagram ? 2 : 0)
                              ? (instagram
                                    ? scheme.surfaceContainerHigh
                                    : telegram
                                    ? null
                                    : scheme.primaryContainer)
                              : null,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(
                          tab.$1,
                          color: !instagram && i == 0
                              ? telegram
                                    ? const Color(0xff209ef4)
                                    : scheme.onPrimaryContainer
                              : scheme.onSurface,
                        ),
                      ),
                      if (!instagram)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            tab.$2,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TelegramRoute extends CupertinoPageRoute<void> {
  _TelegramRoute({required super.builder});
  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);
  @override
  Duration get reverseTransitionDuration => transitionDuration;
}

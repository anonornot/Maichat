import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/main.dart';
import 'package:maichat/models/character.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/screens/character_sheet_screen.dart';
import 'package:maichat/widgets/app_drawer.dart';
import 'package:maichat/screens/contact_home.dart';
import 'package:maichat/screens/home_screen.dart';
import 'package:maichat/screens/skins_screen.dart';
import 'package:maichat/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Browse skins, select in place and reopen on the saved home', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaiChatApp());
    await tester.pumpAndSettle();

    Future<void> openSkins(String menu) async {
      await tester.tap(find.byTooltip(menu));
      await tester.pumpAndSettle();
      final drawer = find.byType(AppDrawer);
      final skins = find.descendant(of: drawer, matching: find.text('Skins'));
      await tester.scrollUntilVisible(
        skins,
        150,
        scrollable: find
            .descendant(of: drawer, matching: find.byType(Scrollable))
            .first,
      );
      await tester.tap(skins);
      await tester.pumpAndSettle();
      expect(find.byType(SkinsScreen), findsOneWidget);
    }

    Finder card(AppSkin skin) => find.byKey(ValueKey('skin-${skin.name}'));
    bool selected(AppSkin skin) =>
        tester.widget<Semantics>(card(skin)).properties.selected == true;

    Future<void> showCard(AppSkin skin) async {
      // The list can dispose earlier cards while browsing later previews.
      await tester.scrollUntilVisible(
        card(skin),
        skin == AppSkin.maichat ? -150 : 150,
        scrollable: find.descendant(
          of: find.byType(SkinsScreen),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    expect(find.byType(HomeScreen), findsOneWidget);
    await openSkins('Menu');
    for (final skin in AppSkin.values) {
      await showCard(skin);
      for (final line in ['Coffee after the walk?', 'Meet you at the café.']) {
        expect(
          find.descendant(of: card(skin), matching: find.text(line)),
          findsOneWidget,
        );
      }
      expect(selected(skin), skin == AppSkin.maichat);
    }
    await back();
    expect(find.byType(HomeScreen), findsOneWidget);

    await openSkins('Menu');
    for (final skin in [AppSkin.whatsapp, AppSkin.telegram]) {
      await showCard(skin);
      await tester.tap(card(skin));
      await tester.pumpAndSettle();
      expect(find.byType(SkinsScreen), findsOneWidget);
      expect(selected(skin), isTrue);
    }
    await back();
    expect(find.byType(ContactHome), findsOneWidget);

    // Recreate AppState without resetting preferences: the route and the
    // selection must both come from the stored choice, not the last widget.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MaiChatApp());
    await tester.pumpAndSettle();
    expect(find.byType(ContactHome), findsOneWidget);
    await openSkins('Open menu');
    await showCard(AppSkin.telegram);
    expect(selected(AppSkin.telegram), isTrue);
    await showCard(AppSkin.maichat);
    await tester.tap(card(AppSkin.maichat));
    await tester.pumpAndSettle();
    expect(find.byType(SkinsScreen), findsOneWidget);
    expect(selected(AppSkin.maichat), isTrue);
    await back();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  for (final (skin, title, surface, field) in const [
    (AppSkin.instagram, 'Instagram', 0xff0c0f14, 0xff25282d),
    (AppSkin.whatsapp, 'WhatsApp', 0xff0b1014, 0xff23282c),
    (AppSkin.telegram, 'Telegram', 0xff1d2733, 0xff2e3844),
  ]) {
    testWidgets(
      '$title dark inbox uses its source colors instead of the app seed',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final state = AppState();
        await state.init();
        await state.setSkin(skin);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: state,
            child: MaterialApp(
              theme: MaiChatApp.themeFor(
                null,
                Brightness.dark,
                Colors.red,
                skin: skin,
              ),
              home: const ContactHome(),
            ),
          ),
        );
        expect(find.text(title), findsOneWidget);
        expect(
          Theme.of(
            tester.element(find.byType(ContactHome)),
          ).scaffoldBackgroundColor,
          Color(surface),
        );
        expect(
          tester
              .widget<SearchBar>(find.byType(SearchBar))
              .backgroundColor!
              .resolve({}),
          Color(field),
        );
      },
    );
  }
  for (final skin in AppSkin.values.skip(1)) {
    testWidgets('$skin New chat cancels or starts a fresh character thread', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      await state.setSkin(skin);
      final person = Character(id: 'zoe', name: 'Zoe');
      await state.addCharacter(person);
      final previous = state.startChatWithCharacter(person);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(home: ContactHome()),
        ),
      );
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(state.active.id, previous);
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('Zoe')),
      );
      await tester.pumpAndSettle();
      expect(state.active.id, isNot(previous));
      expect(state.active.characterId, person.id);
      expect(find.byTooltip('Chat menu'), findsOneWidget);
    });
    testWidgets(
      '$skin narrow inbox opens right menu, backs out and resumes latest direct',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});
        final state = AppState();
        await state.init();
        await state.setSkin(skin);
        final person = Character(id: 'zoe', name: 'Zoe', firstMes: 'Welcome');
        await state.addCharacter(person);
        final older = state.startChatWithCharacter(person);
        state.active.updatedAt = DateTime(2020);
        final latest = state.startChatWithCharacter(person);
        state.selectConversation(older);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: state,
            child: const MaterialApp(home: ContactHome()),
          ),
        );
        expect(tester.getTopLeft(find.text('Zoe')).dx, switch (skin) {
          AppSkin.instagram => 92.0,
          AppSkin.telegram => 82.0,
          _ => 72.0,
        });
        expect(find.byIcon(Icons.menu), findsNothing);
        expect(find.byIcon(Icons.more_vert), findsOneWidget);
        await tester.tap(find.byTooltip('Open menu'));
        await tester.pumpAndSettle();
        expect(
          tester
              .state<ScaffoldState>(find.byType(Scaffold).first)
              .isEndDrawerOpen,
          isTrue,
        );
        expect(find.byType(AppDrawer), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AppDrawer), findsNothing);
        await tester.tap(find.text('Zoe'));
        await tester.pumpAndSettle();
        expect(state.active.id, latest);
      },
    );
    testWidgets('$skin dark profile retains actions, notes and tags', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      await state.setSkin(skin);
      final person = Character(
        id: 'zoe',
        name: 'Zoe',
        firstMes: 'Welcome',
        tags: ['Explorer'],
        creatorNotes: 'Sample notes',
      );
      await state.addCharacter(person);
      state.startChatWithCharacter(person);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: const CharacterSheetScreen(characterId: 'zoe'),
          ),
        ),
      );
      expect(find.text('Zoe'), findsOneWidget);
      expect(find.text('Explorer'), findsOneWidget);
      expect(find.text('Sample notes', findRichText: true), findsWidgets);
      expect(find.text('Most recent chat'), findsOneWidget);
      expect(find.text('New chat'), findsOneWidget);
      expect(find.byTooltip('Edit'), findsOneWidget);
      await tester.tap(find.byTooltip('Star'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unstar'), findsOneWidget);
    });
  }

  testWidgets('Chats from a direct conversation shows only that character', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    await state.setSkin(AppSkin.whatsapp);
    final a = Character(id: 'a', name: 'Zoe', firstMes: 'Hello');
    final b = Character(id: 'b', name: 'Ada', firstMes: 'Hi');
    await state.addCharacter(a);
    await state.addCharacter(b);
    state.startChatWithCharacter(b);
    state.active.title = 'Other character';
    state.startChatWithCharacter(a);
    state.active
      ..title = 'Team'
      ..participantIds.addAll(['a', 'b']);
    state.startChatWithCharacter(a);
    state.active.title = 'Solo thread';
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: ContactHome()),
      ),
    );
    await tester.tap(find.text('Zoe'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chat menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chats'));
    await tester.pumpAndSettle();
    expect(find.text('Zoe chats'), findsWidgets);
    expect(find.text('Solo thread'), findsOneWidget);
    expect(find.text('Team'), findsNothing);
    expect(find.text('Other character'), findsNothing);
  });

  testWidgets('Home separates fresh groups from direct resumes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    await state.setSkin(AppSkin.whatsapp);
    final a = Character(id: 'a', name: 'Zoe');
    final b = Character(id: 'b', name: 'Ada');
    await state.addCharacter(a);
    await state.addCharacter(b);
    final direct = state.startChatWithCharacter(a);
    state.startChatWithCharacter(a);
    final group = state.active
      ..title = 'Team'
      ..participantIds.addAll(['a', 'b']);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: ContactHome()),
      ),
    );
    expect(find.byTooltip('Open menu'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Zoe')).dy,
      lessThan(tester.getTopLeft(find.text('Ada')).dy),
    );
    await tester.tap(find.text('Zoe'));
    expect(state.active.id, direct);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Team'));
    expect(state.active.id, isNot(group.id));
    expect(state.active.memberIds, ['a', 'b']);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/character.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/screens/character_sheet_screen.dart';
import 'package:maichat/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (skin, labels) in const [
    (
      AppSkin.instagram,
      [
        'Profile',
        'Search',
        'Mute',
        'Options',
        'Customize',
        'Theme and font',
        'Theme song',
        'Disappearing messages',
        'Privacy & safety',
        'Nicknames',
        'Create a group chat',
      ],
    ),
    (AppSkin.telegram, ['Mute', 'Call', 'Gift']),
    (AppSkin.whatsapp, ['Call', 'Video', 'Notifications', 'Chat lock']),
  ]) {
    testWidgets('$skin profile decorations are visual only', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      await state.setSkin(skin);
      await state.addCharacter(Character(id: 'zoe', name: 'Zoe'));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(
            home: CharacterSheetScreen(characterId: 'zoe'),
          ),
        ),
      );
      for (final label in labels) {
        expect(find.text(label), findsOneWidget);
        expect(find.text(label).hitTestable(), findsNothing);
        expect(find.bySemanticsLabel(label), findsNothing);
      }
      expect(find.text('New chat').hitTestable(), findsOneWidget);
    });
  }
}

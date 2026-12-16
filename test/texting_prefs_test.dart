import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/conversation.dart';
import 'package:maichat/models/texting_prefs.dart';
import 'package:maichat/screens/settings/setting_highlight.dart';
import 'package:maichat/screens/settings_screen.dart';
import 'package:maichat/services/storage.dart';
import 'package:maichat/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingStorage extends Storage {
  int conversationWrites = 0;

  @override
  Future<void> saveConversations(List<Conversation> conversations) {
    conversationWrites++;
    return super.saveConversations(conversations);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppState> boot({Storage? storage}) async {
    final state = AppState(storage: storage);
    await state.init();
    expect(state.loadError, isNull);
    addTearDown(state.dispose);
    return state;
  }

  (int, int) bounds(TextingPrefs prefs) => (prefs.minMs, prefs.maxMs);

  test('old data defaults off; invalid or reversed ranges stay playable', () {
    for (final raw in [
      null,
      false,
      [],
      {},
      {'minMs': 'fast', 'maxMs': false},
    ]) {
      final prefs = TextingPrefs.fromJson(raw);
      expect(bounds(prefs), (800, 2000));
      expect(prefs.enabledFor('a'), isFalse);
    }
    final decoded = TextingPrefs.fromJson({
      'minMs': 13000,
      'maxMs': -100,
      'enabled': ['a', true, null, ''],
    });
    expect(bounds(decoded), (0, 10000));
    expect(decoded.enabledFor('a'), isTrue);
    expect(decoded.enabledFor(''), isFalse);
    expect(bounds(decoded.withRange(1200, 1200)), (1200, 1200));
    expect(bounds(decoded.withRange(0, 0)), (0, 0));
    expect(bounds(decoded.withRange(10000, 10000)), (10000, 10000));
  });

  test(
    'range and chat choices persist without rewriting any transcript',
    () async {
      final storage = _CountingStorage();
      final state = await boot(storage: storage);
      final a = Conversation.empty().copyAs(id: 'a');
      final b = Conversation.empty().copyAs(id: 'b');
      await state.importConversations([a, b]);
      final writes = storage.conversationWrites;
      final before = await storage.dump();
      expect(state.textingModeFor(a.id), isFalse);
      expect(bounds(state.textingPrefs), (800, 2000));

      // A toggle and a range edit may arrive before the previous write settles.
      await Future.wait([
        state.setTextingMode(a.id, true),
        state.setTextingDelayRange(350, 2400),
      ]);
      expect(storage.conversationWrites, writes);
      final after = await storage.dump();
      expect(after.keys.toSet().difference(before.keys.toSet()), {
        'textingPrefs',
      });
      expect(Map.of(after)..remove('textingPrefs'), before);

      final restored = await boot();
      expect(restored.textingModeFor(a.id), isTrue);
      expect(restored.textingModeFor(b.id), isFalse);
      expect(bounds(restored.textingPrefs), (350, 2400));
      await restored.applyInterfacePreset(restored.interfacePresets.last);
      expect(restored.textingModeFor(a.id), isTrue);
      expect(bounds(restored.textingPrefs), (350, 2400));

      await restored.setTextingMode(a.id, false);
      expect((await boot()).textingModeFor(a.id), isFalse);
    },
  );

  test(
    'fork inherits mode independently; deletion removes its entry',
    () async {
      final state = await boot();
      final source = state.active.id;
      await state.setTextingMode(source, true);
      final fork = await state.forkConversation(source, 0);
      expect(state.textingModeFor(fork), isTrue);
      await state.setTextingMode(fork, false);
      expect(state.textingModeFor(source), isTrue);
      await state.setTextingMode(fork, true);
      await state.deleteConversation(source);
      final prefs = await Storage().loadTextingPrefs();
      expect(prefs.enabledFor(source), isFalse);
      expect(prefs.enabledFor(fork), isTrue);
      expect((await boot()).textingModeFor(fork), isTrue);
    },
  );

  test(
    'replacement reload prunes missing chats but keeps Playground IDs',
    () async {
      final state = await boot();
      final storage = Storage();
      final restored = Conversation.empty().copyAs(id: 'restored');
      final hosted = '${kHostedChatPrefix}1';
      await storage.writeEntries({
        'conversations': jsonEncode([restored.toJson()]),
        'textingPrefs': jsonEncode({
          'minMs': 0,
          'maxMs': 0,
          'enabled': [restored.id, 'deleted', hosted],
        }),
      }, replace: true);
      await state.reloadFromStore();
      expect(bounds(state.textingPrefs), (0, 0));
      expect(state.textingModeFor(restored.id), isTrue);
      expect(state.textingModeFor(hosted), isTrue);
      expect(state.textingModeFor('deleted'), isFalse);
      expect((await storage.loadTextingPrefs()).enabledFor('deleted'), isFalse);

      // An older replacement backup has no texting entry at all.
      await storage.writeEntries({
        'conversations': jsonEncode([restored.toJson()]),
      }, replace: true);
      await state.reloadFromStore();
      expect(bounds(state.textingPrefs), (800, 2000));
      expect(state.textingModeFor(restored.id), isFalse);
      expect(state.textingModeFor(hosted), isFalse);
    },
  );

  testWidgets(
    'search opens the typing delay range; both thumbs save in seconds',
    (tester) async {
      final state = await boot();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.tap(find.byType(SearchBar));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'texting mode');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Typing delay'));
      await tester.pumpAndSettle();

      final slider = find.byType(RangeSlider);
      expect(
        tester
            .widget<SettingHighlight>(
              find.ancestor(
                of: slider,
                matching: find.byType(SettingHighlight),
              ),
            )
            .active,
        isTrue,
      );
      expect(
        tester.widget<RangeSlider>(slider).values,
        const RangeValues(0.8, 2.0),
      );
      expect(find.textContaining('Minimum: 0.8 s'), findsOneWidget);
      final track = tester.getRect(slider);
      await tester.tapAt(Offset(track.left + 1, track.center.dy));
      await tester.pumpAndSettle();
      expect(bounds(state.textingPrefs), (0, 2000));
      await tester.tapAt(Offset(track.right - 1, track.center.dy));
      await tester.pumpAndSettle();
      expect(bounds(state.textingPrefs), (0, 10000));
      expect(find.textContaining('Maximum: 10.0 s'), findsOneWidget);
      expect(bounds((await boot()).textingPrefs), (0, 10000));
      // Collapse both thumbs at zero with a real drag; instant delivery must
      // be reachable in Settings, not just representable by the model.
      final drag = await tester.startGesture(
        Offset(track.right - 24, track.center.dy),
      );
      await drag.moveBy(const Offset(-60, 0));
      await tester.pump();
      await drag.moveTo(Offset(track.left, track.center.dy));
      await tester.pump();
      expect(bounds(state.textingPrefs), (
        0,
        10000,
      ), reason: 'only save a drag on release');
      await drag.up();
      await tester.pumpAndSettle();
      expect(bounds((await boot()).textingPrefs), (0, 0));
      expect(state.textingModeFor(state.active.id), isFalse);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
    },
  );
}

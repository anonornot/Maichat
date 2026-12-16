import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/provider.dart';
import 'package:maichat/screens/chat_screen.dart';
import 'package:maichat/services/chat_client.dart';
import 'package:maichat/state/app_state.dart';
import 'package:provider/provider.dart' hide Provider;
import 'package:shared_preferences/shared_preferences.dart';

class _HeldReply extends ChatClient {
  final done = Completer<void>();
  static const reply =
      'hey\r\nhow u doing\n  \n{{image:waving}}\nim here, where r u?';

  @override
  Stream<ChatDelta> streamChat({
    required Provider provider,
    required List<ChatMessage> history,
    GenParams params = const GenParams(),
  }) async* {
    yield const ChatDelta(text: reply);
    await done.future;
  }

  @override
  Future<List<String>> listModels(Provider provider) async => const ['m'];
}

void main() {
  late AppState state;
  late _HeldReply client;
  Widget chat() => ChangeNotifierProvider<AppState>.value(
    value: state,
    child: const MaterialApp(home: ChatScreen()),
  );

  Future<void> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    client = _HeldReply();
    state = AppState(client: client);
    await state.init();
    await state.addProvider(
      Provider(
        id: 'p',
        name: 'chat',
        kind: ProviderKind.openai,
        baseUrl: 'https://example.org/v1',
        model: 'm',
        apiKey: 'k',
      ),
    );
    await state.setTextingDelayRange(1000, 1000);
    await tester.pumpWidget(chat());
    await tester.pumpAndSettle();
  }

  final toggle = find.byKey(const Key('composer-texting-button'));
  Future<void> openAndEnable(WidgetTester tester) async {
    expect(toggle, findsNothing);
    await tester.tap(find.byKey(const Key('composer-ops-button')));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(toggle).isSelected, false);
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<IconButton>(toggle).isSelected, true);
  }

  Future<void> receive(WidgetTester tester) async {
    unawaited(state.send('hi there'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(state.streaming, true);
    expect(state.active.messages.last.content, _HeldReply.reply);
    expect(find.text('hey'), findsNothing);
    // Taking longer than a typing interval to finish must reveal nothing.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('hey'), findsNothing);
    client.done.complete();
    await tester.pump();
    await tester.pump();
    expect(state.streaming, false);
  }

  testWidgets(
    'More enables texting: wait for completion then each whole line',
    (tester) async {
      await boot(tester);
      await openAndEnable(tester);
      await receive(tester);
      await tester.pump(const Duration(milliseconds: 999));
      expect(find.text('hey'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('hey'), findsOneWidget);
      expect(find.text('how u doing'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('how u doing'), findsOneWidget);
      expect(find.text('Picture unavailable'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Picture unavailable'), findsOneWidget);
      expect(find.text('im here, where r u?'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('im here, where r u?'), findsOneWidget);
      expect(
        state.active.messages.where((m) => !m.isUser).single.content,
        _HeldReply.reply,
      );
    },
  );

  testWidgets('switching off skips delivery without merging the saved texts', (
    tester,
  ) async {
    await boot(tester);
    await openAndEnable(tester);
    await receive(tester);
    expect(find.text('im here, where r u?'), findsNothing);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('hey'), findsOneWidget);
    expect(find.text('im here, where r u?'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('im here, where r u?'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('zero delay reveals the full reply, but not until it is ready', (
    tester,
  ) async {
    await boot(tester);
    await state.setTextingDelayRange(0, 0);
    await openAndEnable(tester);
    await receive(tester);
    expect(find.text('hey'), findsOneWidget);
    expect(find.text('im here, where r u?'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('reading older turns holds their position throughout delivery', (
    tester,
  ) async {
    await boot(tester);
    for (var i = 0; i < 50; i++) {
      state.active.messages.add(ChatMessage(role: 'user', content: 'Older $i'));
    }
    await openAndEnable(tester);
    await receive(tester);
    await tester.pump(const Duration(seconds: 1));
    final thread = tester.widget<ListView>(find.byType(ListView).first);
    final scroll = thread.controller!;
    scroll.jumpTo(430);
    await tester.pump();
    final anchor = find.textContaining('Older ').first;
    final position = tester.getTopLeft(anchor);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.getTopLeft(anchor), position);
    expect(scroll.offset, 430);
    scroll.jumpTo(0);
    await tester.pump();
    expect(find.text('im here, where r u?'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('returning to a chat does not restart the reveal', (
    tester,
  ) async {
    await boot(tester);
    await openAndEnable(tester);
    await receive(tester);
    final id = state.active.id;
    state.newConversation();
    await tester.pump();
    expect(tester.widget<IconButton>(toggle).isSelected, false);
    expect(find.text('hey'), findsNothing);
    state.selectConversation(id);
    await tester.pump();
    expect(find.text('hey'), findsOneWidget);
    expect(find.text('im here, where r u?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(chat());
    await tester.pumpAndSettle();
    expect(find.text('im here, where r u?'), findsOneWidget);
  });
}

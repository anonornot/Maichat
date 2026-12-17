import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/character.dart';
import 'package:maichat/models/chat_interface.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/provider.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/screens/chat_screen.dart';
import 'package:maichat/services/chat_client.dart';
import 'package:maichat/state/app_state.dart';
import 'package:maichat/widgets/character_avatar.dart';
import 'package:maichat/widgets/message_bubble.dart';
import 'package:maichat/widgets/thinking_block.dart';
import 'package:provider/provider.dart' hide Provider;
import 'package:shared_preferences/shared_preferences.dart';

class _ReplyClient extends ChatClient {
  int calls = 0;
  Completer<void>? hold;
  bool reasoningFirst = false;
  static const thought = 'Checking the forecast.';

  @override
  Stream<ChatDelta> streamChat({
    required Provider provider,
    required List<ChatMessage> history,
    GenParams params = const GenParams(),
  }) async* {
    final reply = ChatDelta(text: 'Fresh reply ${++calls}');
    yield reasoningFirst ? const ChatDelta(reasoning: thought) : reply;
    if (hold != null) await hold!.future;
    if (reasoningFirst) yield reply;
  }

  @override
  Future<List<String>> listModels(Provider provider) async => const ['test'];
}

ChatMessage _incoming(String text) =>
    ChatMessage(role: 'assistant', content: text);
ChatMessage _outgoing(String text) => ChatMessage(role: 'user', content: text);

Future<int> _settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 100),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 3),
);

Future<AppState> _openChat(
  WidgetTester tester,
  AppSkin skin,
  List<ChatMessage> turns, {
  _ReplyClient? client,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(412, 860);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'tokenizer': '{"kind":"none"}'});
  final state = AppState(client: client ?? _ReplyClient());
  await state.init();
  if (client != null) {
    await state.addProvider(
      Provider(
        id: 'test',
        name: 'Test',
        kind: ProviderKind.openai,
        baseUrl: 'https://example.invalid/v1',
        model: 'test',
      ),
    );
  }
  final bot = Character(id: 'bot', name: 'Robin');
  final user = Character(id: 'user', name: 'Wren');
  await state.addCharacters([bot, user]);
  state.startChatWithCharacter(bot);
  await state.setImpersonation(user);
  await state.updateChatInterface(
    const ChatInterface(
      showNames: true,
      botAvatar: AvatarStyle(size: 60, shape: AvatarShape.square),
    ),
  );
  await state.setSkin(skin);
  state.active.messages
    ..clear()
    ..addAll(turns);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>(
      create: (_) => state,
      child: const MaterialApp(home: ChatScreen()),
    ),
  );
  await _settle(tester);
  return state;
}

final _menu = find.byKey(const Key('messenger-message-menu'));
Finder _inTurns(Finder finder) =>
    find.descendant(of: find.byType(MessageBubble), matching: finder);
Finder _words(String text) => _inTurns(find.text(text, findRichText: true));

// Hit the second word itself, not the centre of a possibly full-width text
// box. This also works when a gesture layer receives hits above the glyphs.
Offset _wordPoint(WidgetTester tester, String text) {
  final finder = _words(text);
  final word = RegExp(r'\S+').allMatches(text).elementAt(1);
  final selection = TextSelection(
    baseOffset: word.start,
    extentOffset: word.end,
  );
  if (tester.widget(finder) is EditableText) {
    final box = tester.state<EditableTextState>(finder).renderEditable;
    return box.localToGlobal(
      box.getBoxesForSelection(selection).first.toRect().center,
    );
  }
  final box = tester.renderObject<RenderParagraph>(finder);
  return box.localToGlobal(
    box.getBoxesForSelection(selection).first.toRect().center,
  );
}

Future<void> _swipe(WidgetTester tester, String text, double dx) async {
  await tester.dragFrom(_wordPoint(tester, text), Offset(dx, 0));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500)); // snap-back + save
}

void main() {
  const first = 'First incoming message';
  const next = 'Another possible reply';
  const userText = 'An outgoing message';

  for (final skin in AppSkin.values) {
    testWidgets('${skin.name}: idle turns show only the appropriate chrome', (
      tester,
    ) async {
      final answer = ChatMessage(
        role: 'assistant',
        swipes: const [
          MessageVariant(content: first, reasoning: 'Checking the forecast.'),
          MessageVariant(content: next),
        ],
      );
      await _openChat(tester, skin, [_outgoing(userText), answer]);
      expect(_words(first), findsOneWidget);
      expect(_words(userText), findsOneWidget);
      final stock = skin == AppSkin.maichat;
      for (final chrome in [
        find.text('Robin'),
        find.text('Wren'),
        find.text('1 / 2'),
        find.byTooltip('Previous'),
        find.byTooltip('Next'),
        find.byType(ThinkingBlock),
        for (final label in ['Regenerate', 'Edit', 'Delete', 'More'])
          find.byTooltip(label),
      ]) {
        expect(_inTurns(chrome), stock ? findsWidgets : findsNothing);
      }
      expect(_menu, findsNothing);
      if (skin == AppSkin.whatsapp || skin == AppSkin.telegram) {
        expect(_inTurns(find.byType(CharacterAvatar)), findsNothing);
      }
    });
  }

  testWidgets('Instagram reserves the last incoming avatar slot up the run', (
    tester,
  ) async {
    const last = 'Last incoming message';
    const solo = 'Separate incoming message';
    await _openChat(tester, AppSkin.instagram, [
      _incoming(first),
      _incoming(last),
      _outgoing(userText),
      _incoming(solo),
    ]);
    Finder avatarOf(String text) => find.descendant(
      of: find.ancestor(of: _words(text), matching: find.byType(MessageBubble)),
      matching: find.byType(CharacterAvatar),
    );
    expect(avatarOf(first), findsNothing);
    expect(avatarOf(userText), findsNothing);
    for (final text in [last, solo]) {
      final avatar = avatarOf(text);
      final rect = tester.getRect(avatar);
      expect(tester.widget<CharacterAvatar>(avatar).shape, AvatarShape.circle);
      expect(rect.size.width, rect.size.height);
      expect(rect.width, inInclusiveRange(16, 36));
      expect(rect.right, lessThan(tester.getTopLeft(_words(text)).dx));
    }
    expect(
      tester.getTopLeft(_words(first)).dx,
      closeTo(tester.getTopLeft(_words(last)).dx, 1),
      reason: 'the hidden avatar leaves its gutter; the words do not jump left',
    );
  });

  for (final skin in AppSkin.values.where((s) => s != AppSkin.maichat)) {
    testWidgets('${skin.name}: tapping or holding words opens turn actions', (
      tester,
    ) async {
      final state = await _openChat(tester, skin, [
        _incoming(first),
        _outgoing(userText),
      ]);
      final composer = find.byKey(const Key('composer-field'));
      await tester.enterText(composer, 'Unsent draft');
      await tester.tapAt(_wordPoint(tester, first));
      await _settle(tester);
      expect(_menu, findsOneWidget);
      // Dismiss the menu without invoking anything, then open it by the other
      // gesture on the same words. A text-selection toolbar also says "Copy";
      // the key proves this is the app's action UI both times.
      await tester.tapAt(const Offset(400, 360));
      await _settle(tester);
      expect(_menu, findsNothing);
      await tester.longPressAt(_wordPoint(tester, first));
      await _settle(tester);
      expect(_menu, findsOneWidget);
      final editLabel = find.descendant(of: _menu, matching: find.text('Edit'));
      final editButton = find.descendant(
        of: _menu,
        matching: find.byTooltip('Edit'),
      );
      await tester.tap(editLabel.evaluate().isEmpty ? editButton : editLabel);
      await _settle(tester);
      expect(_menu, findsNothing);
      final editor = find.byKey(const Key('message-editor'));
      expect(_inTurns(find.byType(TextField)), findsNothing);
      expect(tester.widget<TextField>(editor).focusNode!.hasFocus, isTrue);
      expect(
        find.text(switch (skin) {
          AppSkin.whatsapp => 'Edit message',
          AppSkin.telegram => 'Edit Message',
          _ => 'Editing Message',
        }),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(editor).controller!.text, first);
      await tester.enterText(editor, 'Edited incoming message');
      await tester.tap(find.byKey(const Key('edit-save')));
      await _settle(tester);
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Unsent draft',
      );
      expect(state.active.messages.map((m) => m.content), [
        'Edited incoming message',
        userText,
      ]);
    });
  }

  testWidgets('Regenerate from an open menu cannot truncate a newer turn', (
    tester,
  ) async {
    final client = _ReplyClient();
    final state = await _openChat(tester, AppSkin.telegram, [
      _outgoing(userText),
      _incoming(first),
    ], client: client);
    await tester.tapAt(_wordPoint(tester, first));
    await _settle(tester);
    final regenerate = find.descendant(
      of: _menu,
      matching: find.text('Regenerate'),
    );
    expect(regenerate, findsOneWidget);

    const later = 'One more question';
    unawaited(state.send(later));
    await _settle(tester);
    expect(client.calls, 1);
    expect(
      state.streaming,
      isFalse,
      reason: 'streaming must not mask the stale-menu guard',
    );
    expect(state.active.messages.last.content, 'Fresh reply 1');
    expect(_menu, findsOneWidget);
    await tester.tap(regenerate);
    await _settle(tester);
    expect(_menu, findsNothing);
    expect(client.calls, 1);
    expect(state.active.messages.map((turn) => turn.content), [
      userText,
      first,
      later,
      'Fresh reply 1',
    ]);
  });

  testWidgets(
    'WhatsApp keeps the typing dots while only reasoning has arrived',
    (tester) async {
      final client = _ReplyClient()
        ..reasoningFirst = true
        ..hold = Completer<void>();
      final state = await _openChat(
        tester,
        AppSkin.whatsapp,
        [],
        client: client,
      );
      unawaited(state.send(userText));
      final dots = _inTurns(find.byIcon(Icons.circle));
      try {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(state.streaming, isTrue);
        final turn = state.active.messages.last;
        expect(turn.content, isEmpty);
        expect(turn.reasoning, _ReplyClient.thought);
        expect(_inTurns(find.byType(ThinkingBlock)), findsNothing);
        expect(_words(_ReplyClient.thought), findsNothing);
        expect(dots, findsNWidgets(3));
      } finally {
        client.hold!.complete();
        await _settle(tester);
      }
      expect(state.streaming, isFalse);
      expect(_words('Fresh reply 1'), findsOneWidget);
      expect(dots, findsNothing);
      expect(_inTurns(find.byType(ThinkingBlock)), findsNothing);
    },
  );

  testWidgets('Previous and Next in the More menu select saved alternatives', (
    tester,
  ) async {
    final variants = _incoming(
      first,
    ).addSwipe(const MessageVariant(content: next));
    final state = await _openChat(tester, AppSkin.instagram, [variants]);
    Future<void> choose(String text, String label) async {
      await tester.tapAt(_wordPoint(tester, text));
      await _settle(tester);
      final item = find.descendant(of: _menu, matching: find.text(label));
      if (item.evaluate().isEmpty) {
        await tester.tap(
          find.descendant(of: _menu, matching: find.text('More')),
        );
        await _settle(tester);
      }
      await tester.ensureVisible(item);
      await tester.tap(item);
      await _settle(tester);
      await tester.pump(
        const Duration(milliseconds: 500),
      ); // deferred swipe save
      expect(_menu, findsNothing);
    }

    await choose(next, 'Previous alternative');
    expect(state.active.messages.single.content, first);
    await choose(first, 'Next alternative');
    expect(state.active.messages.single.content, next);
    expect(state.active.messages.single.swipeCount, 2);
  });

  testWidgets(
    'older variants wrap backward and the hold menu lists saved replies',
    (tester) async {
      final client = _ReplyClient();
      final state = await _openChat(tester, AppSkin.telegram, [
        _incoming(
          first,
        ).addSwipe(const MessageVariant(content: next)).withSwipe(0),
        _outgoing(userText),
      ], client: client);
      await _swipe(tester, first, 120);
      expect(state.active.messages.first.swipeIndex, 1);
      expect(find.textContaining('2 / 2'), findsNothing);
      await tester.longPressAt(_wordPoint(tester, next));
      await _settle(tester);
      if (find.text('Swipe list').evaluate().isEmpty) {
        await tester.tap(find.text('More'));
        await _settle(tester);
      }
      await tester.ensureVisible(find.text('Swipe list'));
      await tester.tap(find.text('Swipe list'));
      await _settle(tester);
      await tester.tap(find.text('Swipe 1'));
      await _settle(tester);
      expect(state.active.messages.first.swipeIndex, 0);
      await _swipe(tester, first, -120);
      expect(state.active.messages.first.swipeIndex, 1);
      await _swipe(tester, next, -120);
      expect(state.active.messages.map((m) => m.content), [next, userText]);
      await _swipe(tester, next, 120);
      expect(state.active.messages.map((m) => m.content), [first, userText]);
      await _swipe(tester, userText, -120);
      expect(state.active.messages.map((m) => m.content), [first, userText]);
      expect(
        client.calls,
        0,
        reason: 'retrying an older turn would drop its tail',
      );
      expect(_menu, findsNothing);
    },
  );

  testWidgets('only a left swipe off the last tail variant generates a reply', (
    tester,
  ) async {
    final client = _ReplyClient()..hold = Completer<void>();
    final state = await _openChat(tester, AppSkin.whatsapp, [
      _outgoing(userText),
      _incoming(first),
    ], client: client);
    ChatMessage tail() => state.active.messages.last;
    await _swipe(tester, first, 120);
    expect(client.calls, 0);
    await _swipe(tester, first, -120);
    try {
      expect(client.calls, 1);
      expect(state.streaming, isTrue);
      expect(tail().content, 'Fresh reply 1');
      await _swipe(tester, 'Fresh reply 1', 120);
      await _swipe(tester, 'Fresh reply 1', -120);
      expect(tail().swipeIndex, 1);
      expect(client.calls, 1, reason: 'a reply is still in flight');
    } finally {
      client.hold!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(state.streaming, isFalse);
    await _swipe(tester, 'Fresh reply 1', 120);
    expect(tail().content, first);
    await _swipe(tester, first, -120);
    expect(tail().content, 'Fresh reply 1');
    expect(
      client.calls,
      1,
      reason: 'an existing alternative wins over a retry',
    );
    await _swipe(tester, 'Fresh reply 1', -120);
    expect(client.calls, 2);
    expect(state.active.messages, hasLength(2));
    expect(tail().swipes.map((v) => v.content), [
      first,
      'Fresh reply 1',
      'Fresh reply 2',
    ]);
    expect(tail().swipeIndex, 2);
    expect(_menu, findsNothing);
  });
}

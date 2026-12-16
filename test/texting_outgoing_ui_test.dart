import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/gallery_image.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/provider.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/screens/chat_screen.dart';
import 'package:maichat/services/avatar_store.dart';
import 'package:maichat/services/chat_client.dart';
import 'package:maichat/state/app_state.dart';
import 'package:maichat/widgets/message_bubble.dart';
import 'package:maichat/widgets/wa_bubble_shape.dart';
import 'package:provider/provider.dart' hide Provider;
import 'package:shared_preferences/shared_preferences.dart';

class _HeldClient extends ChatClient {
  final requests = <List<ChatMessage>>[];
  final reply = Completer<ChatDelta>();

  @override
  Stream<ChatDelta> streamChat({
    required Provider provider,
    required List<ChatMessage> history,
    GenParams params = const GenParams(),
  }) {
    requests.add(List.of(history));
    return Stream.fromFuture(reply.future);
  }

  @override
  Future<List<String>> listModels(Provider provider) async => const ['test'];
}

final _field = find.byKey(const Key('composer-field'));
final _user = find.byWidgetPredicate(
  (w) => w is MessageBubble && w.message.isUser,
);
Finder _within(Finder parent, Finder child) =>
    find.descendant(of: parent, matching: child);

/// WhatsApp paints its frames with shaped Material, the others with decorated
/// Containers. Scope to the outgoing row: the assistant can legitimately show
/// dots at the very instant the last outgoing line arrives.
void _expectFrames(WidgetTester tester, List<String> lines) {
  expect(_user, findsOneWidget);
  expect(tester.widget<MessageBubble>(_user).pending, isFalse);
  expect(_within(_user, find.byIcon(Icons.circle)), findsNothing);
  expect(_within(_user, find.byType(CircularProgressIndicator)), findsNothing);
  final frames = _within(
    _user,
    find.byWidgetPredicate(
      (w) =>
          (w is Container && w.decoration is BoxDecoration) ||
          (w is Material && w.shape is WaBubbleShape),
    ),
  );
  expect(frames, findsNWidgets(lines.length));
  for (var i = 0; i < lines.length; i++) {
    expect(
      _within(frames.at(i), find.text(lines[i], findRichText: true)),
      findsOneWidget,
    );
    if (i > 0) {
      expect(
        tester.getTopLeft(frames.at(i)).dy,
        greaterThan(tester.getBottomLeft(frames.at(i - 1)).dy),
      );
    }
  }
}

void main() {
  late AppState state;
  late _HeldClient client;

  Future<void> boot(
    WidgetTester tester, {
    AppSkin skin = AppSkin.maichat,
    bool texting = true,
  }) async {
    SharedPreferences.setMockInitialValues({'tokenizer': '{"kind":"none"}'});
    client = _HeldClient();
    state = AppState(client: client);
    await state.init();
    await state.addProvider(
      Provider(
        id: 'test',
        name: 'Test',
        kind: ProviderKind.openai,
        baseUrl: 'https://example.invalid/v1',
        model: 'test',
      ),
    );
    await state.setSkin(skin);
    await state.setTextingMode(state.active.id, texting);
    // Outgoing pacing is fixed, not the configurable incoming delay.
    await state.setTextingDelayRange(0, 0);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>(
        create: (_) => state,
        child: const MaterialApp(home: ChatScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, [String? text]) async {
    if (text != null) {
      await tester.enterText(_field, text);
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Send'));
    // Let generation's end-of-frame yield run without advancing time.
    await tester.pump();
    await tester.pump();
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
  }

  ChatMessage requestedUser(String content) {
    expect(client.requests, hasLength(1));
    final user = client.requests.single.where((m) => m.isUser).single;
    expect(user.content, content);
    return user;
  }

  void waiting(WidgetTester tester, String prefix, List<String> lines) {
    expect(
      state.active.messages,
      hasLength(1),
      reason: 'no assistant placeholder while the user is sending',
    );
    final turn = state.active.messages.single;
    expect(turn.isUser, isTrue);
    expect(turn.swipes, hasLength(1));
    expect(turn.content, prefix);
    expect(turn.active.texting, isTrue);
    expect(state.sendingTextLines, isTrue);
    expect(state.streaming, isTrue);
    expect(client.requests, isEmpty);
    expect(find.byTooltip('Stop'), findsOneWidget);
    _expectFrames(tester, lines);
  }

  Future<void> finish(WidgetTester tester) async {
    client.reply.complete(const ChatDelta(text: 'Noted.'));
    await tester.pump();
    await tester.pump();
    // Beyond all the original outgoing deadlines: no stale tick may send again.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(state.streaming, isFalse);
    expect(state.sendingTextLines, isFalse);
    expect(client.requests, hasLength(1));
    expect(state.active.messages.last.content, 'Noted.');
  }

  const one = 'On my way';
  const two = 'Meet outside';
  const three = 'See you there';
  const prefix = '$one\n\n$two';
  const full = '$prefix\n$three';

  for (final skin in AppSkin.values) {
    testWidgets(
      '${skin.name}: one user turn grows one bubble every 350 ms before requesting a reply',
      (tester) async {
        await boot(tester, skin: skin);
        await send(tester, full);
        waiting(tester, one, [one]);
        await tester.pump(const Duration(milliseconds: 349));
        waiting(tester, one, [one]);
        await tester.pump(const Duration(milliseconds: 1));
        waiting(tester, prefix, [one, two]);
        await tester.pump(const Duration(milliseconds: 349));
        waiting(tester, prefix, [one, two]);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        expect(state.sendingTextLines, isFalse);
        expect(
          state.streaming,
          isTrue,
          reason: 'the model now owns the busy state',
        );
        expect(state.active.messages.map((m) => m.role), ['user', 'assistant']);
        expect(state.active.messages.first.content, full);
        expect(state.active.messages.first.active.texting, isTrue);
        _expectFrames(tester, [one, two, three]);
        requestedUser(full);
        await finish(tester);
      },
    );
  }

  testWidgets('a single outgoing text needs no pacing interval', (
    tester,
  ) async {
    await boot(tester);
    await send(tester, one);
    expect(state.sendingTextLines, isFalse);
    _expectFrames(tester, [one]);
    requestedUser(one);
    await finish(tester);
  });

  testWidgets(
    'an attachment alone goes straight from the composer to the model',
    (tester) async {
      await boot(tester);
      // Reuse a bundled file read-only: neither a device picker nor an HTTP image.
      final old = avatarDirectory;
      avatarDirectory = Directory('android/app/src/main/res/mipmap-mdpi');
      addTearDown(() => avatarDirectory = old);
      const ref = 'local:ic_launcher.png';
      await state.saveGalleryImage(GalleryImage(id: 'fixture', image: ref));
      for (final key in [
        'composer-ops-button',
        'composer-image-button',
        'attach-from-gallery',
      ]) {
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }
      await tester.tap(_within(find.byType(GridView), find.byType(InkWell)));
      await tester.pumpAndSettle();
      await send(tester);
      expect(state.sendingTextLines, isFalse);
      final stored = state.active.messages.first;
      expect(stored.content, isEmpty);
      expect(stored.images.single.ref, ref);
      expect(_within(_user, find.byType(Image)), findsOneWidget);
      expect(requestedUser('').images.single.hasData, isTrue);
      await finish(tester);
    },
  );

  testWidgets(
    'mode off keeps a multiline send in one ordinary bubble with no wait',
    (tester) async {
      await boot(tester, texting: false);
      await send(tester, full);
      expect(state.sendingTextLines, isFalse);
      expect(state.active.messages.first.active.texting, isFalse);
      _expectFrames(tester, [full]);
      requestedUser(full);
      await finish(tester);
    },
  );

  testWidgets(
    'turning the composer toggle off flushes the suffix and requests exactly once',
    (tester) async {
      await boot(tester);
      await tester.tap(find.byKey(const Key('composer-ops-button')));
      await tester.pumpAndSettle();
      await send(tester, full);
      waiting(tester, one, [one]);
      await tester.tap(find.byKey(const Key('composer-texting-button')));
      await tester.pump();
      await tester.pump();
      expect(state.textingModeFor(state.active.id), isFalse);
      expect(state.sendingTextLines, isFalse);
      expect(state.active.messages.first.active.texting, isTrue);
      _expectFrames(tester, [one, two, three]);
      requestedUser(full);
      await finish(tester);
    },
  );

  testWidgets(
    'Stop retains only the delivered prefix without requesting a reply',
    (tester) async {
      await boot(tester);
      await send(tester, full);
      await tester.pump(const Duration(milliseconds: 350));
      waiting(tester, prefix, [one, two]);
      await tester.tap(find.byTooltip('Stop'));
      await tester.pump();
      expect(state.streaming, isFalse);
      expect(state.sendingTextLines, isFalse);
      expect(find.byTooltip('Send'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(state.active.messages.single.content, prefix);
      expect(state.active.messages.single.active.texting, isTrue);
      _expectFrames(tester, [one, two]);
      expect(client.requests, isEmpty);
    },
  );

  testWidgets(
    'scrolling back during delivery never lends the user snapshot to the incoming row or snaps to latest',
    (tester) async {
      await boot(tester);
      state.active.messages.addAll(
        List.generate(
          24,
          (i) => ChatMessage(role: 'assistant', content: 'Older reply $i'),
        ),
      );
      await send(tester, full);
      final list = find.byWidgetPredicate(
        (w) => w is ListView && w.reverse && w.controller != null,
      );
      final scroll = tester.widget<ListView>(list).controller!;
      // Past the follow threshold, but close enough that the newest row remains
      // mounted in the reverse list's cache. Its frozen snapshot is the user.
      scroll.jumpTo(160);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(state.active.messages.last.content, prefix);
      expect(client.requests, isEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(scroll.offset, 160);
      expect(client.requests.single.last.content, full);
      expect(state.active.messages.where((m) => m.isUser).single.content, full);
      final cachedRows = find.descendant(
        of: list,
        matching: find.byType(MessageBubble, skipOffstage: false),
        skipOffstage: false,
      );
      ChatMessage drawnUser() => tester
          .widgetList<MessageBubble>(cachedRows)
          .singleWhere((r) => r.message.isUser)
          .message;
      // Only the row the reader left should retain the outgoing snapshot.
      expect(drawnUser().content, one);
      final incoming = tester
          .widgetList<MessageBubble>(cachedRows)
          .singleWhere((r) => r.pending);
      expect(incoming.message.role, 'assistant');
      expect(incoming.message.content, isEmpty);
      await finish(tester);
      expect(drawnUser().content, full);
      expect(
        scroll.offset,
        160,
        reason: 'completing a send must not pull a reader out of history',
      );
    },
  );
}

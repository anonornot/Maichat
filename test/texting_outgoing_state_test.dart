import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/character.dart';
import 'package:maichat/models/chat_tool.dart';
import 'package:maichat/models/conversation.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/message_image.dart';
import 'package:maichat/models/provider.dart';
import 'package:maichat/models/regex_rule.dart';
import 'package:maichat/services/storage.dart';
import 'package:maichat/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _image = MessageImage(ref: 'https://example.invalid/station.png');
const _first = 'On my way.';
const _second = '$_first\r\n \t\r\nMeet me at the station.';
const _full = '$_second\nPlatform four.';
const _answer = 'See you there.';

// Live HTTP and real AppState writes. The widget suite checks exact clock
// boundaries; these tests check *which* states and requests those ticks expose.
void main() {
  late AppState state;
  late HttpServer server;
  late List<Map<String, dynamic>> requests;
  late List<bool> stillSendingLinesAtRequest;
  late bool useTracker, disposed;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    stillSendingLinesAtRequest = [];
    useTracker = disposed = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      stillSendingLinesAtRequest.add(state.sendingTextLines);
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      requests.add(body as Map<String, dynamic>);
      final toolCall = useTracker && requests.length == 1;
      final delta = toolCall
          ? {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'call-train',
                  'type': 'function',
                  'function': {
                    'name': 'define_tracker',
                    'arguments': jsonEncode({
                      'id': 'tickets',
                      'label': 'Tickets',
                      'value': 2,
                    }),
                  },
                },
              ],
            }
          : {'content': _answer};
      final event = jsonEncode({
        'choices': [
          {'delta': delta, 'finish_reason': toolCall ? 'tool_calls' : 'stop'},
        ],
      });
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      request.response.write('data: $event\n\ndata: [DONE]\n\n');
      await request.response.close();
    });
    state = AppState();
    await state.init();
    await state.addProvider(
      Provider(
        id: 'local',
        name: 'Loopback',
        kind: ProviderKind.openai,
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        model: 'fixture',
        apiKey: 'test',
      ),
    );
  });

  tearDown(() async {
    if (!disposed) state.dispose();
    await server.close(force: true);
  });

  Future<Conversation> textingChat() async {
    final chat = state.active;
    await state.setTextingMode(chat.id, true);
    return chat;
  }

  Future<Conversation> textingGroup({bool auto = false}) async {
    final a = Character(id: 'a', name: 'Alice');
    final b = Character(id: 'b', name: 'Bob');
    final me = Character(id: 'me', name: 'Jo');
    for (final card in [a, b, me]) {
      await state.addCharacter(card);
    }
    state.startChatWithCharacter(a);
    final chat = await textingChat();
    await state.addParticipant(chat.id, b);
    await state.setImpersonation(me);
    if (auto) await state.toggleGroupResponder(chat.id, b.id);
    return chat;
  }

  List<dynamic> usersOnWire(Map<String, dynamic> request) =>
      (request['messages'] as List).where((m) => m['role'] == 'user').toList();

  // A cancelled send future might complete despite leaving a timer behind.
  // Give its remaining line a chance to overwrite state or start a request.
  Future<void> pastCancelledTick() =>
      Future<void>.delayed(const Duration(milliseconds: 500));

  for (final tools in [false, true]) {
    test('${tools ? 'Tools' : 'Ordinary'}: grow one rewritten user turn; '
        'dispatch only the finished text, label and image', () async {
      final chat = await textingGroup(auto: true);
      if (tools) {
        useTracker = true;
        await state.saveChatToolConfig(const ChatToolConfig(enabled: true));
      }
      // A one-line input becomes three texts. Splitting before the permanent
      // rewrite would instead dispatch at once. The whitespace-only line is
      // not a step, but it and both kinds of newline must survive on the wire.
      await state.saveRegexRule(
        RegexRule(
          id: 'directions',
          find: '/DIRECTIONS/',
          replace: _full,
          placement: [RegexTarget.userInput.code],
        ),
      );
      final frames = <List<ChatMessage>>[];
      void observe() => frames.add(List.of(chat.messages));
      state.addListener(observe);
      final send = state.send('DIRECTIONS', images: [_image]);
      expect(chat.messages.single.content, _first);
      expect(state.sendingTextLines, isTrue);
      expect(state.streaming, isTrue);
      expect(requests, isEmpty);
      // A second press cannot restart, append to, or dispatch this turn.
      await state.send('Duplicate');
      await send;
      state.removeListener(observe);

      final prefixes = <String>[];
      for (final frame in frames) {
        final turn = frame.where((m) => m.isUser).single;
        expect(turn.active.texting, isTrue);
        expect(turn.swipes, hasLength(1));
        expect(turn.images, [_image]);
        expect((turn.speakerId, turn.speakerName), ('me', 'Jo'));
        if (prefixes.isEmpty || prefixes.last != turn.content) {
          prefixes.add(turn.content);
        }
        if (turn.content != _full) {
          expect(frame, hasLength(1), reason: 'no early assistant placeholder');
        }
      }
      expect(prefixes, [_first, _second, _full]);
      expect(state.sendingTextLines, isFalse);
      expect(state.streaming, isFalse);
      expect(chat.messages, hasLength(2));
      expect(chat.messages.last.content, _answer);
      expect(chat.messages.last.speakerId, 'b');

      // With tools there is one generation, including its necessary follow-up
      // request. It has one call/result, not one tool run per displayed line.
      expect(requests, hasLength(tools ? 2 : 1));
      expect(stillSendingLinesAtRequest, everyElement(isFalse));
      for (final request in requests) {
        final user = usersOnWire(request).single;
        expect(user['content'], [
          {'type': 'text', 'text': 'Jo: $_full'},
          {
            'type': 'image_url',
            'image_url': {'url': _image.ref},
          },
        ]);
        expect(jsonEncode(request['messages']), isNot(contains('"texting"')));
      }
      if (tools) {
        expect(requests.first['tools'], isNotEmpty);
        final result = (requests.last['messages'] as List)
            .where((m) => m['role'] == 'tool')
            .single;
        expect(result['tool_call_id'], 'call-train');
        expect(chat.messages.last.toolRun!.effects, hasLength(1));
      }
      await state.reloadFromStore();
      final saved = state.active.messages.where((m) => m.isUser).single;
      expect(saved.content, _full);
      expect(saved.active.texting, isTrue);
      expect(saved.images, [_image]);
      expect((saved.speakerId, saved.speakerName), ('me', 'Jo'));
    });
  }

  test(
    'turning texting off finishes the outgoing turn without another tick',
    () async {
      final chat = await textingChat();
      final seen = <String>{};
      void observe() => seen.add(chat.messages.first.content);
      state.addListener(observe);
      final send = state.send(_full);
      expect(chat.messages.single.content, _first);
      await state.setTextingMode(chat.id, false);
      await send;
      state.removeListener(observe);
      expect(seen.toList(), [_first, _full]);
      expect(chat.messages.first.active.texting, isTrue);
      expect(chat.messages.last.active.texting, isFalse);
      expect(usersOnWire(requests.single).single['content'], _full);
      expect(state.streaming, isFalse);
    },
  );

  test(
    'Stop keeps exactly the delivered prefix, including after reload',
    () async {
      final chat = await textingChat();
      final secondLine = Completer<void>();
      void observe() {
        if (!secondLine.isCompleted && chat.messages.first.content == _second) {
          secondLine.complete();
        }
      }

      state.addListener(observe);
      final send = state.send(_full, images: [_image]);
      await secondLine.future.timeout(const Duration(seconds: 5));
      state.stop();
      await send;
      state.removeListener(observe);
      await pastCancelledTick();
      expect(state.streaming, isFalse);
      expect(state.sendingTextLines, isFalse);
      expect(chat.messages.single.content, _second);
      expect(requests, isEmpty);
      await state.reloadFromStore();
      final saved = state.active.messages.single;
      expect(saved.content, _second);
      expect(saved.active.texting, isTrue);
      expect(saved.images, [_image]);
    },
  );

  test(
    'manual group finishes its user turn but waits for a named speaker',
    () async {
      final chat = await textingGroup();
      final send = state.send('hello\nanyone?');
      expect(chat.messages.single.content, 'hello');
      await send;
      expect(state.streaming, isFalse);
      expect(requests, isEmpty);
      expect(chat.messages.single.content, 'hello\nanyone?');
      expect(chat.messages.single.active.texting, isTrue);
      expect(chat.messages.single.speakerId, 'me');
      await state.speakAs('a');
      expect(
        usersOnWire(requests.single).single['content'],
        'Jo: hello\nanyone?',
      );
      expect(chat.messages.last.speakerId, 'a');
    },
  );

  test(
    'navigation alone completes and replies in the originating chat',
    () async {
      final origin = await textingChat();
      final send = state.send('one\ntwo');
      state.newConversation();
      final other = state.active;
      expect(other.id, isNot(origin.id));
      await send;
      expect(origin.messages.map((m) => m.content), ['one\ntwo', _answer]);
      expect(other.messages, isEmpty);
      expect(state.active, same(other));
      expect(usersOnWire(requests.single).single['content'], 'one\ntwo');
    },
  );

  for (final navigate in [false, true]) {
    test('deleting the ${navigate ? 'navigated-away' : 'active'} origin '
        'cancels without dispatch or resurrection', () async {
      final origin = await textingChat();
      final send = state.send('first\nnever sent');
      expect(origin.messages.single.content, 'first');
      if (navigate) state.newConversation();
      final other = navigate ? state.active : null;
      await state.deleteConversation(origin.id);
      await send;
      await pastCancelledTick();
      expect(requests, isEmpty);
      expect(state.streaming, isFalse);
      expect(origin.messages.single.content, 'first');
      expect(state.conversations.map((c) => c.id), isNot(contains(origin.id)));
      if (other != null) {
        expect(state.active, same(other));
        expect(other.messages, isEmpty);
      }
      await state.reloadFromStore();
      expect(state.conversations.map((c) => c.id), isNot(contains(origin.id)));
    });
  }

  test(
    'restart cancels the paced send instead of reviving an erased turn',
    () async {
      final chat = await textingChat();
      final send = state.send('one\ntwo');
      await state.restartConversation();
      await send;
      await pastCancelledTick();
      expect(state.streaming, isFalse);
      expect(chat.messages, isEmpty);
      expect(requests, isEmpty);
    },
  );

  test(
    'same-ID store reload fences old timers and preserves restored data',
    () async {
      final origin = await textingChat();
      final send = state.send('one\ntwo');
      final restored = origin.copyAs(
        id: origin.id,
        messages: [ChatMessage(role: 'assistant', content: 'From the backup')],
      );
      // As on restore, the store has been replaced under the running state.
      await Storage().saveConversations([restored]);
      await state.reloadFromStore();
      await send;
      await pastCancelledTick();
      expect(requests, isEmpty);
      expect(origin.messages.single.content, 'one');
      expect(state.streaming, isFalse);
      for (final copy in [
        state.active,
        (await Storage().loadConversations()).single,
      ]) {
        expect(copy.id, origin.id);
        expect(copy.messages.single.content, 'From the backup');
      }
    },
  );

  test(
    'dispose cancels outstanding lines before another dispatch or notification',
    () async {
      final chat = await textingChat();
      final send = state.send('one\ntwo');
      state.dispose();
      disposed = true;
      await send;
      await pastCancelledTick();
      expect(chat.messages.single.content, 'one');
      expect(requests, isEmpty);
    },
  );
}

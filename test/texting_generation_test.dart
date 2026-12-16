import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/character.dart';
import 'package:maichat/models/chat_tool.dart';
import 'package:maichat/models/conversation.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/provider.dart';
import 'package:maichat/models/regex_rule.dart';
import 'package:maichat/services/chat_codec.dart';
import 'package:maichat/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _answer = 'hey\r\nhow u doing\n \n{{image:waving}}\nim here, where r u?';

void _chunk(
  HttpResponse response,
  Map<String, dynamic> delta, {
  String? finish,
}) {
  response.write(
    'data: ${jsonEncode({
      'choices': [
        {'delta': delta, 'finish_reason': ?finish},
      ],
    })}\n\n',
  );
}

void _reply(HttpResponse response, String content) {
  _chunk(response, {'content': content}, finish: 'stop');
  response.write('data: [DONE]\n\n');
}

void main() {
  test(
    'the mark belongs to each variant, including single and native exports',
    () {
      final legacy = ChatMessage.fromJson({
        'role': 'assistant',
        'content': _answer,
      });
      expect(legacy.active.texting, isFalse);
      expect(legacy.toJson().containsKey('texting'), isFalse);
      final single = legacy.copyWith(texting: true);
      expect(single.active, isNot(legacy.active));
      expect(single.active.copyWith(), equals(single.active));
      expect(single.active.copyWith().hashCode, single.active.hashCode);
      expect(single.toApi(), legacy.toApi());
      expect(single.toJson().containsKey('swipes'), isFalse);
      final alternatives = single.addSwipe(
        const MessageVariant(content: 'ordinary'),
      );
      final c = Conversation.empty()
        ..messages.addAll([single, alternatives, alternatives.withSwipe(0)]);
      final imported = ChatCodec.parse(
        ChatCodec.exportNative(c),
      ).single.conversation;
      for (var i = 0; i < c.messages.length; i++) {
        final message = c.messages[i];
        expect(message.toJson()['texting'] == true, message.active.texting);
        expect(imported.messages[i].swipeIndex, message.swipeIndex);
        expect(imported.messages[i].swipes, message.swipes);
        expect(imported.messages[i].content, message.content);
      }
    },
  );

  group('generation on the wire', () {
    late HttpServer server;
    late AppState state;
    late List<Map<String, dynamic>> requests;
    late FutureOr<void> Function(int index, HttpResponse response) respond;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      requests = [];
      respond = (_, response) => _reply(response, _answer);
      server.listen((request) async {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        final index = requests.length;
        requests.add(body);
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.bufferOutput = false;
        await respond(index, request.response);
        await request.response.close();
      });
      state = AppState();
      await state.init();
      await state.addProvider(
        Provider(
          id: 'local',
          name: 'Local',
          kind: ProviderKind.openai,
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          model: 'fixture',
          apiKey: 'test',
        ),
      );
    });

    tearDown(() async {
      state.dispose();
      await server.close(force: true);
    });

    Future<void> enable({bool tools = false}) async {
      if (tools) {
        await state.saveChatToolConfig(const ChatToolConfig(enabled: true));
      }
      await state.setTextingMode(state.active.id, true);
    }

    Future<void> rewrite(String find, String replace) => state.saveRegexRule(
      RegexRule(
        id: 'rewrite',
        name: 'Rewrite',
        find: find,
        replace: replace,
        placement: [RegexTarget.aiOutput.code],
      ),
    );

    for (final tools in [false, true]) {
      final engine = tools ? 'tools' : 'ordinary';
      test(
        '$engine: one delivery after rewriting; next request sees the full reply once',
        () async {
          final c = state.active;
          await enable(tools: tools);
          await rewrite('/RAW/', 'hey');
          respond = (i, response) {
            if (tools && i == 0) {
              _chunk(response, {
                'content': 'Checking the tracker.',
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call1',
                    'type': 'function',
                    'function': {
                      'name': 'define_tracker',
                      'arguments': jsonEncode({
                        'id': 'energy',
                        'label': 'Energy',
                        'value': 9,
                      }),
                    },
                  },
                ],
              }, finish: 'tool_calls');
              response.write('data: [DONE]\n\n');
            } else {
              _reply(
                response,
                i == (tools ? 1 : 0)
                    ? _answer.replaceFirst('hey', 'RAW')
                    : 'Later.',
              );
            }
          };
          // Capture every notification, including the pre-network placeholder and
          // any intermediate tool/result publication. None may expose final text
          // without its matching delivery metadata.
          final snapshots =
              <({TextingReplyRun? run, MessageVariant variant})>[];
          void observe() {
            snapshots.add((
              run: state.textingReplyRun,
              variant: c.messages.last.active,
            ));
          }

          state.addListener(observe);
          await state.send('hello');
          state.removeListener(observe);
          final run = state.textingReplyRun!;
          expect(run.target, 1);
          expect(run.conversation, same(c));
          expect(run.completed, same(c.messages.last.active));
          expect(run.completed!.texting, isTrue);
          expect(run.completed!.content, _answer);
          expect(snapshots.first.run!.completed, isNull);
          expect(
            snapshots.any((s) => s.variant.content.startsWith('RAW')),
            isTrue,
          );
          for (final s in snapshots) {
            expect(s.run?.token, same(run.token));
            if (identical(s.variant, run.completed)) {
              expect(s.run?.completed, same(run.completed));
            } else {
              expect(s.run?.completed, isNull);
              expect(s.variant.texting, isFalse);
            }
          }
          expect(c.messages, hasLength(2));
          final count = tools ? 2 : 1;
          expect(requests, hasLength(count));
          if (tools) {
            expect(
              snapshots.any(
                (s) =>
                    s.variant.toolRun?.effects.isNotEmpty == true &&
                    s.run?.completed == null,
              ),
              isTrue,
            );
            expect(c.messages.last.toolRun!.effects, hasLength(1));
            expect(
              state.chatToolProjection(c).values['tracker:energy']['value'],
              9,
            );
          }
          // Sending immediately (without any playback timer) must never wait for
          // delivery or re-run a saved tool. The old token is absent from the very
          // first notification of this send.
          final next = <TextingReplyRun?>[];
          state.addListener(() => next.add(state.textingReplyRun));
          await state.send('and then?');
          expect(next.first?.completed, isNull);
          expect(next.first?.token, isNot(same(run.token)));
          expect(requests, hasLength(count + 1));
          final wire = requests.last['messages'] as List;
          expect(
            wire.where(
              (m) => m['role'] == 'assistant' && m['content'] == _answer,
            ),
            hasLength(1),
          );
          expect(
            wire.where((m) => m['role'] == 'tool'),
            hasLength(tools ? 1 : 0),
          );
          expect(jsonEncode(wire), isNot(contains('"texting"')));
          await state.reloadFromStore();
          expect(state.textingReplyRun, isNull);
          expect(state.active.messages[1].active.texting, isTrue);
          if (tools) {
            expect(state.active.messages[1].toolRun!.effects, hasLength(1));
            expect(
              state
                  .chatToolProjection(state.active)
                  .values['tracker:energy']['value'],
              9,
            );
          }
          expect(requests, hasLength(count + 1));
        },
      );

      test(
        '$engine: regenerate marks only the new swipe; Continue streams with no delivery',
        () async {
          final c = state.active;
          final old = ChatMessage(role: 'assistant', content: 'Earlier reply');
          c.messages.add(old);
          await enable(tools: tools);
          await state.regenerateMessage(c.id, 0);
          expect(c.messages.single.swipes, [
            old.active,
            state.textingReplyRun!.completed,
          ]);
          expect(c.messages.single.active.texting, isTrue);
          final runs = <TextingReplyRun?>[];
          state.addListener(() => runs.add(state.textingReplyRun));
          respond = (_, response) => _reply(response, ' plus more');
          await state.continueReply();
          expect(runs, isNotEmpty);
          expect(runs, everyElement(isNull));
          expect(c.messages.single.content, '$_answer plus more');
          expect(c.messages.single.active.texting, isTrue);
        },
      );

      test(
        '$engine: disable during reception skips delivery, enable mid-run does not opt in',
        () async {
          await enable(tools: tools);
          for (final enabledAtStart in [true, false]) {
            final arrived = Completer<void>();
            final release = Completer<void>();
            respond = (_, response) async {
              arrived.complete();
              await release.future;
              _reply(response, _answer);
            };
            final send = state.send('hello');
            await arrived.future;
            expect(state.textingReplyRun != null, enabledAtStart);
            await state.setTextingMode(state.active.id, !enabledAtStart);
            release.complete();
            await send;
            expect(state.textingReplyRun, isNull);
            expect(state.active.messages.last.active.texting, enabledAtStart);
          }
        },
      );

      test(
        '$engine: failed and empty-after-rewrite replies never queue delivery',
        () async {
          await enable(tools: tools);
          respond = (_, response) {
            response.statusCode = HttpStatus.badRequest;
            response.write('Fixture failure');
          };
          await state.send('one');
          expect(state.textingReplyRun, isNull);
          expect(state.active.messages.last.error, isTrue);
          expect(state.active.messages.last.active.texting, isFalse);
          if (tools) {
            expect(state.active.messages.last.toolRun!.status, 'failed');
          }
          respond = (_, response) => _reply(response, 'RAW');
          await rewrite('/RAW/', '');
          await state.send('two');
          expect(state.textingReplyRun, isNull);
          expect(state.active.messages.last.content, isEmpty);
          expect(state.active.messages.last.active.texting, isFalse);
        },
      );

      test(
        '$engine: Stop reveals partial output without marking or replaying it',
        () async {
          await enable(tools: tools);
          final painted = Completer<void>();
          final release = Completer<void>();
          respond = (_, response) async {
            _chunk(response, {'content': 'partial'});
            await response.flush();
            await release.future;
          };
          state.addListener(() {
            if (!painted.isCompleted &&
                state.active.messages.last.content == 'partial') {
              painted.complete();
            }
          });
          final send = state.send('hello');
          await painted.future.timeout(const Duration(seconds: 5));
          expect(state.textingReplyRun!.completed, isNull);
          state.stop();
          release.complete();
          await send;
          final message = state.active.messages.last;
          expect(state.textingReplyRun, isNull);
          expect(message.active.texting, isFalse);
          expect(message.content, 'partial');
          if (tools) expect(message.toolRun!.status, 'cancelled');
        },
      );
    }

    test(
      'manual group send ends delivery, and the next named responder gets its own run',
      () async {
        final a = Character(id: 'a', name: 'Alice'),
            b = Character(id: 'b', name: 'Bob');
        await state.addCharacter(a);
        await state.addCharacter(b);
        state.startChatWithCharacter(a);
        final c = state.active;
        await state.addParticipant(c.id, b);
        await enable();
        await state.speakAs(a.id);
        final first = state.textingReplyRun!;
        final manual = <TextingReplyRun?>[];
        void observe() => manual.add(state.textingReplyRun);
        state.addListener(observe);
        await state.send('who is next?');
        state.removeListener(observe);
        expect(manual, isNotEmpty);
        expect(manual, everyElement(isNull));
        expect(c.messages.last.isUser, isTrue);
        expect(requests, hasLength(1));
        await state.speakAs(b.id);
        expect(state.textingReplyRun!.token, isNot(same(first.token)));
        expect(state.textingReplyRun!.completed, same(c.messages.last.active));
        expect(c.messages.last.speakerId, b.id);
        expect(c.messages.last.active.texting, isTrue);
        await state.deleteConversation(c.id);
        expect(state.textingReplyRun, isNull);
      },
    );
  });
}

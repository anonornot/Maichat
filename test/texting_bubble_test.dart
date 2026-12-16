import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/character.dart';
import 'package:maichat/models/chat_interface.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/message_image.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/services/avatar_store.dart';
import 'package:maichat/state/app_state.dart';
import 'package:maichat/widgets/message_bubble.dart';
import 'package:maichat/widgets/thinking_block.dart';
import 'package:maichat/widgets/wa_bubble_shape.dart';
import 'package:provider/provider.dart';

class _SkinState extends AppState {
  _SkinState(this.skin);
  final AppSkin skin;
  @override
  ViewPrefs get viewPrefs => ViewPrefs(skin: skin);
}

Widget host(MessageBubble bubble, {AppSkin skin = AppSkin.maichat}) =>
    ChangeNotifierProvider<AppState>(
      key: ValueKey(skin),
      create: (_) => _SkinState(skin),
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: bubble)),
      ),
    );

ChatMessage texting(String content) => ChatMessage(
  role: 'assistant',
  swipes: [MessageVariant(content: content, texting: true)],
);

Finder get frames => find.descendant(
  of: find.byType(MessageBubble),
  matching: find.byWidgetPredicate(
    (w) => w is Container && w.decoration is BoxDecoration,
  ),
);

void main() {
  testWidgets('wait for the caller, then deliver the example in four frames', (
    tester,
  ) async {
    // Use a real bundled file as the gallery photo, without picking or writing
    // files in the widget test’s fake-async zone.
    final old = avatarDirectory;
    avatarDirectory = Directory('android/app/src/main/res/mipmap-mdpi');
    addTearDown(() => avatarDirectory = old);
    final reply = texting(
      'hey\r\n\r\nhow u doing\r\n{{image:wave}}\n \t\nim here, where r u?\n',
    );
    Future<void> show(int? n) => tester.pumpWidget(
      host(
        MessageBubble(
          message: reply,
          ui: const ChatInterface(),
          textingVisibleLines: n,
          inlineGallery: const {'wave': 'local:ic_launcher.png'},
        ),
      ),
    );
    final parts = [
      find.text('hey'),
      find.text('how u doing'),
      find.byType(Image),
      find.text('im here, where r u?'),
    ];
    for (var n = 0; n <= parts.length; n++) {
      await show(n);
      // No local timer may advance the prefix or dismiss the dots.
      await tester.pump(const Duration(seconds: 5));
      expect(find.byIcon(Icons.circle), findsNWidgets(3));
      expect(frames, findsNWidgets(n + 1));
      for (var i = 0; i < parts.length; i++) {
        expect(parts[i], i < n ? findsOneWidget : findsNothing);
        if (i < n) {
          expect(
            find.descendant(of: frames.at(i), matching: parts[i]),
            findsOneWidget,
          );
        }
      }
    }
    await show(null);
    expect(frames, findsNWidgets(4));
    expect(find.byIcon(Icons.circle), findsNothing);
    for (var i = 1; i < 4; i++) {
      expect(
        tester.getTopLeft(frames.at(i)).dy,
        greaterThan(tester.getBottomLeft(frames.at(i - 1)).dy),
      );
    }
  });

  testWidgets('zero hides even an unmarked streaming draft and its actions', (
    tester,
  ) async {
    final draft = ChatMessage(
      role: 'assistant',
      swipes: const [
        MessageVariant(content: 'alternative'),
        MessageVariant(
          content: 'secret\n{{image:missing}}',
          reasoning: 'private reasoning',
        ),
      ],
      swipeIndex: 1,
      images: const [MessageImage(ref: '')],
    );
    var longPressed = false;
    int? swipe;
    final editor = TextEditingController(text: draft.content);
    addTearDown(editor.dispose);
    await tester.pumpWidget(
      host(
        MessageBubble(
          message: draft,
          pending: true,
          textingVisibleLines: 0,
          ui: const ChatInterface(),
          editing: true,
          editController: editor,
          belowContent: const Text('tool details'),
          displayTransform: (_, {required isUser}) =>
              throw StateError('draft was read'),
          onAction: (_) => fail('draft action'),
          onSwipe: (i) => swipe = i,
          onLongPress: () => longPressed = true,
        ),
      ),
    );
    final dots = find.byIcon(Icons.circle);
    expect(dots, findsNWidgets(3));
    expect(find.byType(SelectableText), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ThinkingBlock), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Picture unavailable'), findsNothing);
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    expect(find.text('2 / 2'), findsNothing);
    expect(find.text('tool details'), findsNothing);
    await tester.longPress(dots.first);
    await tester.drag(dots.first, const Offset(-80, 0));
    expect(longPressed, isFalse);
    expect(swipe, isNull);
  });

  testWidgets(
    'count and rendering use the whole transformed reply; edit uses the original',
    (tester) async {
      const original = '{{char}}\r\n{{user}} {{image:missing}}';
      final reply = texting(original);
      final character = Character(id: 'bot', name: 'Aster');
      final persona = Character(id: 'user', name: 'Indigo');
      String rewrite(String text, {required bool isUser}) {
        expect(isUser, isFalse);
        expect(text, 'Aster\r\nIndigo {{image:missing}}');
        return text.replaceFirst(
          RegExp(r'Aster\r\nIndigo'),
          '  hello\r\n \t\r\nAster and Indigo\r\n  photo:',
        );
      }

      final displayed = MessageBubble.displayedText(
        reply,
        character: character,
        userPersona: persona,
        displayTransform: rewrite,
      );
      expect(MessageBubble.textingLines(displayed), [
        '  hello',
        'Aster and Indigo',
        '  photo: {{image:missing}}',
      ]);
      Future<void> show({int? n, TextEditingController? editor}) =>
          tester.pumpWidget(
            host(
              MessageBubble(
                message: reply,
                character: character,
                userPersona: persona,
                ui: const ChatInterface(),
                displayTransform: rewrite,
                textingVisibleLines: n,
                editing: editor != null,
                editController: editor,
              ),
            ),
          );
      await show(n: 2);
      expect(find.text('  hello'), findsOneWidget);
      expect(find.text('Aster and Indigo'), findsOneWidget);
      expect(find.text('Picture unavailable'), findsNothing);
      await show();
      final mixed = frames.last;
      expect(frames, findsNWidgets(3));
      expect(
        find.descendant(of: mixed, matching: find.text('  photo: ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: mixed, matching: find.text('Picture unavailable')),
        findsOneWidget,
      );
      final editor = TextEditingController(text: reply.content);
      addTearDown(editor.dispose);
      await show(editor: editor);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        original,
      );
      expect(find.text('Picture unavailable'), findsNothing);
      expect(find.byType(SelectableText), findsNothing);
    },
  );

  testWidgets('typing gets a skin frame even between two delivery steps', (
    tester,
  ) async {
    final reply = texting('one\ntwo');
    for (final skin in AppSkin.values) {
      await tester.pumpWidget(
        host(
          MessageBubble(
            message: reply,
            ui: const ChatInterface(),
            textingVisibleLines: 1,
          ),
          skin: skin,
        ),
      );
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsNothing);
      expect(find.byIcon(Icons.circle), findsNWidgets(3));
      if (skin == AppSkin.whatsapp) {
        final shapes = tester
            .widgetList<Material>(find.byType(Material))
            .map((m) => m.shape)
            .whereType<WaBubbleShape>();
        expect(shapes.map((s) => s.showTail), [true, false]);
      } else {
        expect(frames, findsNWidgets(2));
      }
    }
  });

  testWidgets(
    'completed lines share one set of turn controls in every layout',
    (tester) async {
      final reply = ChatMessage(
        role: 'assistant',
        swipes: const [
          MessageVariant(content: 'older\nprose'),
          MessageVariant(
            content: 'one\ntwo',
            texting: true,
            reasoning: 'thought',
          ),
        ],
        swipeIndex: 1,
      );
      for (final placement in TextPlacement.values) {
        for (final position in NamePosition.values) {
          for (final avatar in [true, false]) {
            for (final bar in ActionBarPlacement.values) {
              final ui = ChatInterface(
                textPlacement: placement,
                showNames: true,
                botNameStyle: NameStyle(position: position),
                botAvatar: AvatarStyle(show: avatar),
                actionBarPlacement: bar,
              );
              await tester.pumpWidget(
                host(
                  MessageBubble(
                    message: reply,
                    ui: ui,
                    onAction: (_) {},
                    belowContent: const Text('tool details'),
                  ),
                ),
              );
              await tester.pump(); // resolve the measured avatar layout
              expect(tester.takeException(), isNull);
              expect(find.text('one'), findsOneWidget);
              expect(find.text('two'), findsOneWidget);
              expect(
                find.byIcon(Icons.smart_toy_outlined),
                avatar ? findsOneWidget : findsNothing,
              );
              expect(find.byType(ThinkingBlock), findsOneWidget);
              expect(find.text('tool details'), findsOneWidget);
              expect(find.byIcon(Icons.refresh).hitTestable(), findsOneWidget);
              expect(find.text('2 / 2'), findsOneWidget);
            }
          }
        }
      }
      await tester.pumpWidget(
        host(
          MessageBubble(message: reply.withSwipe(0), ui: const ChatInterface()),
        ),
      );
      expect(find.text('older\nprose'), findsOneWidget);
      expect(find.byIcon(Icons.circle), findsNothing);
    },
  );
}


import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/chat_interface.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/message_image.dart';
import 'package:maichat/models/view_prefs.dart';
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

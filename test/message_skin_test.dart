import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/chat_interface.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/state/app_state.dart';
import 'package:maichat/widgets/message_bubble.dart';
import 'package:maichat/widgets/wa_bubble_shape.dart';
import 'package:provider/provider.dart';

class _State extends AppState {
  _State(this.skin);
  final AppSkin skin;
  @override
  ViewPrefs get viewPrefs => ViewPrefs(skin: skin);
}

Widget turn(
  AppSkin skin, {
  bool pending = true,
  bool error = false,
  String text = '',
  bool user = false,
  Object? token,
  bool first = true,
}) => ChangeNotifierProvider<AppState>(
  key: ValueKey(skin),
  create: (_) => _State(skin),
  child: MaterialApp(
    home: Scaffold(
      body: MessageBubble(
        message: ChatMessage(
          role: user ? 'user' : 'assistant',
          content: text,
          error: error,
        ),
        pending: pending,
        popToken: token,
        firstInGroup: first,
        ui: const ChatInterface(),
      ),
    ),
  ),
);
void main() {
  testWidgets('Instagram and Telegram use the same bubble width limit', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final user in [true, false]) {
      for (final skin in [AppSkin.instagram, AppSkin.telegram]) {
        for (final long in [false, true]) {
          await tester.pumpWidget(
            turn(
              skin,
              user: user,
              text: long ? 'message ' * 40 : 'Hi',
              pending: false,
            ),
          );
          final bubble = find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                w.constraints?.maxWidth == 336,
          );
          expect(bubble, findsOneWidget);
          expect(
            tester.getSize(bubble).width,
            long ? greaterThan(248) : lessThan(248),
          );
        }
      }
    }
  });
  testWidgets('WhatsApp beak only projects on the first turn of a run', (
    tester,
  ) async {
    for (final user in [true, false]) {
      for (final first in [true, false]) {
        await tester.pumpWidget(
          turn(
            AppSkin.whatsapp,
            user: user,
            first: first,
            text: 'Hi',
            pending: false,
          ),
        );
        final shape = tester
            .widgetList<Material>(find.byType(Material))
            .map((m) => m.shape)
            .whereType<WaBubbleShape>()
            .single;
        final outline = shape.getOuterPath(const Rect.fromLTWH(0, 0, 100, 50));
        expect(outline.contains(Offset(shape.fromMe ? 97 : 3, 1)), first);
      }
    }
  });
  testWidgets('live arrivals move once, not on list remount', (tester) async {
    for (final skin in [AppSkin.whatsapp, AppSkin.instagram]) {
      final token = Object();
      Widget row() => turn(skin, text: 'Hi', pending: false, token: token);
      final pop = find.byKey(ObjectKey(token));
      double opacity() => tester
          .widget<Opacity>(
            find.descendant(of: pop, matching: find.byType(Opacity)).first,
          )
          .opacity;
      await tester.pumpWidget(row());
      expect(opacity(), 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(opacity(), inExclusiveRange(0, 1));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(row());
      expect(opacity(), 1);
    }
  });
  testWidgets('WhatsApp dots repeat only during an empty pending reply', (
    tester,
  ) async {
    final dots = find.byIcon(Icons.circle);
    await tester.pumpWidget(turn(AppSkin.whatsapp));
    expect(dots, findsNWidgets(3));
    final start = tester.getCenter(dots.first);
    await tester.pump(const Duration(milliseconds: 2275));
    expect(tester.getCenter(dots.first).dy, lessThan(start.dy));
    for (final next in [
      turn(AppSkin.whatsapp, text: 'Hi'),
      turn(AppSkin.whatsapp, pending: false),
      turn(AppSkin.whatsapp, error: true),
      turn(AppSkin.whatsapp, user: true),
      turn(AppSkin.maichat),
    ]) {
      await tester.pumpWidget(next);
      expect(dots, findsNothing);
    }
  });
  testWidgets('outgoing fills follow skin', (tester) async {
    for (final skin in AppSkin.values) {
      await tester.pumpWidget(
        turn(skin, user: true, text: 'Hi', pending: false),
      );
      final fills = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>();
      switch (skin) {
        case AppSkin.whatsapp:
          expect(
            tester
                .widgetList<Material>(find.byType(Material))
                .map((m) => m.color),
            contains(const Color(0xffd9fdd3)),
          );
        case AppSkin.telegram:
          expect(fills.map((d) => d.color), contains(const Color(0xffeffedd)));
        case AppSkin.instagram:
          expect(fills.any((d) => d.gradient != null), isTrue);
        case AppSkin.maichat:
          expect(fills.any((d) => d.gradient != null), isFalse);
      }
    }
  });
}

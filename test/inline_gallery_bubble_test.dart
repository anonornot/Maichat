import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/chat_interface.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/services/avatar_store.dart';
import 'package:maichat/widgets/message_bubble.dart';

import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/state/app_state.dart';
import 'package:maichat/widgets/wa_bubble_shape.dart';
import 'package:provider/provider.dart';

class _SkinState extends AppState {
  _SkinState(this.skin);
  final AppSkin skin;
  @override
  ViewPrefs get viewPrefs => ViewPrefs(skin: skin);
}

Widget turn(
  String content, {
  String role = 'assistant',
  TextEditingController? editor,
}) => MaterialApp(
  home: Scaffold(
    body: MessageBubble(
      message: ChatMessage(role: role, content: content),
      ui: const ChatInterface(),
      pending: editor == null && role == 'assistant',
      editing: editor != null,
      editController: editor,
      inlineGallery: const {
        'one': 'local:photo.png',
        'remote': 'https://example.org/image',
        'path': 'local:../photo.png',
      },
    ),
  ),
);

void main() {
  setUp(() {
    final old = avatarDirectory;
    avatarDirectory = Directory('pictures');
    addTearDown(() => avatarDirectory = old);
  });
  for (final skin in AppSkin.values) {
    testWidgets(
      '$skin frames streamed inline pictures between formatted paragraphs',
      (tester) async {
        const partial = '**Before**\n\n{{image:one';
        Widget host(String content) => ChangeNotifierProvider<AppState>(
          create: (_) => _SkinState(skin),
          child: turn(content),
        );
        await tester.pumpWidget(host(partial));
        expect(find.byType(Image), findsNothing);
        await tester.pumpWidget(host('$partial}}\n\nAfter'));
        final picture = find.byType(Image);
        expect(picture, findsOneWidget);
        expect(find.byType(MessageBubble), findsOneWidget);
        final frames = find.descendant(
          of: find.byType(MessageBubble),
          matching: find.byWidgetPredicate(
            (w) =>
                (w is Container && w.decoration is BoxDecoration) ||
                (w is Material && w.shape is WaBubbleShape),
          ),
        );
        final shared = skin == AppSkin.maichat;
        expect(frames, findsNWidgets(shared ? 1 : 3));
        final parts = [find.text('Before'), picture, find.text('After')];
        for (var i = 0; i < parts.length; i++) {
          expect(
            find.descendant(of: frames.at(shared ? 0 : i), matching: parts[i]),
            findsOneWidget,
          );
        }
        expect(
          tester.getTopLeft(find.text('Before')).dy,
          lessThan(tester.getTopLeft(picture).dy),
        );
        expect(
          tester.getTopLeft(find.text('After')).dy,
          greaterThan(tester.getTopLeft(picture).dy),
        );
      },
    );
  }
  testWidgets('unknown, remote and invalid local references fall back', (
    tester,
  ) async {
    await tester.pumpWidget(
      turn('{{image:missing}} {{image:remote}} {{image:path}}'),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.text('Picture unavailable'), findsNWidgets(3));
  });
  testWidgets('user turns and assistant edits retain literal markers', (
    tester,
  ) async {
    const marker = '{{image:one}}';
    await tester.pumpWidget(turn(marker, role: 'user'));
    expect(find.text(marker), findsOneWidget);
    final editor = TextEditingController(text: marker);
    addTearDown(editor.dispose);
    await tester.pumpWidget(turn(marker, editor: editor));
    expect(find.byType(Image), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      marker,
    );
  });
}

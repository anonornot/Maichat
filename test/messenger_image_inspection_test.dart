import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/chat_interface.dart';
import 'package:maichat/models/message.dart';
import 'package:maichat/models/message_image.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/state/app_state.dart';
import 'package:maichat/widgets/message_bubble.dart';
import 'package:maichat/widgets/picture_viewer.dart';
import 'package:provider/provider.dart';

class _State extends AppState {
  _State(this.skin);
  final AppSkin skin;
  @override
  ViewPrefs get viewPrefs => ViewPrefs(skin: skin);
}

void main() {
  for (final skin in AppSkin.values) {
    testWidgets('$skin attachment opens at the tapped index', (tester) async {
      int? opened;
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>(
          create: (_) => _State(skin),
          child: MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  role: 'user',
                  images: const [
                    MessageImage(ref: 'local:missingA'),
                    MessageImage(ref: 'local:missingB'),
                  ],
                ),
                ui: const ChatInterface(),
                onImageTap: (i) => opened = i,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.broken_image_outlined).last);
      await tester.pumpAndSettle();
      if (skin == AppSkin.maichat) {
        expect(opened, 1);
        return;
      }
      final viewer = find.byType(PictureViewerScreen);
      expect(tester.widget<PictureViewerScreen>(viewer).initialIndex, 1);
      final controls = find.descendant(
        of: viewer,
        matching: find.byType(IconButton),
      );
      expect(controls, findsOneWidget);
      expect(
        find.descendant(of: viewer, matching: find.text('You')),
        findsOneWidget,
      );
      expect(
        find.text('2 of 2'),
        skin == AppSkin.telegram ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: viewer, matching: find.byType(EditableText)),
        findsNothing,
      );
      final decoration = skin == AppSkin.instagram
          ? Icons.file_download_outlined
          : Icons.more_vert;
      await tester.tap(
        find.descendant(of: viewer, matching: find.byIcon(decoration)),
      );
      await tester.pumpAndSettle();
      expect(viewer, findsOneWidget);
      expect(find.byType(PopupMenuItem), findsNothing);
      await tester.tap(
        find.byTooltip(skin == AppSkin.instagram ? 'Close' : 'Back'),
      );
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);
    });
  }
}

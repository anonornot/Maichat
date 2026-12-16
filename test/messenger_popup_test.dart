import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maichat/models/view_prefs.dart';
import 'package:maichat/widgets/message_context_popup.dart';

void main() {
  testWidgets(
    'Instagram reveals after dimming; Telegram fades in place on dismissal',
    (tester) async {
      var activeSkin = AppSkin.instagram;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMessengerMessageMenu<String>(
                  context: context,
                  skin: activeSkin,
                  anchor: const Rect.fromLTWH(40, 120, 160, 48),
                  outgoing: false,
                  items: const [
                    MessengerMenuItem(
                      value: 'edit',
                      label: 'Edit',
                      icon: Icons.edit,
                    ),
                  ],
                ),
                child: const Text('Open menu'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Edit').hitTestable(),
        findsNothing,
        reason: 'the backdrop appears before the action panel',
      );
      await tester.pump(const Duration(milliseconds: 110));
      expect(find.text('Edit').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();
      expect(find.text('Edit'), findsNothing);

      activeSkin = AppSkin.telegram;
      await tester.tap(find.text('Open menu'));
      await tester.pumpAndSettle();
      final menu = find.byKey(const Key('messenger-message-menu'));
      final rect = tester.getRect(menu);
      expect(
        rect.left,
        greaterThanOrEqualTo(200),
        reason: 'Telegram places its menu beside a short incoming turn',
      );
      expect(rect.center.dy, closeTo(144, 1));
      final fade = find
          .ancestor(of: menu, matching: find.byType(FadeTransition))
          .first;
      await tester.binding.handlePopRoute();
      await tester.pump();
      for (final opacity in [.63, .25, .08]) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.getRect(menu), rect);
        expect(
          tester.widget<FadeTransition>(fade).opacity.value,
          closeTo(opacity, .05),
        );
      }
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
    },
  );

  for (final skin in [AppSkin.whatsapp, AppSkin.telegram, AppSkin.instagram]) {
    testWidgets('${skin.name}: overflow actions fit a short viewport', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 360);
      addTearDown(tester.view.reset);
      String? chosen;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(1.6),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () async {
                    chosen = await showMessengerMessageMenu<String>(
                      context: context,
                      skin: skin,
                      // A long turn that extends outside both edges of the viewport.
                      anchor: const Rect.fromLTWH(90, -200, 250, 900),
                      outgoing: true,
                      items: [
                        for (final label in [
                          'Edit',
                          'Copy',
                          'Info',
                          'Branch',
                          'Delete',
                        ])
                          MessengerMenuItem(
                            value: label,
                            label: label,
                            icon: Icons.circle_outlined,
                            primary: label == 'Edit',
                            enabled: label != 'Edit',
                          ),
                      ],
                    );
                  },
                  child: const Text('Open actions'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open actions'));
      await tester.pumpAndSettle();
      final panel = find.byKey(const Key('messenger-message-menu'));
      expect(panel, findsOneWidget);
      final edit = find.bySemanticsLabel('Edit').hitTestable();
      if (edit.evaluate().isNotEmpty) {
        await tester.tap(edit.first);
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
      }
      final info = find.text('Info');
      if (info.evaluate().isEmpty) {
        final more = find.bySemanticsLabel('More');
        await tester.ensureVisible(more.last);
        await tester.tap(more.last);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(info);
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(chosen, 'Info');
      expect(panel, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/chat_interface.dart';
import '../../models/texting_prefs.dart';
import '../../state/app_state.dart';
import 'chat_interface/controls.dart';
import 'setting_anchors.dart';
import 'setting_highlight.dart';

/// App-wide chat behaviour. The response hint, group chat and composer settings
/// live on [ChatInterface]; the texting delay is independent of saved looks.
class ChatBehaviourPage extends StatelessWidget {
  const ChatBehaviourPage({super.key, this.highlight});

  final SettingAnchor? highlight;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final ui = state.chatInterface;
    void update(ChatInterface next) => state.updateChatInterface(next);

    return Scaffold(
      appBar: AppBar(title: const Text('Chat behaviour')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          8,
          8,
          8,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: _children(context, ui, update),
      ),
    );
  }

  List<Widget> _children(
    BuildContext context,
    ChatInterface ui,
    void Function(ChatInterface) update,
  ) => [
    SettingHighlight(
      active: highlight == SettingAnchor.typingDelay,
      child: const _TypingDelay(),
    ),
    const Divider(height: 24),
    settingHeader(context, 'Response hint'),
    settingNote(
      context,
      'A line of steering typed beside a chat and folded into every send '
      'until you erase it, without the note ever becoming a message. The '
      'hint itself is written per chat, in the composer.',
    ),
    SettingHighlight(
      active: highlight == SettingAnchor.responseHint,
      child: SettingSwitch(
        icon: Icons.tips_and_updates_outlined,
        title: 'Enable response hints',
        subtitle:
            'Steer the next reply from the composer, without the '
            'note becoming a message',
        value: ui.responseHintEnabled,
        onChanged: (v) {
          update(ui.copyWith(responseHintEnabled: v));
          notifySetting(
            context,
            v ? 'Response hints on' : 'Response hints off',
          );
        },
      ),
    ),
    if (ui.responseHintEnabled)
      SettingSlider(
        icon: Icons.vertical_align_bottom_outlined,
        label: 'Injection depth',
        value: ui.responseHintDepth.toDouble(),
        min: kMinResponseHintDepth.toDouble(),
        max: kMaxResponseHintDepth.toDouble(),
        divisions: kMaxResponseHintDepth - kMinResponseHintDepth,
        suffix: ui.responseHintDepth == 0
            ? 'Just before the reply'
            : '${ui.responseHintDepth} '
                  '${ui.responseHintDepth == 1 ? 'message' : 'messages'} '
                  'back',
        onChanged: (v) => update(ui.copyWith(responseHintDepth: v.round())),
      ),
    const Divider(height: 24),
    settingHeader(context, 'Group chats'),
    SettingHighlight(
      active: highlight == SettingAnchor.groupChats,
      child: SettingSwitch(
        icon: Icons.groups_outlined,
        title: 'Enable group chats',
        subtitle: 'Add several characters to a chat and let each take a turn',
        value: ui.groupChatsEnabled,
        onChanged: (v) {
          update(ui.copyWith(groupChatsEnabled: v));
          notifySetting(context, v ? 'Group chats on' : 'Group chats off');
        },
      ),
    ),
    settingNote(
      context,
      ui.groupChatsEnabled
          ? 'How the participant strip above a group chat looks is in Chat '
                'Interface ▸ Group chat bar.'
          : 'Switching this on adds a Group chat bar page to Chat '
                'Interface, for how the participant strip looks.',
    ),
    const Divider(height: 24),
    settingHeader(context, 'Composer'),
    settingNote(
      context,
      'The box you type a reply into. The Expressive composer is a single '
      'rounded card with a roomy text area and the persona shown at its '
      'foot; the Legacy composer is the older flat row. How the Expressive '
      "box looks — its background and outline — is in Chat Interface ▸ "
      'Composer.',
    ),
    SettingHighlight(
      active: highlight == SettingAnchor.composerStyle,
      child: SettingEnumRow<ComposerStyle>(
        icon: Icons.chat_bubble_outline,
        label: 'Composer style',
        value: ui.composerStyle,
        values: ComposerStyle.values,
        labelOf: (s) => s.label,
        onChanged: (v) {
          update(ui.copyWith(composerStyle: v));
          notifySetting(context, '${v.label} composer');
        },
      ),
    ),
    SettingSwitch(
      icon: Icons.auto_fix_high_outlined,
      title: 'Live formatting',
      subtitle:
          'Style **bold**, *italic* and more as you type, in the '
          'Expressive composer (needs markdown on)',
      value: ui.composerLiveFormatting,
      onChanged: (v) {
        update(ui.copyWith(composerLiveFormatting: v));
        notifySetting(
          context,
          v ? 'Live formatting on' : 'Live formatting off',
        );
      },
    ),
  ];
}

/// Preview a drag locally and save on release, not on every frame. Assistive
/// actions change a thumb without starting a drag and are saved immediately.
class _TypingDelay extends StatefulWidget {
  const _TypingDelay();

  @override
  State<_TypingDelay> createState() => _TypingDelayState();
}

class _TypingDelayState extends State<_TypingDelay> {
  RangeValues? _drag;

  void _save(RangeValues values) =>
      context.read<AppState>().setTextingDelayRange(
        (values.start * 1000).round(),
        (values.end * 1000).round(),
      );

  String _seconds(double value) => '${value.toStringAsFixed(1)} s';

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppState>().textingPrefs;
    final values = _drag ?? RangeValues(prefs.minMs / 1000, prefs.maxMs / 1000);
    final min = _seconds(values.start);
    final max = _seconds(values.end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        settingHeader(context, 'Typing delay'),
        settingNote(
          context,
          'In chats with Texting mode on, each incoming bubble waits a random '
          'time in this range. Match the limits for a fixed delay, or set both '
          'to zero for instant replies. Your own lines send 0.35 s apart; '
          'the model waits for the last one.',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('Minimum: $min   ·   Maximum: $max'),
        ),
        RangeSlider(
          values: values,
          max: TextingPrefs.limitMs / 1000,
          divisions: TextingPrefs.limitMs ~/ 100,
          labels: RangeLabels(min, max),
          semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)} seconds',
          onChangeStart: (v) => setState(() => _drag = v),
          onChanged: (v) {
            if (_drag != null) {
              setState(() => _drag = v);
            } else {
              _save(v);
            }
          },
          onChangeEnd: (v) {
            _save(v);
            setState(() => _drag = null);
          },
        ),
      ],
    );
  }
}

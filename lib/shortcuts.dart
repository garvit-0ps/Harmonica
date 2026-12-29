import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum PlayerKey { playPause, back, forward, louder, quieter, like, mute, next, previous, help }

/// Which action a key press means, or null.
PlayerKey? playerKey(KeyEvent event, {required bool shift}) {
  final key = event.logicalKey;
  if (event.character == '?' || (shift && key == LogicalKeyboardKey.slash)) return PlayerKey.help;
  return {
    LogicalKeyboardKey.space: PlayerKey.playPause,
    LogicalKeyboardKey.arrowLeft: PlayerKey.back,
    LogicalKeyboardKey.arrowRight: PlayerKey.forward,
    LogicalKeyboardKey.arrowUp: PlayerKey.louder,
    LogicalKeyboardKey.arrowDown: PlayerKey.quieter,
    LogicalKeyboardKey.keyL: PlayerKey.like,
    LogicalKeyboardKey.keyM: PlayerKey.mute,
    LogicalKeyboardKey.keyN: PlayerKey.next,
    LogicalKeyboardKey.keyP: PlayerKey.previous,
  }[key];
}

/// Holding these down keeps working; the others act once.
bool repeats(PlayerKey key) => const [
      PlayerKey.back,
      PlayerKey.forward,
      PlayerKey.louder,
      PlayerKey.quieter,
    ].contains(key);

/// True while the cursor is in a search box or other text field.
bool typingInTextField() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return context.widget is EditableText ||
      context.findAncestorStateOfType<EditableTextState>() != null;
}

Future<void> showShortcutHelp(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialog) {
      const rows = [
        ('Space', 'Play / Pause'),
        ('← / →', 'Back / forward 5 seconds'),
        ('↑ / ↓', 'Volume up / down'),
        ('L', 'Add or remove Favorite'),
        ('M', 'Mute / Unmute'),
        ('N / P', 'Next / Previous'),
        ('Ctrl + K', 'Command palette'),
        ('?', 'Show this list'),
      ];
      return AlertDialog(
        title: const Text('Keyboard shortcuts'),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (keys, action) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(
                        width: 72,
                        child:
                            Text(keys, style: const TextStyle(fontWeight: FontWeight.w700))),
                    Expanded(child: Text(action)),
                  ]),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Close')),
        ],
      );
    });

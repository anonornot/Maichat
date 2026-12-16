import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/character.dart';
import '../state/app_state.dart';
import 'character_avatar.dart';

/// Dismissal returns null; only an explicit blank choice has a null character.
Future<({Character? character})?> pickStartingCharacter(
  BuildContext context, {
  required String title,
  required String blankLabel,
}) {
  final characters = context.read<AppState>().characters;
  var query = '';
  return showDialog<({Character? character})>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final matches = characters
            .where((c) => c.name.toLowerCase().contains(query))
            .toList();
        return Dialog(
          child: SizedBox(
            width: 440,
            height: 540,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search characters',
                    ),
                    onChanged: (text) =>
                        update(() => query = text.trim().toLowerCase()),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    key: ValueKey(query),
                    itemCount: 1 + (matches.isEmpty ? 1 : matches.length),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return ListTile(
                          leading: const Icon(Icons.add),
                          title: Text(blankLabel),
                          onTap: () =>
                              Navigator.pop(context, (character: null)),
                        );
                      }
                      if (matches.isEmpty) {
                        return ListTile(
                          title: Text(
                            characters.isEmpty
                                ? 'No characters yet'
                                : 'No matching characters',
                          ),
                        );
                      }
                      final character = matches[index - 1];
                      return ListTile(
                        leading: CharacterAvatar(
                          character: character,
                          radius: 20,
                        ),
                        title: Text(character.name),
                        onTap: () =>
                            Navigator.pop(context, (character: character)),
                      );
                    },
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

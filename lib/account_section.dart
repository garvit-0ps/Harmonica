import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/youtube_sync.dart';

class AccountSection extends ConsumerStatefulWidget {
  const AccountSection({super.key});
  @override
  ConsumerState<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends ConsumerState<AccountSection> {
  final id = TextEditingController(), secret = TextEditingController();

  @override
  void dispose() {
    id.dispose();
    secret.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(youtubeSyncProvider);
    final sync = ref.read(youtubeSyncProvider.notifier);
    final canSignIn = s.hasBuiltIn || s.hasCustom;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('YouTube account', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Text(s.signedIn ? 'Signed in: ${s.who}' : 'Signed out'),
      const SizedBox(height: 8),
      if (s.signedIn) ...[
        FilledButton.icon(
            onPressed: s.busy ? null : () => sync.sync(upload: false),
            icon: const Icon(Icons.download),
            label: const Text('Import from YouTube')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: s.busy ? null : () => sync.sync(),
            icon: const Icon(Icons.sync),
            label: const Text('Two-way sync')),
        const Text('Two-way sync uploads your Harmonica playlists as private playlists. '
            'Songs removed on one side are removed on the other.'),
        TextButton(onPressed: s.busy ? null : sync.signOut, child: const Text('Sign Out')),
      ] else ...[
        if (canSignIn)
          FilledButton.icon(
              onPressed: s.busy ? null : () => sync.signIn(),
              icon: const Icon(Icons.login),
              label: const Text('Sign in with Google')),
        if (!s.hasBuiltIn)
          const Text('This build has no built-in Google sign-in. '
              'You can use your own credentials below.'),
        ExpansionTile(
            key: ValueKey(s.hasBuiltIn),
            initiallyExpanded: !s.hasBuiltIn && !s.hasCustom,
            tilePadding: EdgeInsets.zero,
            title: const Text('Advanced: Use custom OAuth credentials'),
            children: [
              if (s.hasCustom) ...[
                const Text('Your saved credentials are being used.'),
                TextButton(
                    onPressed: s.busy ? null : sync.forgetCustom,
                    child: const Text('Remove them')),
              ],
              TextField(
                  controller: id, decoration: const InputDecoration(labelText: 'Client ID')),
              TextField(
                  controller: secret,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Client Secret')),
              const SizedBox(height: 8),
              OutlinedButton(
                  onPressed: s.busy
                      ? null
                      : () => sync.signIn(customId: id.text, customSecret: secret.text),
                  child: const Text('Sign in with these')),
            ]),
      ],
      if (s.busy) const LinearProgressIndicator(),
      if (s.message.isNotEmpty) Text(s.message),
    ]);
  }
}

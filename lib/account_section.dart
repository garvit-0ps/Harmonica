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
  bool editing = false;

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
    final form = !s.hasClient || editing;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('YouTube account', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Text(s.signedIn ? 'Signed in: ${s.who}' : 'Signed out'),
      if (!s.signedIn && form) ...[
        const SizedBox(height: 8),
        TextField(controller: id, decoration: const InputDecoration(labelText: 'Client ID')),
        TextField(
            controller: secret,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Client Secret')),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (s.signedIn) ...[
          FilledButton(onPressed: s.busy ? null : sync.sync, child: const Text('Sync now')),
          OutlinedButton(
              onPressed: s.busy ? null : sync.signOut, child: const Text('Sign Out')),
        ] else ...[
          FilledButton(
              onPressed: s.busy
                  ? null
                  : () {
                      final data = sync.account.data;
                      sync.signIn(form ? id.text : data['id'] ?? '',
                          form ? secret.text : data['secret'] ?? '');
                    },
              child: const Text('Sign in with Google')),
          if (!form)
            TextButton(
                onPressed: () => setState(() => editing = true),
                child: const Text('Change credentials')),
        ],
      ]),
      if (s.busy) const LinearProgressIndicator(),
      if (s.message.isNotEmpty) Text(s.message),
      const Text('Sync now uploads your Harmonia playlists to this account as private '
          'playlists. Songs removed on one side are removed on the other.'),
    ]);
  }
}

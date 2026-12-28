/// What one playlist needs, comparing both sides with what was last in step.
class SyncPlan {
  SyncPlan(Set<String> base, Set<String> local, Set<String> remote, Set<String> unavailable)
      : upload = local.difference(base).difference(remote),
        deleteRemote = base.difference(local).intersection(remote),
        download = remote.difference(base).difference(local).difference(unavailable),
        deleteLocal = base.difference(remote).intersection(local),
        inStep = remote.intersection(base.union(local));
  final Set<String> upload, deleteRemote, download, deleteLocal, inStep;
}

/// "PT1H2M3S" as used by YouTube.
Duration? isoDuration(String text) {
  final m = RegExp(r'^P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$').firstMatch(text);
  if (m == null) return null;
  int part(int i) => int.parse(m.group(i) ?? '0');
  return Duration(days: part(1), hours: part(2), minutes: part(3), seconds: part(4));
}

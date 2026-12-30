import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/media_controls.dart';
import 'package:harmonia/services/media_controls_windows.dart';

class FakeBackend implements MediaBackend {
  bool fail = false;
  int disposed = 0;
  final sent = <MediaState>[];
  late void Function(MediaCommand) press;

  @override
  Future<void> start(void Function(MediaCommand) onCommand) async {
    if (fail) throw StateError('none');
    press = onCommand;
  }

  @override
  Future<void> update(MediaState state) async => sent.add(state);
  @override
  Future<void> dispose() async => disposed++;
}

const playing = MediaState(status: MediaStatus.playing, title: 'Song');

List<String> run(MediaCommand command,
    {bool hasTrack = true, bool resolving = false, bool isPlaying = false}) {
  final calls = <String>[];
  handleMediaCommand(command,
      hasTrack: hasTrack,
      resolving: resolving,
      playing: isPlaying,
      toggle: () => calls.add('toggle'),
      next: () => calls.add('next'),
      previous: () => calls.add('previous'));
  return calls;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('play and pause never do the opposite', () {
    expect(run(MediaCommand.play), ['toggle']);
    expect(run(MediaCommand.play, isPlaying: true), isEmpty);
    expect(run(MediaCommand.pause, isPlaying: true), ['toggle']);
    expect(run(MediaCommand.pause), isEmpty);
    expect(run(MediaCommand.play, resolving: true), isEmpty);
    expect(run(MediaCommand.next), ['next']);
    expect(run(MediaCommand.previous), ['previous']);
    expect(run(MediaCommand.next, hasTrack: false), isEmpty);
  });

  test('the latest state is sent after start, and only when it changes', () async {
    final backend = FakeBackend();
    final controls = MediaControls(backend);
    controls.update(MediaState.stopped);
    controls.update(playing);
    await controls.init((_) {});
    controls.update(const MediaState(status: MediaStatus.playing, title: 'Song'));
    expect(backend.sent, [playing]);
  });

  test('events stop after dispose, which runs once', () async {
    final backend = FakeBackend();
    final controls = MediaControls(backend);
    final heard = <MediaCommand>[];
    await controls.init(heard.add);
    backend.press(MediaCommand.next);
    await controls.dispose();
    await controls.dispose();
    backend.press(MediaCommand.next);
    controls.update(playing);
    expect(heard, [MediaCommand.next]);
    expect(backend.sent, isEmpty);
    expect(backend.disposed, 1);
  });

  test('a platform without controls does not throw', () async {
    final backend = FakeBackend()..fail = true;
    final controls = MediaControls(backend);
    await controls.init((_) {});
    controls.update(playing);
    expect(backend.sent, isEmpty);
    await controls.dispose();
  });

  test('the Windows adapter maps channel calls both ways', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(WindowsMediaBackend.channel, (call) async {
      calls.add(call);
      return call.method == 'init' ? true : null;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(WindowsMediaBackend.channel, null));

    final backend = WindowsMediaBackend();
    final heard = <MediaCommand>[];
    await backend.start(heard.add);
    await backend.update(playing);
    await messenger.handlePlatformMessage(
        WindowsMediaBackend.channel.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('command', 'pause')),
        (_) {});

    expect(heard, [MediaCommand.pause]);
    expect((calls.last.arguments as Map)['status'], 'playing');
    await backend.dispose();
  });
}

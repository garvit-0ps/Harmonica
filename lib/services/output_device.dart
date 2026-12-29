import 'package:just_audio/just_audio.dart';

/// The app never chooses a device, so playback follows the Windows default.
/// The audio backend does not expose the device's name.
Future<String> outputDeviceName(AudioPlayer player) async => 'System default';

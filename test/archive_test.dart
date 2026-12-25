import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/internet_archive.dart';

void main() {
  test('accepts only compatible licences', () {
    expect(isAllowedLicense('https://creativecommons.org/licenses/by/4.0/'), true);
    expect(isAllowedLicense('http://creativecommons.org/publicdomain/zero/1.0/'), true);
    expect(isAllowedLicense('https://creativecommons.org/licenses/by-nc/4.0/'), false);
    expect(isAllowedLicense(null), false);
  });

  test('parses metadata and prefers MP3', () {
    final tracks = parseTracks('x', {
      'metadata': {'licenseurl': 'https://creativecommons.org/licenses/by/4.0/'},
      'files': [
        {'name': 'a b.ogg'},
        {'name': 'a b.mp3', 'length': '3:05'},
      ],
    });
    expect(tracks.single.url.toString(), 'https://archive.org/download/x/a%20b.mp3');
    expect(tracks.single.length, const Duration(seconds: 185));
  });
}

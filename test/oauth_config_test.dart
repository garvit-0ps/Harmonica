import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/youtube_account.dart';

void main() {
  test('missing, empty or malformed credentials are rejected', () {
    expect(validClient('', ''), false);
    expect(validClient('1.apps.googleusercontent.com', '  '), false);
    expect(validClient('', 'secret'), false);
    expect(validClient('not-a-client-id', 'secret'), false);
    expect(validClient(' 1.apps.googleusercontent.com ', 'secret'), true);
  });

  test('a build without --dart-define has no built-in sign-in', () {
    final account = YoutubeAccount();
    expect(account.hasBuiltIn, false);
    expect(account.hasCustom, false);
  });
}

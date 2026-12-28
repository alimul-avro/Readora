import 'package:flutter_test/flutter_test.dart';
import 'package:readora/core/services/github_update_service.dart';

void main() {
  group('GitHubUpdateService', () {
    test('compares semantic release tags accurately', () {
      expect(GitHubUpdateService.isNewerVersion('v1.1.0', '1.0.3'), isTrue);
      expect(GitHubUpdateService.isNewerVersion('v1.0.4', '1.0.3'), isTrue);
      expect(GitHubUpdateService.isNewerVersion('v1.1.0', '1.1.0'), isFalse);
      expect(GitHubUpdateService.isNewerVersion('v1.0.3', '1.1.0'), isFalse);
    });

    test('parses SHA256SUMS.txt asset digests case-insensitively', () {
      const sums =
          '53c9cede871a93cd58ca8bb00be8c71e2829e97b480532fa81b9b6be1c5660b9  Readora-v1.1.0-win64-portable.zip\n'
          'B087AC89F189B734FB45757BD07A493CB42120195D91963EA03362297BDF558B *Readora-v1.1.0-android.apk\n';

      expect(
        GitHubUpdateService.parseSha256ForAsset(
          sums,
          'Readora-v1.1.0-win64-portable.zip',
        ),
        '53c9cede871a93cd58ca8bb00be8c71e2829e97b480532fa81b9b6be1c5660b9',
      );
      expect(
        GitHubUpdateService.parseSha256ForAsset(
          sums,
          'Readora-v1.1.0-android.apk',
        ),
        'b087ac89f189b734fb45757bd07a493cb42120195d91963ea03362297bdf558b',
      );
      expect(
        GitHubUpdateService.parseSha256ForAsset(sums, 'missing.zip'),
        isNull,
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/otp/otp_entry.dart';

void main() {
  group('OtpEntry workspaceIds', () {
    test('legacy JSON without workspaceIds defaults to empty list', () {
      final json = {
        'id': 'o1',
        'serviceName': 'Google',
        'username': 'a@b.com',
        'secret': 'JBSWY3DPEHPK3PXP',
        'algorithm': 'SHA1',
        'digits': 6,
        'period': 30,
        'icon': null,
        'iconColor': null,
        'order': 0,
        'lastModified': 1700000000000,
      };
      final entry = OtpEntry.fromJson(json);
      expect(entry.workspaceIds, isEmpty);
    });

    test('round-trip preserves workspaceIds via JSON', () {
      final json = {
        'id': 'o2',
        'serviceName': 'GitHub',
        'username': '',
        'secret': 'JBSWY3DPEHPK3PXP',
        'algorithm': 'SHA1',
        'digits': 6,
        'period': 30,
        'icon': null,
        'iconColor': null,
        'order': 0,
        'lastModified': 1700000000000,
        'workspaceIds': ['ws-1', 'ws-2'],
      };
      final entry = OtpEntry.fromJson(json);
      expect(entry.workspaceIds, equals(['ws-1', 'ws-2']));
      expect(entry.toJson()['workspaceIds'], equals(['ws-1', 'ws-2']));
    });
  });
}

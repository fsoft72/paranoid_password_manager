import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/workspace_exceptions.dart';

void main() {
  group('WorkspaceNameInvalidException', () {
    test('carries the offending name and a message', () {
      const e = WorkspaceNameInvalidException('   ');
      expect(e.name, equals('   '));
      expect(e.toString(), contains('invalid'));
    });
  });

  group('WorkspaceNameDuplicateException', () {
    test('carries the duplicate name and a message', () {
      const e = WorkspaceNameDuplicateException('Work');
      expect(e.name, equals('Work'));
      expect(e.toString(), contains('Work'));
      expect(e.toString().toLowerCase(), contains('duplicate'));
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/models/workspace_vault.dart';

class _Fake {
  final RxList<String> workspaceIds;
  _Fake(List<String> ids) : workspaceIds = ids.obs;
}

void main() {
  test('stripWorkspaceFromEntries removes the id from each entry', () {
    final entries = [
      _Fake(['a', 'b']),
      _Fake(['b']),
      _Fake([]),
    ];
    WorkspaceVault.stripWorkspaceFromEntries(entries.map((e) => e.workspaceIds), 'b');

    expect(entries[0].workspaceIds, equals(['a']));
    expect(entries[1].workspaceIds, isEmpty);
    expect(entries[2].workspaceIds, isEmpty);
  });

  test('stripWorkspaceFromEntries is a no-op when id is absent', () {
    final entries = [_Fake(['a', 'b'])];
    WorkspaceVault.stripWorkspaceFromEntries(entries.map((e) => e.workspaceIds), 'z');
    expect(entries[0].workspaceIds, equals(['a', 'b']));
  });
}

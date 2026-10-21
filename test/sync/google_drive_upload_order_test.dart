import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/sync_manifest.dart';
import 'package:paranoid_password_manager/sync/google_drive_backend.dart';
import 'package:paranoid_password_manager/sync/sync_backend.dart';

/// Pins the Drive upload order: vault alone first, manifest last.
void main() {
  test('vault is uploaded before the templates and the manifest last', () async {
    final payload = SyncPayload(
      encryptedVault: 'v',
      templatesJson: 't',
      tombstonesJson: 'x',
      manifest: SyncManifest(),
      encryptedOtp: 'o',
      encryptedWorkspaces: 'w',
    );
    final finished = <String>[];

    // The vault upload is slow on purpose: sent in parallel with the
    // templates, it would finish after them.
    await uploadPayloadInOrder(payload, (name, _) async {
      if (name == 'vault.enc') await Future<void>.delayed(const Duration(milliseconds: 50));
      finished.add(name);
    });

    expect(finished.first, 'vault.enc');
    expect(finished.last, 'sync_manifest.json');
    expect(finished.toSet(), {
      'vault.enc',
      'templates.json',
      'tombstones.json',
      'otp.enc',
      'workspaces.enc',
      'sync_manifest.json',
    });
  });
}

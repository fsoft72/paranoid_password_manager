# Workspaces Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a "workspace" concept that lets users group passwords (`VaultEntry`) and 2FA tokens (`OtpEntry`) into named, user-managed buckets, with sync and backup support.

**Architecture:** New standalone `WorkspaceVault` mirroring `OtpVault` (own encrypted file `workspaces.enc`, atomic writes, tombstone deletions reusing the existing `Vault.tombstones` list). Entries gain a `RxList<String> workspaceIds`. Selection state lives in `AppStore` as `RxString currentWorkspaceId`, persisted locally via `flutter_secure_storage`. Sync engine and Google Drive backend get a new `workspaces.enc` payload entry; tombstone replay strips deleted workspace IDs from local entries. UI mirrors `TemplateManagerScreen` for the new selection screen and adds a folder icon to the AppBar of `HomeScreen` and `OtpListScreen`.

**Tech Stack:** Dart / Flutter, GetX (Rx state), `flutter_secure_storage`, triple AES-256-GCM (existing `Vault.enc3` / `Vault.dec3`), `flutter_test`.

**Reference:** see `docs/superpowers/specs/2026-04-27-workspaces-design.md` for the full design.

---

## Conventions

- Run all tests with: `flutter test`
- Run a single file with: `flutter test test/<path>.dart`
- Run a single test with: `flutter test test/<path>.dart --plain-name "<test name>"`
- After every change run `flutter analyze` and fix any new warnings or errors before committing.
- Commit messages follow the existing prefix style (`feat:`, `fix:`, `refactor:`, `test:`). No AI attribution lines (per CLAUDE.md).
- All files end with a trailing newline (per CLAUDE.md).

---

## Task 1: Add `TOMBSTONE_TYPE_WORKSPACE` constant

**Files:**
- Modify: `lib/models/tombstone.dart`
- Test: `test/models/tombstone_test.dart` (create)

- [ ] **Step 1: Write the failing test**

Create `test/models/tombstone_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/tombstone.dart';

void main() {
  group('Tombstone constants', () {
    test('TOMBSTONE_TYPE_WORKSPACE equals "workspace"', () {
      expect(TOMBSTONE_TYPE_WORKSPACE, equals('workspace'));
    });
  });

  group('Tombstone', () {
    test('round-trips workspace tombstone via JSON', () {
      const t = Tombstone(
        id: 'abc',
        type: TOMBSTONE_TYPE_WORKSPACE,
        deletedAt: 1700000000000,
      );
      final json = t.toJson();
      final restored = Tombstone.fromJson(json);
      expect(restored.id, equals('abc'));
      expect(restored.type, equals('workspace'));
      expect(restored.deletedAt, equals(1700000000000));
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/tombstone_test.dart`
Expected: FAIL with "Undefined name 'TOMBSTONE_TYPE_WORKSPACE'".

- [ ] **Step 3: Add the constant**

In `lib/models/tombstone.dart`, immediately after the existing `TOMBSTONE_TYPE_OTP` line:

```dart
const TOMBSTONE_TYPE_WORKSPACE = 'workspace';
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/models/tombstone_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/models/tombstone.dart test/models/tombstone_test.dart
git commit -m "feat(workspaces): add TOMBSTONE_TYPE_WORKSPACE constant"
```

---

## Task 2: Create `Workspace` model

**Files:**
- Create: `lib/models/workspace.dart`
- Test: `test/models/workspace_test.dart` (create)

- [ ] **Step 1: Write the failing test**

Create `test/models/workspace_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/workspace.dart';

void main() {
  group('Workspace', () {
    test('constructor assigns id and name', () {
      final ws = Workspace(name: 'Personal');
      expect(ws.id, isNotEmpty);
      expect(ws.name.value, equals('Personal'));
      expect(ws.lastModified, greaterThan(0));
    });

    test('toJson / fromJson round-trip preserves all fields', () {
      final ws = Workspace(name: 'Work');
      final originalId = ws.id;
      final originalLm = ws.lastModified;

      final json = ws.toJson();
      final restored = Workspace.fromJson(json);

      expect(restored.id, equals(originalId));
      expect(restored.name.value, equals('Work'));
      expect(restored.lastModified, equals(originalLm));
    });

    test('fromJson uses provided id (does not regenerate)', () {
      final json = {
        'id': 'fixed-id-123',
        'name': 'Family',
        'lastModified': 1700000000000,
      };
      final ws = Workspace.fromJson(json);
      expect(ws.id, equals('fixed-id-123'));
      expect(ws.name.value, equals('Family'));
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/workspace_test.dart`
Expected: FAIL — file `lib/models/workspace.dart` does not exist.

- [ ] **Step 3: Create the model**

Create `lib/models/workspace.dart`:

```dart
import 'package:get/get.dart';

import '../utils.dart';

/// A user-defined workspace that groups passwords and 2FA tokens.
///
/// Workspaces are name-only in this iteration (no icon, no color).
/// Persisted in `workspaces.enc` (triple AES-256-GCM).
class Workspace {
  /// Unique workspace identifier (uuid v4). Stable across renames.
  String id;

  /// Reactive display name. Edited in-place to keep references valid.
  RxString name;

  /// Timestamp in ms since epoch; bumped on every mutation for sync merge.
  int lastModified;

  /// Creates a new workspace with a freshly generated id.
  Workspace({required String name})
      : id = generateID(),
        name = name.obs,
        lastModified = DateTime.now().millisecondsSinceEpoch;

  /// Internal constructor for deserialization (preserves id and timestamp).
  Workspace._raw({required this.id, required this.name, required this.lastModified});

  /// Serializes this workspace to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name.value,
      'lastModified': lastModified,
    };
  }

  /// Deserializes a [Workspace] from a JSON map.
  factory Workspace.fromJson(Map<String, dynamic> json) {
    return Workspace._raw(
      id: json['id'] as String,
      name: ((json['name'] as String?) ?? '').obs,
      lastModified: (json['lastModified'] as int?) ?? 0,
    );
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/models/workspace_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/models/workspace.dart test/models/workspace_test.dart
git commit -m "feat(workspaces): add Workspace model with JSON serialization"
```

---

## Task 3: Add workspace exceptions

**Files:**
- Create: `lib/models/workspace_exceptions.dart`
- Test: `test/models/workspace_exceptions_test.dart` (create)

- [ ] **Step 1: Write the failing test**

Create `test/models/workspace_exceptions_test.dart`:

```dart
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/workspace_exceptions_test.dart`
Expected: FAIL — file `lib/models/workspace_exceptions.dart` does not exist.

- [ ] **Step 3: Create the exceptions**

Create `lib/models/workspace_exceptions.dart`:

```dart
/// Thrown when a workspace name is empty or whitespace-only.
class WorkspaceNameInvalidException implements Exception {
  /// The offending name as supplied by the caller.
  final String name;

  /// Creates an exception for an invalid workspace name.
  const WorkspaceNameInvalidException(this.name);

  @override
  String toString() => 'WorkspaceNameInvalidException: name "$name" is invalid (empty or whitespace-only).';
}

/// Thrown when a workspace name collides with an existing workspace
/// (case-insensitive comparison).
class WorkspaceNameDuplicateException implements Exception {
  /// The duplicate name as supplied by the caller.
  final String name;

  /// Creates an exception for a duplicate workspace name.
  const WorkspaceNameDuplicateException(this.name);

  @override
  String toString() => 'WorkspaceNameDuplicateException: a workspace named "$name" already exists (duplicate).';
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/models/workspace_exceptions_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/models/workspace_exceptions.dart test/models/workspace_exceptions_test.dart
git commit -m "feat(workspaces): add WorkspaceName{Invalid,Duplicate}Exception"
```

---

## Task 4: Add `workspaceIds` field to `VaultEntry`

**Files:**
- Modify: `lib/models/vault_entry.dart`
- Test: `test/models/vault_entry_workspace_test.dart` (create)

- [ ] **Step 1: Write the failing test**

Create `test/models/vault_entry_workspace_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';

void main() {
  group('VaultEntry workspaceIds', () {
    test('legacy JSON without workspaceIds defaults to empty list', () {
      final json = {
        'id': 'e1',
        'title': 'GitHub',
        'idTemplate': 'tpl-website',
        'values': <String, String>{},
        'customFields': <dynamic>[],
        'icon': null,
        'iconColor': null,
        'lastModified': 1700000000000,
      };
      final entry = VaultEntry.fromJson(json);
      expect(entry.workspaceIds, isEmpty);
    });

    test('round-trip preserves workspaceIds via JSON', () {
      final json = {
        'id': 'e2',
        'title': 'Email',
        'idTemplate': 'tpl-email',
        'values': <String, String>{},
        'customFields': <dynamic>[],
        'icon': null,
        'iconColor': null,
        'lastModified': 1700000000000,
        'workspaceIds': ['ws-personal', 'ws-work'],
      };
      final entry = VaultEntry.fromJson(json);
      expect(entry.workspaceIds, equals(['ws-personal', 'ws-work']));

      final out = entry.toJson();
      expect(out['workspaceIds'], equals(['ws-personal', 'ws-work']));
    });
  });
}
```

Note: this test does NOT touch `appStore` because it constructs `VaultEntry` only via `fromJson`, which (currently) calls the public constructor that calls `appStore.getVault().getTemplate(...)`. To keep the test isolated, **the implementation must reorder `fromJson` so it does not require an existing template** — see Step 3.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/vault_entry_workspace_test.dart`
Expected: FAIL with "no such getter `workspaceIds`" or similar; the existing `fromJson` may also crash on `appStore` access in tests.

- [ ] **Step 3: Modify `VaultEntry`**

Open `lib/models/vault_entry.dart`. Add a field, update `toJson`, and rewrite `fromJson` to avoid touching `appStore` (the template lookup is unsafe in unit tests; keep `form` lazily resolved):

Replace the class body (keep `import` lines) with:

```dart
import 'package:get/get.dart';

import '../config/store.dart';
import 'field_description.dart';
import 'form_template.dart';
import '../utils.dart';

class VaultEntry {
  late String id;
  late String idTemplate;
  late String title;
  late Map<String, String> values;
  FormTemplate? _form;
  late List<FieldDescription> customFields;
  String? icon;
  String? iconColor;
  int lastModified = 0;

  /// Workspace IDs this entry belongs to. Empty list = unassigned.
  final RxList<String> workspaceIds = <String>[].obs;

  VaultEntry({required this.title, required this.idTemplate, this.icon, this.iconColor}) {
    id = generateID();
    values = {};
    customFields = [];
    lastModified = DateTime.now().millisecondsSinceEpoch;
  }

  /// Returns the [FormTemplate] for this entry, resolving from [appStore] lazily.
  FormTemplate get form {
    _form ??= appStore.getVault().getTemplate(idTemplate)!;
    return _form!;
  }

  /// Allows the controller to override the template (used during template change).
  set form(FormTemplate value) => _form = value;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'values': values,
      'idTemplate': idTemplate,
      'customFields': customFields.map((field) => field.toJson()).toList(),
      'icon': icon,
      'iconColor': iconColor,
      'lastModified': lastModified,
      'workspaceIds': workspaceIds.toList(),
    };
  }

  factory VaultEntry.fromJson(Map<String, dynamic> json) {
    final entry = VaultEntry(
      title: json['title'] as String,
      idTemplate: json['idTemplate'] as String,
      icon: json['icon'] as String?,
      iconColor: json['iconColor'] as String?,
    );
    entry.id = json['id'] as String;
    entry.lastModified = (json['lastModified'] as int?) ?? 0;
    entry.values = Map<String, String>.from(json['values'] ?? {});

    if (json['customFields'] != null) {
      entry.customFields = (json['customFields'] as List)
          .map((field) => FieldDescription.fromJson(field as Map<String, dynamic>))
          .toList();
    }

    final wsList = json['workspaceIds'];
    if (wsList is List) {
      entry.workspaceIds.assignAll(wsList.cast<String>());
    }

    return entry;
  }

  void setFieldDescription(FieldDescription fieldDescription) {
    form.addFieldDescription(fieldDescription);
  }

  void addValue(String idFormField, dynamic value) {
    values[idFormField] = value;
  }

  void addValueByName(String fieldName, dynamic value) {
    final fd = form.getByName(fieldName);
    if (fd != null) {
      values[fd.id] = value;
    }
  }

  bool match(String query) {
    query = query.trim().toLowerCase();
    if (title.toLowerCase().contains(query)) return true;

    for (var field in form.fields) {
      if (field.sensitive) continue;
      if (values[field.id] != null && values[field.id]!.toLowerCase().contains(query)) {
        return true;
      }
    }

    for (var field in customFields) {
      if (field.sensitive) continue;
      if (values[field.id] != null && values[field.id]!.toLowerCase().contains(query)) {
        return true;
      }
    }

    return false;
  }

  void addCustomField(FieldDescription field) {
    field.id = generateID();
    customFields.add(field);
    values[field.id] = '';
  }

  void setIcon(String? iconName, [String? color]) {
    icon = iconName;
    iconColor = color;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/models/vault_entry_workspace_test.dart`
Expected: PASS (2 tests).

Then run the full suite to make sure nothing else broke: `flutter test`
Expected: all passing.

- [ ] **Step 5: Commit**

```bash
git add lib/models/vault_entry.dart test/models/vault_entry_workspace_test.dart
git commit -m "feat(workspaces): add workspaceIds to VaultEntry; lazy template resolve"
```

---

## Task 5: Add `workspaceIds` field to `OtpEntry`

**Files:**
- Modify: `lib/otp/otp_entry.dart`
- Test: `test/otp/otp_entry_workspace_test.dart` (create)

- [ ] **Step 1: Write the failing test**

Create `test/otp/otp_entry_workspace_test.dart`:

```dart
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/otp/otp_entry_workspace_test.dart`
Expected: FAIL with "no such getter `workspaceIds`".

- [ ] **Step 3: Modify `OtpEntry`**

In `lib/otp/otp_entry.dart`:

3a. At the top, add `import 'package:get/get.dart';` ABOVE `import '../utils.dart';` (package imports come first; insert a blank line between the two import groups).

3b. Inside the `OtpEntry` class, immediately after `int lastModified;`, add:

```dart
  /// Workspace IDs this entry belongs to. Empty list = unassigned.
  final RxList<String> workspaceIds = <String>[].obs;
```

3c. Inside `toJson()`, add a final entry before the closing brace:

```dart
      'workspaceIds': workspaceIds.toList(),
```

So the return becomes:

```dart
    return {
      'id': id,
      'serviceName': serviceName,
      'username': username,
      'secret': secret,
      'algorithm': algorithm.toJsonString(),
      'digits': digits,
      'period': period,
      'icon': icon,
      'iconColor': iconColor,
      'order': order,
      'lastModified': lastModified,
      'workspaceIds': workspaceIds.toList(),
    };
```

3d. Inside `factory OtpEntry.fromJson(...)`, after `entry.id = json['id'] as String? ?? generateID();` and before `return entry;`, add:

```dart
    final wsList = json['workspaceIds'];
    if (wsList is List) {
      entry.workspaceIds.assignAll(wsList.cast<String>());
    }
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/otp/otp_entry_workspace_test.dart`
Then: `flutter test`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/otp/otp_entry.dart test/otp/otp_entry_workspace_test.dart
git commit -m "feat(workspaces): add workspaceIds to OtpEntry"
```

---

## Task 6: `WorkspaceVault` — JSON serialization & in-memory CRUD

**Files:**
- Create: `lib/models/workspace_vault.dart`
- Test: `test/models/workspace_vault_test.dart` (create)

This task implements the in-memory parts of `WorkspaceVault`: list, create, rename, byId, nameExists, toJson/fromJson. Disk encryption and cross-vault delete are added in later tasks.

- [ ] **Step 1: Write the failing test**

Create `test/models/workspace_vault_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoid_password_manager/models/workspace.dart';
import 'package:paranoid_password_manager/models/workspace_exceptions.dart';
import 'package:paranoid_password_manager/models/workspace_vault.dart';

void main() {
  late WorkspaceVault vault;

  setUp(() {
    vault = WorkspaceVault();
  });

  group('WorkspaceVault.create', () {
    test('creates a workspace with the given name', () {
      final ws = vault.create('Personal');
      expect(ws.name.value, equals('Personal'));
      expect(vault.workspaces.length, equals(1));
    });

    test('trims surrounding whitespace before storing', () {
      final ws = vault.create('  Work  ');
      expect(ws.name.value, equals('Work'));
    });

    test('rejects empty name', () {
      expect(() => vault.create(''), throwsA(isA<WorkspaceNameInvalidException>()));
    });

    test('rejects whitespace-only name', () {
      expect(() => vault.create('   '), throwsA(isA<WorkspaceNameInvalidException>()));
    });

    test('rejects duplicate name (case-insensitive)', () {
      vault.create('Work');
      expect(() => vault.create('work'), throwsA(isA<WorkspaceNameDuplicateException>()));
      expect(() => vault.create('WORK'), throwsA(isA<WorkspaceNameDuplicateException>()));
    });

    test('keeps workspaces sorted alphabetically (case-insensitive)', () {
      vault.create('Work');
      vault.create('archive');
      vault.create('Personal');
      expect(vault.workspaces.map((w) => w.name.value).toList(),
          equals(['archive', 'Personal', 'Work']));
    });
  });

  group('WorkspaceVault.rename', () {
    test('renames an existing workspace', () {
      final ws = vault.create('Work');
      vault.rename(ws.id, 'Office');
      expect(ws.name.value, equals('Office'));
    });

    test('rejects rename to empty', () {
      final ws = vault.create('Work');
      expect(() => vault.rename(ws.id, '   '),
          throwsA(isA<WorkspaceNameInvalidException>()));
    });

    test('rejects rename collision with another workspace', () {
      final a = vault.create('Work');
      vault.create('Personal');
      expect(() => vault.rename(a.id, 'personal'),
          throwsA(isA<WorkspaceNameDuplicateException>()));
    });

    test('allows renaming to same name (case-only change)', () {
      final ws = vault.create('Work');
      vault.rename(ws.id, 'WORK');
      expect(ws.name.value, equals('WORK'));
    });

    test('throws StateError if id not found', () {
      expect(() => vault.rename('missing-id', 'X'), throwsStateError);
    });
  });

  group('WorkspaceVault.byId / nameExists', () {
    test('byId returns workspace or null', () {
      final ws = vault.create('Work');
      expect(vault.byId(ws.id), same(ws));
      expect(vault.byId('nope'), isNull);
    });

    test('nameExists is case-insensitive and supports excludeId', () {
      final ws = vault.create('Work');
      expect(vault.nameExists('work'), isTrue);
      expect(vault.nameExists('WORK', excludeId: ws.id), isFalse);
      expect(vault.nameExists('other'), isFalse);
    });
  });

  group('WorkspaceVault toJson / fromJson', () {
    test('round-trips workspaces and version', () {
      vault.create('Work');
      vault.create('Personal');
      final json = vault.toJson();

      final restored = WorkspaceVault();
      restored.fromJson(json);

      expect(restored.workspaces.length, equals(2));
      expect(restored.workspaces.map((w) => w.name.value).toList(),
          equals(['Personal', 'Work'])); // alphabetical
    });

    test('fromJson with empty / missing workspaces yields empty list', () {
      final restored = WorkspaceVault();
      restored.fromJson('{"version":1,"workspaces":[]}');
      expect(restored.workspaces, isEmpty);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/workspace_vault_test.dart`
Expected: FAIL — `lib/models/workspace_vault.dart` does not exist.

- [ ] **Step 3: Create `WorkspaceVault`**

Create `lib/models/workspace_vault.dart`:

```dart
import 'dart:convert';

import 'package:get/get.dart';

import 'workspace.dart';
import 'workspace_exceptions.dart';

/// Manages the user's workspaces (named groups for passwords and 2FA tokens).
///
/// Persisted to `workspaces.enc` using the same triple AES-256-GCM scheme as
/// the main vault. Workspace deletions reuse the existing `Vault.tombstones`
/// list with type `'workspace'`.
class WorkspaceVault {
  static const int _formatVersion = 1;

  final RxList<Workspace> _workspaces = <Workspace>[].obs;

  /// Reactive list of workspaces, kept sorted alphabetically (case-insensitive).
  RxList<Workspace> get workspaces => _workspaces;

  /// Returns the workspace with the given [id], or null if not found.
  Workspace? byId(String id) {
    for (final w in _workspaces) {
      if (w.id == id) return w;
    }
    return null;
  }

  /// Returns true when a workspace with [name] already exists (case-insensitive).
  ///
  /// When [excludeId] is provided, that workspace is ignored — useful for
  /// rename validation where the workspace is allowed to keep its own name.
  bool nameExists(String name, {String? excludeId}) {
    final needle = name.trim().toLowerCase();
    for (final w in _workspaces) {
      if (excludeId != null && w.id == excludeId) continue;
      if (w.name.value.toLowerCase() == needle) return true;
    }
    return false;
  }

  /// Creates a new workspace with the given [name].
  ///
  /// Throws [WorkspaceNameInvalidException] if [name] is empty/whitespace-only.
  /// Throws [WorkspaceNameDuplicateException] on case-insensitive collision.
  Workspace create(String name) {
    final trimmed = _validateName(name);
    if (nameExists(trimmed)) {
      throw WorkspaceNameDuplicateException(trimmed);
    }
    final ws = Workspace(name: trimmed);
    _workspaces.add(ws);
    _sort();
    return ws;
  }

  /// Renames the workspace with [id] to [newName].
  ///
  /// Throws [StateError] if [id] is not found.
  /// Throws [WorkspaceNameInvalidException] / [WorkspaceNameDuplicateException]
  /// under the same conditions as [create]; renaming to a case-only variant
  /// of the current name is always allowed.
  void rename(String id, String newName) {
    final trimmed = _validateName(newName);
    if (nameExists(trimmed, excludeId: id)) {
      throw WorkspaceNameDuplicateException(trimmed);
    }
    final ws = byId(id);
    if (ws == null) {
      throw StateError('WorkspaceVault.rename: workspace id "$id" not found');
    }
    ws.name.value = trimmed;
    ws.lastModified = DateTime.now().millisecondsSinceEpoch;
    _sort();
  }

  /// Removes the workspace with [id] from the in-memory list.
  ///
  /// This is the **in-memory** removal only. Cross-vault cleanup (tombstone +
  /// stripping the ID from entries) is done by callers — see
  /// [AppStore.deleteWorkspace] (added in a later task) which orchestrates
  /// the full delete across `Vault`, `OtpVault`, and `tombstones.enc`.
  void removeInMemory(String id) {
    _workspaces.removeWhere((w) => w.id == id);
  }

  /// Replaces the in-memory list with [newWorkspaces] (used by sync merge).
  void replaceAll(List<Workspace> newWorkspaces) {
    _workspaces.clear();
    _workspaces.addAll(newWorkspaces);
    _sort();
  }

  /// Clears in-memory workspaces (called on session lock).
  void clear() {
    _workspaces.clear();
  }

  // ---------------------------------------------------------------------------
  // JSON serialization
  // ---------------------------------------------------------------------------

  /// Serializes all workspaces to a JSON string.
  String toJson() {
    return jsonEncode({
      'version': _formatVersion,
      'workspaces': _workspaces.map((w) => w.toJson()).toList(),
    });
  }

  /// Replaces in-memory workspaces from a JSON string.
  void fromJson(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['workspaces'] as List<dynamic>? ?? [];

    _workspaces.clear();
    for (final item in list) {
      _workspaces.add(Workspace.fromJson(item as Map<String, dynamic>));
    }
    _sort();
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  /// Validates and trims a candidate workspace name; throws on empty input.
  String _validateName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw WorkspaceNameInvalidException(name);
    }
    return trimmed;
  }

  /// Sorts the in-memory list alphabetically (case-insensitive).
  void _sort() {
    _workspaces.sort((a, b) => a.name.value.toLowerCase().compareTo(b.name.value.toLowerCase()));
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/models/workspace_vault_test.dart`
Expected: PASS (all groups, ~13 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/models/workspace_vault.dart test/models/workspace_vault_test.dart
git commit -m "feat(workspaces): WorkspaceVault in-memory CRUD with validation"
```

---

## Task 7: Cross-vault workspace delete (pure-logic helper)

**Files:**
- Modify: `lib/models/workspace_vault.dart`
- Test: `test/models/workspace_vault_delete_test.dart` (create)

This task adds a pure helper `stripWorkspaceFromEntries` that removes a workspace ID from any list of objects exposing a `workspaceIds: RxList<String>` field. The orchestration (which lists to call it on, plus tombstone write + saves) is added on `AppStore` in Task 11.

- [ ] **Step 1: Write the failing test**

Create `test/models/workspace_vault_delete_test.dart`:

```dart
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/workspace_vault_delete_test.dart`
Expected: FAIL — no such method `stripWorkspaceFromEntries`.

- [ ] **Step 3: Add the static helper**

In `lib/models/workspace_vault.dart`, add a static method to the class (e.g., immediately after the `clear()` method):

```dart
  /// Removes [workspaceId] from each [RxList] in [lists].
  ///
  /// Used during workspace deletion (cross-vault cleanup) and during sync
  /// tombstone replay. Mutates the lists in place.
  static void stripWorkspaceFromEntries(
    Iterable<RxList<String>> lists,
    String workspaceId,
  ) {
    for (final list in lists) {
      list.removeWhere((id) => id == workspaceId);
    }
  }
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/models/workspace_vault_delete_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/models/workspace_vault.dart test/models/workspace_vault_delete_test.dart
git commit -m "feat(workspaces): add static helper to strip workspace ID from entry lists"
```

---

## Task 8: `WorkspaceVault.load` / `.save` — encrypted persistence

**Files:**
- Modify: `lib/models/workspace_vault.dart`

These methods cannot be unit-tested without a real encryption key and the application directory. They are verified via `flutter analyze` and exercised end-to-end in later UI tasks. The implementation directly mirrors `OtpVault.load` / `OtpVault.save`.

- [ ] **Step 1: Add `load` and `save`**

In `lib/models/workspace_vault.dart`:

1a. Add imports at the top (after existing imports):

```dart
import 'dart:io';

import 'package:liwe3/utils/debug.dart';

import '../config/store.dart';
```

1b. Add the methods inside the class (after `fromJson`):

```dart
  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  /// Saves workspaces to `workspaces.enc` using triple AES-256-GCM.
  ///
  /// When [notifySync] is true (default), notifies the sync scheduler so
  /// workspace changes trigger an auto-push. Pass false when called from
  /// the sync engine to avoid recursive sync triggers.
  Future<void> save({bool notifySync = true}) async {
    final directory = appStore.appDirectory.value;
    final vault = appStore.getVault();
    final plainJson = toJson();
    final encrypted = vault.enc3(plainJson, appStore.getDerivedKeyBytes());

    final paranoidDir = Directory('${directory.path}/Paranoid');
    if (!await paranoidDir.exists()) await paranoidDir.create(recursive: true);

    final tmpFile = File('${directory.path}/Paranoid/workspaces.enc.tmp');
    await tmpFile.writeAsString(encrypted);
    await tmpFile.rename('${directory.path}/Paranoid/workspaces.enc');

    zprint('=== WorkspaceVault: saved ${_workspaces.length} workspaces');

    if (notifySync && appStore.syncEnabled.value) {
      appStore.syncScheduler.notifyLocalChange();
    }
  }

  /// Loads workspaces from `workspaces.enc`.
  ///
  /// Clears the in-memory list and returns silently if the file does not
  /// exist (first-run / pre-feature vaults, or post-lock reload).
  Future<void> load() async {
    final directory = appStore.appDirectory.value;
    final encFile = File('${directory.path}/Paranoid/workspaces.enc');

    if (!await encFile.exists()) {
      _workspaces.clear();
      return;
    }

    try {
      final encrypted = await encFile.readAsString();
      final vault = appStore.getVault();
      final plainJson = vault.dec3(encrypted, appStore.getDerivedKeyBytes());
      fromJson(plainJson);
      zprint('=== WorkspaceVault: loaded ${_workspaces.length} workspaces');
    } catch (e) {
      zprint('=== WorkspaceVault: failed to load workspaces.enc: $e');
    }
  }
```

- [ ] **Step 2: Verify it analyzes**

Run: `flutter analyze`
Expected: no new warnings for `lib/models/workspace_vault.dart`.

- [ ] **Step 3: Re-run all unit tests to confirm nothing regressed**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 4: Commit**

```bash
git add lib/models/workspace_vault.dart
git commit -m "feat(workspaces): WorkspaceVault load/save with triple AES-256-GCM"
```

---

## Task 9: Wire `WorkspaceVault` into `AppStore` + selection state

**Files:**
- Modify: `lib/config/store.dart`

- [ ] **Step 1: Add the imports and fields**

In `lib/config/store.dart`:

1a. Add at the top of the existing import block:

```dart
import '../models/workspace.dart';
import '../models/workspace_vault.dart';
import '../models/workspace_exceptions.dart';
```

1b. Add a new constant near the other `SETTING_*` constants (right after `SETTING_FAST_UNLOCK_BLOB`):

```dart
const SETTING_CURRENT_WORKSPACE_ID = "currentWorkspaceId";
```

1c. Inside `class AppStore`, immediately after the `final OtpVault otpVault = OtpVault();` line, add:

```dart
  /// The global workspace vault instance.
  final WorkspaceVault workspaceVault = WorkspaceVault();

  /// Reactive ID of the currently-selected workspace.
  ///
  /// Empty string means "All" (no filter). Persisted locally per-device
  /// via [secureStorage]; not synced.
  RxString currentWorkspaceId = ''.obs;
```

- [ ] **Step 2: Persist + restore the selected workspace**

2a. Inside `Future<bool> init()`, immediately before `return true;`, add:

```dart
    currentWorkspaceId.value =
        await secureStorage.read(key: SETTING_CURRENT_WORKSPACE_ID) ?? '';
```

2b. Add a new method to the class (place it next to other small setters, e.g., after `setInactivityTimeout`):

```dart
  /// Persists the current workspace selection.
  ///
  /// Pass empty string for "All" (no filter). The startup guard in
  /// [reconcileCurrentWorkspace] resets a stale ID after sync deletions.
  Future<void> setCurrentWorkspaceId(String id) async {
    currentWorkspaceId.value = id;
    await secureStorage.write(key: SETTING_CURRENT_WORKSPACE_ID, value: id);
  }

  /// Resets [currentWorkspaceId] to '' if it points to a workspace that no
  /// longer exists. Call after [WorkspaceVault.load] and after sync.
  Future<void> reconcileCurrentWorkspace() async {
    if (currentWorkspaceId.value.isEmpty) return;
    if (workspaceVault.byId(currentWorkspaceId.value) == null) {
      await setCurrentWorkspaceId('');
    }
  }
```

- [ ] **Step 3: Add the cross-vault delete orchestrator**

Add another method on `AppStore` (next to `setCurrentWorkspaceId`):

```dart
  /// Deletes a workspace and removes its ID from every entry across vaults.
  ///
  /// Order:
  /// 1. Remove the workspace from [workspaceVault].
  /// 2. Add a `workspace` tombstone to the shared tombstones list.
  /// 3. Strip the ID from every [VaultEntry] and [OtpEntry].
  /// 4. Save the password vault (cascades vault.enc, otp.enc, tombstones.enc,
  ///    and workspaces.enc — see Vault.saveVault changes in a later task).
  /// 5. Reset [currentWorkspaceId] to '' if it was the deleted workspace.
  ///
  /// If a partial save fails, the tombstone is the source of truth on the
  /// next load/sync — orphan IDs are stripped on the next reload.
  Future<void> deleteWorkspace(String id) async {
    final vault = getVault();

    workspaceVault.removeInMemory(id);

    vault.tombstones.add(Tombstone(
      id: id,
      type: TOMBSTONE_TYPE_WORKSPACE,
      deletedAt: DateTime.now().millisecondsSinceEpoch,
    ));

    WorkspaceVault.stripWorkspaceFromEntries(
      vault.entries.map((e) => e.workspaceIds),
      id,
    );
    WorkspaceVault.stripWorkspaceFromEntries(
      otpVault.entries.map((e) => e.workspaceIds),
      id,
    );

    if (currentWorkspaceId.value == id) {
      await setCurrentWorkspaceId('');
    }

    await vault.saveVault(force: true);
    await workspaceVault.save();
  }
```

3b. At the top of `lib/config/store.dart`, add the missing imports for the symbols used above:

```dart
import '../models/tombstone.dart';
```

(Workspace and WorkspaceVault are already imported in Step 1a.)

- [ ] **Step 4: Clear workspace vault during lock**

Inside `void lockSession()`, immediately after the `otpVault.clear();` line, add:

```dart
    workspaceVault.clear();
    currentWorkspaceId.value = '';
```

- [ ] **Step 5: Verify it analyzes**

Run: `flutter analyze lib/config/store.dart`
Expected: no new errors or warnings.

- [ ] **Step 6: Run all tests to confirm nothing regressed**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 7: Commit**

```bash
git add lib/config/store.dart
git commit -m "feat(workspaces): wire WorkspaceVault and currentWorkspaceId into AppStore"
```

---

## Task 10: `Vault.loadVault` / `saveVault` integration

**Files:**
- Modify: `lib/models/vault.dart`

- [ ] **Step 1: Load workspaces alongside other vault data**

In `lib/models/vault.dart`, find the `loadVault()` method (around line 861). Replace its body with:

```dart
  void loadVault() async {
    if (appStore.derivedKeyBytes != null) {
      await _templateManager.load();
      await entriesLoad();
      await tombstonesLoad();
      await appStore.otpVault.load();
      await appStore.workspaceVault.load();
      await appStore.reconcileCurrentWorkspace();
      _syncManifest = await SyncManifest.load();
    }
  }
```

- [ ] **Step 2: Save workspaces during full vault save**

In `Future<void> saveVault(...)` (around line 528), inside the existing block that conditionally saves `otpVault`, add a workspace-save line. Replace:

```dart
    if (appStore.otpVault.entries.isNotEmpty) {
      await appStore.otpVault.save();
    }
```

with:

```dart
    if (appStore.otpVault.entries.isNotEmpty) {
      await appStore.otpVault.save(notifySync: false);
    }
    if (appStore.workspaceVault.workspaces.isNotEmpty) {
      await appStore.workspaceVault.save(notifySync: false);
    }
```

The `notifySync: false` change to the OTP save is intentional: `saveVault` already calls `appStore.syncScheduler.notifyLocalChange()` once at the end, and double-notifying causes redundant scheduler work.

- [ ] **Step 3: Re-encrypt `workspaces.enc` during KDF migration**

In the `_migrateKdf()` method (around line 244), find the OTP re-encryption block (the `if (await otpFile.exists())` block ending around line 284). Immediately after that block, add:

```dart
    // Re-encrypt workspaces.enc with new key if it exists.
    final workspacesFile = File('${directory.path}/Paranoid/workspaces.enc');
    if (await workspacesFile.exists()) {
      final encWs = await workspacesFile.readAsString();
      final plainWs = dec3(encWs, oldKeyBytes);
      final newEncWs = enc3(plainWs, newKeyBytes);
      final tmpWs = File('${directory.path}/Paranoid/workspaces.enc.tmp');
      await tmpWs.writeAsString(newEncWs);
      await tmpWs.rename('${directory.path}/Paranoid/workspaces.enc');
    }
```

- [ ] **Step 4: Verify it analyzes**

Run: `flutter analyze lib/models/vault.dart`
Expected: no new errors or warnings.

- [ ] **Step 5: Run all tests**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/models/vault.dart
git commit -m "feat(workspaces): load/save/migrate workspaces.enc alongside the vault"
```

---

## Task 11: Sync engine — workspace merge & tombstone replay

**Files:**
- Modify: `lib/sync/sync_backend.dart`
- Modify: `lib/sync/sync_engine.dart`

- [ ] **Step 1: Extend `SyncPayload` with optional `encryptedWorkspaces`**

In `lib/sync/sync_backend.dart`, modify `class SyncPayload`:

1a. Add a field after `encryptedOtp`:

```dart
  /// The triple-encrypted workspaces (contents of workspaces.enc).
  /// Null for backward compatibility with clients without workspaces.
  final String? encryptedWorkspaces;
```

1b. Add the parameter to the constructor:

```dart
  const SyncPayload({
    required this.encryptedVault,
    required this.templatesJson,
    required this.tombstonesJson,
    required this.manifest,
    this.encryptedOtp,
    this.encryptedWorkspaces,
  });
```

- [ ] **Step 2: Read/write `workspaces.enc` in the Google Drive backend**

In `lib/sync/google_drive_backend.dart`:

2a. Add a constant next to the others (after `_OTP_FILE`):

```dart
const _WORKSPACES_FILE = 'workspaces.enc';
```

2b. Inside `fetchRemoteData()`, extend the parallel `_findFile` and download lists to also fetch `_WORKSPACES_FILE`. Replace the existing block from `final fileIds = ...` through `final encryptedOtp = ...` with:

```dart
    final fileIds = await Future.wait([
      _findFile(_MANIFEST_FILE),
      _findFile(_VAULT_FILE),
      _findFile(_TEMPLATES_FILE),
      _findFile(_TOMBSTONES_FILE),
      _findFile(_OTP_FILE),
      _findFile(_WORKSPACES_FILE),
    ]);
    final manifestId = fileIds[0];
    final vaultId = fileIds[1];
    final templatesId = fileIds[2];
    final tombstonesId = fileIds[3];
    final otpId = fileIds[4];
    final workspacesId = fileIds[5];

    if (manifestId == null) {
      throw Exception('No remote data found');
    }
    if (vaultId == null || templatesId == null) {
      throw Exception('Incomplete remote data (missing vault or templates)');
    }

    final downloads = await Future.wait([
      _downloadFileContent(manifestId),
      _downloadFileContent(vaultId),
      _downloadFileContent(templatesId),
      tombstonesId != null ? _downloadFileContent(tombstonesId) : Future.value('{"tombstones":[]}'),
      otpId != null ? _downloadFileContent(otpId) : Future.value(''),
      workspacesId != null ? _downloadFileContent(workspacesId) : Future.value(''),
    ]);
    final manifest = SyncManifest.fromJsonString(downloads[0]);
    final encryptedVault = downloads[1];
    final templatesJson = downloads[2];
    final tombstonesJson = downloads[3];
    final encryptedOtp = downloads[4].isNotEmpty ? downloads[4] : null;
    final encryptedWorkspaces = downloads[5].isNotEmpty ? downloads[5] : null;
```

2c. Update the `return SyncPayload(...)` to pass `encryptedWorkspaces: encryptedWorkspaces,`:

```dart
    return SyncPayload(
      encryptedVault: encryptedVault,
      templatesJson: templatesJson,
      tombstonesJson: tombstonesJson,
      manifest: manifest,
      encryptedOtp: encryptedOtp,
      encryptedWorkspaces: encryptedWorkspaces,
    );
```

2d. In `uploadData(SyncPayload payload)`, extend the `Future.wait([...])` block:

```dart
    await Future.wait([
      _uploadFile(_VAULT_FILE, payload.encryptedVault),
      _uploadFile(_TEMPLATES_FILE, payload.templatesJson),
      _uploadFile(_TOMBSTONES_FILE, payload.tombstonesJson),
      if (payload.encryptedOtp != null) _uploadFile(_OTP_FILE, payload.encryptedOtp!),
      if (payload.encryptedWorkspaces != null)
        _uploadFile(_WORKSPACES_FILE, payload.encryptedWorkspaces!),
    ]);
```

- [ ] **Step 3: Merge workspaces in `SyncEngine.performSync`**

In `lib/sync/sync_engine.dart`:

3a. Add an import at the top:

```dart
import '../models/workspace.dart';
import '../models/workspace_vault.dart';
```

3b. Inside `performSync`, after the OTP merge block (the `if (remotePayload.encryptedOtp != null && ...)` block ending around line 177), add:

```dart
    // 7c. Merge workspaces (if remote has workspace data).
    List<Workspace>? mergedWorkspaces;
    if (remotePayload.encryptedWorkspaces != null && remotePayload.encryptedWorkspaces!.isNotEmpty) {
      try {
        final remoteWsJson = vault.dec3(remotePayload.encryptedWorkspaces!, syncKeyMaterial);
        final remoteWorkspaces = _parseWorkspaces(remoteWsJson);
        final localWorkspaces = List<Workspace>.from(appStore.workspaceVault.workspaces);
        mergedWorkspaces = _mergeByTimestamp<Workspace>(
          local: localWorkspaces,
          remote: remoteWorkspaces,
          idOf: (w) => w.id,
          timestampOf: (w) => w.lastModified,
          tombstoneType: TOMBSTONE_TYPE_WORKSPACE,
          localTombstones: localTombstones,
          remoteTombstones: remoteTombstones,
        );
      } catch (e) {
        zprint('=== SyncEngine: workspace merge failed (non-fatal): $e');
      }
    }
```

3c. After the existing `if (mergedOtpEntries != null) { appStore.otpVault.replaceAll(...); }` block, add:

```dart
    if (mergedWorkspaces != null) {
      appStore.workspaceVault.replaceAll(mergedWorkspaces);
    }
```

3d. After Step 8 ("Apply merged data to local vault"), and before Step 9 ("Save locally"), add tombstone replay for any workspace tombstones — strip orphaned workspace IDs from local entries:

```dart
    // 8b. Tombstone replay for workspaces: strip orphaned IDs from entries.
    final workspaceTombstones = mergedTombstones
        .where((t) => t.type == TOMBSTONE_TYPE_WORKSPACE)
        .map((t) => t.id)
        .toSet();
    if (workspaceTombstones.isNotEmpty) {
      for (final id in workspaceTombstones) {
        WorkspaceVault.stripWorkspaceFromEntries(
          vault.entries.map((e) => e.workspaceIds),
          id,
        );
        WorkspaceVault.stripWorkspaceFromEntries(
          appStore.otpVault.entries.map((e) => e.workspaceIds),
          id,
        );
      }
      // Reset selection if the active workspace was deleted on another device.
      if (workspaceTombstones.contains(appStore.currentWorkspaceId.value)) {
        await appStore.setCurrentWorkspaceId('');
      }
    }
```

3e. Add a `_parseWorkspaces` helper next to `_parseOtpEntries`:

```dart
  /// Parses workspaces from a JSON string using [WorkspaceVault]'s format.
  List<Workspace> _parseWorkspaces(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final list = map['workspaces'] as List<dynamic>? ?? [];
    return list.map((e) => Workspace.fromJson(e as Map<String, dynamic>)).toList();
  }
```

3f. In `_pushLocalData`, before the `final payload = SyncPayload(...)` construction, encrypt workspaces if any exist:

```dart
    String? encWorkspaces;
    if (appStore.workspaceVault.workspaces.isNotEmpty) {
      final wsJson = appStore.workspaceVault.toJson();
      encWorkspaces = vault.enc3(wsJson, syncKeyMaterial);
    }
```

3g. Then update the `SyncPayload(...)` constructor to pass it:

```dart
    final payload = SyncPayload(
      encryptedVault: encVault,
      templatesJson: templatesJson,
      tombstonesJson: tombstonesJson,
      manifest: vault.syncManifest,
      encryptedOtp: encOtp,
      encryptedWorkspaces: encWorkspaces,
    );
```

3h. Import the tombstone constant if not already imported. The existing top-level import block already includes `'../models/tombstone.dart';`, which provides `TOMBSTONE_TYPE_WORKSPACE` (added in Task 1).

- [ ] **Step 4: Verify it analyzes**

Run: `flutter analyze lib/sync/`
Expected: no new errors or warnings.

- [ ] **Step 5: Run all tests**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/sync/sync_backend.dart lib/sync/sync_engine.dart lib/sync/google_drive_backend.dart
git commit -m "feat(workspaces): sync workspaces.enc and replay workspace tombstones"
```

---

## Task 12: Backup zip — include `workspaces.json`

**Files:**
- Modify: `lib/models/vault.dart`

The existing backup writes plain JSON files into a (possibly password-encrypted) zip. Following Decision 9-B, we add an **optional** `workspaces.json` section: older app versions ignore it on import, newer versions restore it.

- [ ] **Step 1: Include workspaces in the export zip**

In `lib/models/vault.dart`, find `Future<File?> createZip(String? password)`. After the existing OTP block (the `if (appStore.otpVault.entries.isNotEmpty) { ... encoder.addFile(otpFile, 'otp.json'); ... }` block, around line 642), add:

```dart
      // Include workspaces in the backup if any exist
      if (appStore.workspaceVault.workspaces.isNotEmpty) {
        final wsFile = File('${directory.path}/Paranoid/workspaces.json.tmp');
        await wsFile.writeAsString(appStore.workspaceVault.toJson());
        await encoder.addFile(wsFile, 'workspaces.json');
        await wsFile.delete();
      }
```

- [ ] **Step 2: Restore workspaces on import**

In the same file, find `Future<void> backupImport(...)`. After the existing OTP restore block (`try { ... appStore.otpVault.fromJson(otpJSON); } catch (_) { ... }`), add:

```dart
      // Restore workspaces if present in the backup (optional section)
      try {
        final wsFile = zip.firstWhere((file) => file.name == 'workspaces.json');
        final wsJSON = utf8.decode(wsFile.content);
        appStore.workspaceVault.fromJson(wsJSON);
      } catch (_) {
        // workspaces.json not present in older backups — ignore
      }
```

- [ ] **Step 3: Verify it analyzes**

Run: `flutter analyze lib/models/vault.dart`
Expected: no new errors.

- [ ] **Step 4: Run all tests**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/models/vault.dart
git commit -m "feat(workspaces): include workspaces.json in backup zip (optional, fwd-compat)"
```

---

## Task 13: `WorkspaceSelectionScreen` — list, dialogs, gestures

**Files:**
- Create: `lib/screens/workspace_selection.dart`

This is a UI task; the screen mirrors `TemplateManagerScreen`'s layout. No unit tests are added — verification is via `flutter analyze` and the manual smoke test at the end of the plan.

- [ ] **Step 1: Create the screen**

Create `lib/screens/workspace_selection.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/app_colors.dart';
import '../config/store.dart';
import '../models/workspace.dart';
import '../models/workspace_exceptions.dart';
import '../utils/snackbar_helper.dart';

/// Screen that lists workspaces and lets the user select / create / rename / delete.
///
/// Mirrors [TemplateManagerScreen]'s visual style. The pinned "All" row maps
/// to `currentWorkspaceId == ''` (no filter).
class WorkspaceSelectionScreen extends StatelessWidget {
  const WorkspaceSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text('Workspaces'),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
            stops: [0.0, 0.3],
          ),
        ),
        child: Obx(() {
          final workspaces = appStore.workspaceVault.workspaces;
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
            children: [
              _buildAllRow(context),
              if (workspaces.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
                  child: Center(
                    child: Text(
                      'No workspaces yet. Tap + to create one.',
                      style: TextStyle(color: Colors.grey[500]),
                    ),
                  ),
                )
              else
                ...workspaces.map((w) => _buildWorkspaceRow(context, w)),
            ],
          );
        }),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colorScheme.primary,
        onPressed: () => _showCreateDialog(context),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Rows
  // ---------------------------------------------------------------------------

  Widget _buildAllRow(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await appStore.setCurrentWorkspaceId('');
          Get.back();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.FIELD_ROW_BG,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.primary.withAlpha(30), width: 0.5),
          ),
          child: Row(
            children: [
              Icon(Icons.all_inclusive_rounded, color: colorScheme.primary.withAlpha(180)),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('All', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              ),
              Obx(() => appStore.currentWorkspaceId.value.isEmpty
                  ? Icon(Icons.check_rounded, color: colorScheme.primary)
                  : const SizedBox.shrink()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWorkspaceRow(BuildContext context, Workspace w) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await appStore.setCurrentWorkspaceId(w.id);
          Get.back();
        },
        onLongPress: () => _showRowMenu(context, w),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.FIELD_ROW_BG,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.primary.withAlpha(30), width: 0.5),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_rounded, color: colorScheme.primary.withAlpha(180)),
              const SizedBox(width: 12),
              Expanded(
                child: Obx(() => Text(
                      w.name.value,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    )),
              ),
              Obx(() {
                final isSelected = appStore.currentWorkspaceId.value == w.id;
                if (isSelected) {
                  return Icon(Icons.check_rounded, color: colorScheme.primary);
                }
                return PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: colorScheme.primary.withAlpha(150)),
                  onSelected: (value) {
                    if (value == 'rename') _showRenameDialog(context, w);
                    if (value == 'delete') _showDeleteDialog(context, w);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem<String>(value: 'rename', child: Text('Rename')),
                    PopupMenuItem<String>(value: 'delete', child: Text('Delete')),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showRowMenu(BuildContext context, Workspace w) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.NAVY_DARK,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Rename'),
              onTap: () {
                Navigator.pop(ctx);
                _showRenameDialog(context, w);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(ctx);
                _showDeleteDialog(context, w);
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

  void _showCreateDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New workspace'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final name = controller.text;
              try {
                appStore.workspaceVault.create(name);
                appStore.workspaceVault.save();
                Navigator.pop(ctx);
              } on WorkspaceNameInvalidException {
                _showError('Workspace name cannot be empty');
              } on WorkspaceNameDuplicateException catch (e) {
                _showError('A workspace named "${e.name}" already exists');
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showRenameDialog(BuildContext context, Workspace w) {
    final controller = TextEditingController(text: w.name.value);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename workspace'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final name = controller.text;
              try {
                appStore.workspaceVault.rename(w.id, name);
                appStore.workspaceVault.save();
                Navigator.pop(ctx);
              } on WorkspaceNameInvalidException {
                _showError('Workspace name cannot be empty');
              } on WorkspaceNameDuplicateException catch (e) {
                _showError('A workspace named "${e.name}" already exists');
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showDeleteDialog(BuildContext context, Workspace w) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Delete workspace '${w.name.value}'?"),
        content: const Text(
          'Entries assigned to this workspace will not be deleted. '
          'Only the workspace tag is removed.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await appStore.deleteWorkspace(w.id);
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showError(String message) {
    showSafeSnackbar(
      title: 'Error',
      message: message,
      backgroundColor: Colors.red.withAlpha(200),
    );
  }
}
```

- [ ] **Step 2: Verify it analyzes**

Run: `flutter analyze lib/screens/workspace_selection.dart`
Expected: no new errors or warnings.

- [ ] **Step 3: Run all tests**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 4: Commit**

```bash
git add lib/screens/workspace_selection.dart
git commit -m "feat(workspaces): add WorkspaceSelectionScreen with create/rename/delete"
```

---

## Task 14: `HomeScreen` — folder icon, title, filter, auto-assign

**Files:**
- Modify: `lib/screens/home.dart`

- [ ] **Step 1: Add the import**

Near the existing screen imports (around line 17-22), add:

```dart
import 'workspace_selection.dart';
```

- [ ] **Step 2: Filter entries by current workspace**

Replace the `entries` getter (lines 30-43) with:

```dart
  List<VaultEntry> get entries {
    List<VaultEntry> entr = searchQuery.value == ''
        ? [...vault.entries]
        : [...vault.search(searchQuery.value)];

    final wsId = appStore.currentWorkspaceId.value;
    if (wsId.isNotEmpty) {
      entr = entr.where((e) => e.workspaceIds.contains(wsId)).toList();
    }

    entr.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return entr;
  }
```

- [ ] **Step 3: Add folder-icon AppBar action**

In `Widget build(...)` (around line 422), the AppBar currently has `actions: [_menu()]`. Replace with:

```dart
          actions: [
            Obx(() {
              final active = appStore.currentWorkspaceId.value.isNotEmpty;
              return IconButton(
                icon: Icon(active ? Icons.folder : Icons.folder_outlined),
                tooltip: 'Workspaces',
                onPressed: () => Get.to(() => const WorkspaceSelectionScreen()),
              );
            }),
            _menu(),
          ],
```

- [ ] **Step 4: Replace search-bar title with workspace-aware title**

In the same `build(...)` method, the existing `title: _searchBar()` shows the search bar in the AppBar title. We keep the search bar but reactively prefix the active workspace name when applicable. Replace the existing `title: _searchBar(),` line with:

```dart
          title: Obx(() {
            final wsId = appStore.currentWorkspaceId.value;
            if (wsId.isEmpty) return _searchBar();
            final ws = appStore.workspaceVault.byId(wsId);
            if (ws == null) return _searchBar();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(
                    ws.name.value,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                ),
                _searchBar(),
              ],
            );
          }),
```

- [ ] **Step 5: Empty-workspace state**

Inside the `Expanded(child: Obx(() { ... }))` block (around line 454), find the `final letters = grouped.keys.toList()..sort();` line. Immediately before the existing `return ListView.builder(...)`, add:

```dart
              if (letters.isEmpty &&
                  appStore.currentWorkspaceId.value.isNotEmpty &&
                  searchQuery.value.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'No entries in this workspace yet.',
                      style: TextStyle(color: Colors.grey[500]),
                    ),
                  ),
                );
              }
```

- [ ] **Step 6: Auto-assign current workspace on new entry creation**

The FAB navigates to `TemplateChooseScreen()`, which eventually constructs a new `VaultEntry` and pushes `EntryEditScreen`. The simplest place to set the workspace is *after the new entry is built* in `EntryEditScreen` itself; we wire it in Task 16.

For HomeScreen, no further FAB change is required — Task 16 handles auto-assign uniformly for both new-entry and edit-entry flows.

- [ ] **Step 7: Verify it analyzes**

Run: `flutter analyze lib/screens/home.dart`
Expected: no new errors. Some lint warnings about `Obx` containing reactive dependencies are normal.

- [ ] **Step 8: Commit**

```bash
git add lib/screens/home.dart
git commit -m "feat(workspaces): HomeScreen folder icon, title, filter, empty state"
```

---

## Task 15: `OtpListScreen` — folder icon, title, filter

**Files:**
- Modify: `lib/screens/otp_list_screen.dart`

- [ ] **Step 1: Add the import**

Near other screen imports (around line 19), add:

```dart
import 'workspace_selection.dart';
```

- [ ] **Step 2: Filter OTP entries by current workspace**

Find the `_filteredEntries` getter (around line 60) and replace it with:

```dart
  List<OtpEntry> get _filteredEntries {
    final entries = appStore.otpVault.search(_searchQuery.value);
    final wsId = appStore.currentWorkspaceId.value;
    final filtered = wsId.isEmpty
        ? entries
        : entries.where((e) => e.workspaceIds.contains(wsId)).toList();
    filtered.sort((a, b) => a.order.compareTo(b.order));
    return filtered;
  }
```

- [ ] **Step 3: Add folder-icon to the AppBar actions**

Find `actions: [_menu()],` (around line 245). Replace with:

```dart
        actions: [
          Obx(() {
            final active = appStore.currentWorkspaceId.value.isNotEmpty;
            return IconButton(
              icon: Icon(active ? Icons.folder : Icons.folder_outlined),
              tooltip: 'Workspaces',
              onPressed: () => Get.to(() => const WorkspaceSelectionScreen()),
            );
          }),
          _menu(),
        ],
```

- [ ] **Step 4: Workspace-aware AppBar title**

Find `title: _searchBar(),` (around line 244). Replace with:

```dart
        title: Obx(() {
          final wsId = appStore.currentWorkspaceId.value;
          if (wsId.isEmpty) return _searchBar();
          final ws = appStore.workspaceVault.byId(wsId);
          if (ws == null) return _searchBar();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Text(
                  ws.name.value,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ),
              _searchBar(),
            ],
          );
        }),
```

- [ ] **Step 5: Empty-workspace state**

Inside the `Obx(() { ... })` block where the empty-list check lives (around line 270, the `if (entries.isEmpty)` branch), update the message to be workspace-aware. Replace the existing `if (entries.isEmpty) { return Center( ... ); }` block with:

```dart
          if (entries.isEmpty) {
            final wsId = appStore.currentWorkspaceId.value;
            final wsActive = wsId.isNotEmpty && _searchQuery.value.isEmpty;
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.security, size: 64, color: colorScheme.primary.withAlpha(60)),
                  const SizedBox(height: 16),
                  Text(
                    wsActive ? 'No 2FA tokens in this workspace yet' : 'No 2FA tokens yet',
                    style: TextStyle(fontSize: 18, color: Colors.grey[500]),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    IS_DESKTOP ? 'Tap + to add manually' : 'Tap + to scan a QR code',
                    style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                  ),
                ],
              ),
            );
          }
```

- [ ] **Step 6: Verify it analyzes**

Run: `flutter analyze lib/screens/otp_list_screen.dart`
Expected: no new errors.

- [ ] **Step 7: Commit**

```bash
git add lib/screens/otp_list_screen.dart
git commit -m "feat(workspaces): OtpListScreen folder icon, title, filter, empty state"
```

---

## Task 16: `EntryEditScreen` — workspace checkboxes + auto-assign

**Files:**
- Modify: `lib/screens/entry_edit.dart`
- Modify: `lib/controllers/entry_edit_controller.dart` (only if needed for Obx refresh — see Step 2)

- [ ] **Step 1: Auto-assign current workspace on new entries**

Inside the `EntryEditScreen` constructor (around line 26), after `controller = Get.put(...)`, add a workspace pre-fill for new entries:

```dart
  EntryEditScreen({super.key, required this.vaultEntry}) {
    controller = Get.put(EntryEditController(vaultEntry: vaultEntry));
    final wsId = appStore.currentWorkspaceId.value;
    if (wsId.isNotEmpty &&
        vaultEntry.title.isEmpty &&
        vaultEntry.workspaceIds.isEmpty) {
      vaultEntry.workspaceIds.add(wsId);
    }
  }
```

This guard (`vaultEntry.title.isEmpty && vaultEntry.workspaceIds.isEmpty`) ensures the auto-assign only happens for freshly-created entries — editing an existing entry never re-applies the current workspace.

- [ ] **Step 2: Add the workspace checkbox section**

In `Widget build(...)`, locate the `body: Container( ... child: Column( ... children: [ Expanded(...), TagInput() ] ))` block (around lines 89-123). Replace the inner `Column`'s `children:` list to include the workspace section:

```dart
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: GetBuilder<EntryEditController>(
                  builder: (controller) => ListView(
                    children: [
                      ...template.fields.map((field) {
                        final value = vaultEntry.values[field.id] ?? '';
                        return _buildField(context, field, value);
                      }),
                      if (vaultEntry.customFields.isNotEmpty) ...[
                        ...vaultEntry.customFields.map((field) {
                          final value = vaultEntry.values[field.id] ?? '';
                          return _buildField(context, field, value, isCustom: true);
                        }),
                      ],
                      _buildWorkspaceSection(context),
                    ],
                  ),
                ),
              ),
            ),
            TagInput()
          ],
        ),
```

- [ ] **Step 3: Implement `_buildWorkspaceSection`**

Add a method to the `EntryEditScreen` class (after `_buildField`):

```dart
  Widget _buildWorkspaceSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Obx(() {
      final workspaces = appStore.workspaceVault.workspaces;
      if (workspaces.isEmpty) return const SizedBox.shrink();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 24.0, bottom: 8.0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colorScheme.primary.withAlpha(15),
                borderRadius: BorderRadius.circular(8),
                border: Border(
                  bottom: BorderSide(color: colorScheme.primary.withAlpha(25), width: 0.5),
                ),
              ),
              child: Text(
                'Workspaces',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary.withAlpha(200),
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          ...workspaces.map((w) => Obx(() {
                final isChecked = vaultEntry.workspaceIds.contains(w.id);
                return CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  title: Text(w.name.value),
                  value: isChecked,
                  onChanged: (v) {
                    if (v == true) {
                      if (!vaultEntry.workspaceIds.contains(w.id)) {
                        vaultEntry.workspaceIds.add(w.id);
                      }
                    } else {
                      vaultEntry.workspaceIds.remove(w.id);
                    }
                  },
                );
              })),
        ],
      );
    });
  }
```

- [ ] **Step 4: Verify it analyzes**

Run: `flutter analyze lib/screens/entry_edit.dart`
Expected: no new errors.

- [ ] **Step 5: Run all tests**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/screens/entry_edit.dart
git commit -m "feat(workspaces): EntryEditScreen workspace checkboxes + auto-assign"
```

---

## Task 17: `OtpEditScreen` — workspace checkboxes + auto-assign

**Files:**
- Modify: `lib/screens/otp_edit_screen.dart`

- [ ] **Step 1: Track in-progress workspace IDs in widget state**

In `_OtpEditScreenState`, alongside the other `late ...` field declarations (around lines 30-38), add:

```dart
  late List<String> _workspaceIds;
```

In `initState()`, initialize it from the entry (or empty for new) and auto-assign current workspace for new entries:

Replace the existing `initState` body with:

```dart
  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _serviceNameCtrl = TextEditingController(text: e?.serviceName ?? '');
    _usernameCtrl = TextEditingController(text: e?.username ?? '');
    _secretCtrl = TextEditingController(text: e?.secret ?? '');
    _algorithm = e?.algorithm ?? OtpAlgorithm.sha1;
    _digits = e?.digits ?? 6;
    _period = e?.period ?? 30;
    _icon = e?.icon;
    _iconColor = e?.iconColor;

    if (e != null) {
      _workspaceIds = List<String>.from(e.workspaceIds);
    } else {
      _workspaceIds = [];
      final wsId = appStore.currentWorkspaceId.value;
      if (wsId.isNotEmpty) _workspaceIds.add(wsId);
    }

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }
```

- [ ] **Step 2: Persist `_workspaceIds` on save**

In `_save()` (around line 89), after `entry.iconColor = _iconColor;` and before `appStore.otpVault.addEntry(entry);`, add:

```dart
    entry.workspaceIds.assignAll(_workspaceIds);
```

- [ ] **Step 3: Render the workspace section in the form**

The existing build is a `SingleChildScrollView > Center > ConstrainedBox > Column`. Find the `Column` `children:` list (around line 217). Locate the **Save button** (the `ElevatedButton.icon(onPressed: _save, ...)` block, around line 340). Insert the workspace section **immediately above** the Save button:

```dart
                  _buildWorkspaceSection(context),
                  const SizedBox(height: 16),
```

So the relevant tail looks like:

```dart
                  ),
                  const SizedBox(height: 32),

                  _buildWorkspaceSection(context),
                  const SizedBox(height: 16),

                  // Save button
                  ElevatedButton.icon(
                    onPressed: _save,
```

- [ ] **Step 4: Implement `_buildWorkspaceSection`**

Add a method to `_OtpEditScreenState` (after `_buildDropdown`):

```dart
  Widget _buildWorkspaceSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final workspaces = appStore.workspaceVault.workspaces;
    if (workspaces.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: Text(
            'Workspaces',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: colorScheme.primary.withAlpha(200),
            ),
          ),
        ),
        ...workspaces.map((w) {
          final isChecked = _workspaceIds.contains(w.id);
          return CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            title: Obx(() => Text(w.name.value)),
            value: isChecked,
            onChanged: (v) {
              setState(() {
                if (v == true) {
                  if (!_workspaceIds.contains(w.id)) _workspaceIds.add(w.id);
                } else {
                  _workspaceIds.remove(w.id);
                }
              });
            },
          );
        }),
      ],
    );
  }
```

Note: This builder reads `appStore.workspaceVault.workspaces` once (no `Obx` wrapping the outer column). If workspaces are created from another part of the UI mid-edit, the user must reopen the edit screen to see them — acceptable since editing an entry is a focused flow.

- [ ] **Step 5: Verify it analyzes**

Run: `flutter analyze lib/screens/otp_edit_screen.dart`
Expected: no new errors.

- [ ] **Step 6: Run all tests**

Run: `flutter test`
Expected: all PASS.

- [ ] **Step 7: Commit**

```bash
git add lib/screens/otp_edit_screen.dart
git commit -m "feat(workspaces): OtpEditScreen workspace checkboxes + auto-assign"
```

---

## Task 18: End-to-end smoke test (manual)

This task verifies the feature works as a whole. No code change.

- [ ] **Step 1: Build & run on the dev device**

Run: `flutter run`

- [ ] **Step 2: Walk through the golden path**

1. Unlock the vault.
2. From the home screen, tap the **folder** icon in the AppBar — confirm it opens `WorkspaceSelectionScreen` with only "All" listed (checkmark on it).
3. Tap the FAB. Type "Personal", tap **Create**. Confirm "Personal" appears in the list.
4. Tap "Personal" — confirm app returns to home, AppBar title shows "Personal", folder icon is filled, and the list is empty (`No entries in this workspace yet.`).
5. Tap the home FAB to create a new password. Open the **Workspaces** section at the bottom — confirm "Personal" is pre-checked. Save.
6. Confirm the new entry shows on the home list (since "Personal" is active).
7. Tap the folder icon → tap "All" — confirm the home title reverts and the entry is still listed.
8. Open `OtpListScreen` (2FA tokens screen via the bottom-nav security icon). Repeat the workspace selection / create flow there.
9. Open `WorkspaceSelectionScreen`. Long-press "Personal" → **Rename** → "Family". Save.
10. Confirm the rename is reflected on the entry edit screen's checkbox label.
11. Long-press "Family" → **Delete** → Confirm.
12. Confirm the entry edited in step 5 still exists on home (just untagged) and the workspace selection screen no longer lists "Family".

- [ ] **Step 3: Backup round-trip**

1. Settings → Export backup with a password. Note the file location.
2. Re-create a workspace, assign one entry to it.
3. Settings → Import backup. Confirm the imported workspaces and assignments come back correctly.

- [ ] **Step 4: Sync round-trip (only if a sync backend is configured)**

1. Create a workspace on Device A. Wait for auto-push.
2. On Device B, force a sync (menu → Sync Now). Confirm the workspace appears.
3. On Device B, delete the workspace. Force sync.
4. On Device A, force sync. Confirm the workspace is gone and any tagged entries no longer reference it.

- [ ] **Step 5: Commit if any incidental fixes were needed**

Only if Steps 1–4 surfaced issues that required code changes. Otherwise no commit.

---

## Self-Review (already performed)

- **Spec coverage:** Each numbered decision in the design doc maps to a task:
  - Decision 1 (name only) → Task 2 model.
  - Decision 2 (workspaces.enc + sync) → Task 8 + Task 11.
  - Decision 3 (selection persistence + guard) → Task 9 (`reconcileCurrentWorkspace`).
  - Decision 4 (alphabetical, "All" pinned) → Task 6 `_sort` + Task 13 row order.
  - Decision 5 (search scoped) → Task 14 / Task 15 entry filters.
  - Decision 6 (name uniqueness) → Task 6 validators.
  - Decision 7 (multi-workspace `contains`) → Task 14 / Task 15.
  - Decision 8 (empty state, unassigned only in All) → Task 14 / Task 15.
  - Decision 9 (no-prompt migration, optional backup section) → Tasks 4/5 default `[]` + Task 12 backup zip.
  - Decision 10 (tombstone wins) → Task 11 sync replay.
  - Decision 11 (gestures) → Task 13 long-press + `⋮`.
- **Placeholders:** none. Every step contains the exact code to write.
- **Type consistency:** `workspaceIds` (camelCase, plural) is used identically across `VaultEntry`, `OtpEntry`, `Workspace.fromJson`, sync engine, and UI. `currentWorkspaceId` (singular) is used identically in `AppStore`, screens, dialogs.

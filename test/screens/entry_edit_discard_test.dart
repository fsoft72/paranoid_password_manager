import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:paranoid_password_manager/components/tag_editor.dart';
import 'package:paranoid_password_manager/config/template_field_types.dart';
import 'package:paranoid_password_manager/controllers/entry_edit_controller.dart';
import 'package:paranoid_password_manager/models/vault_entry.dart';
import 'package:paranoid_password_manager/screens/entry_edit.dart';

/// An entry with one filled password field.
VaultEntry _entry() {
  final e = VaultEntry(title: 'Bank');
  final pw = e.addField('Password', FIELD_TYPE_PASSWORD);
  e.fields[pw]!.value = 'old-secret';
  return e;
}

/// Leaving the entry editor with unsaved changes asks "Discard changes?".
void main() {
  group('EntryEditController.isDirty', () {
    test('is false until the working copy changes', () {
      final c = EntryEditController(vaultEntry: _entry());
      expect(c.isDirty, isFalse);
      c.setValue('password', 'new-secret');
      expect(c.isDirty, isTrue);
      c.setValue('password', 'old-secret');
      expect(c.isDirty, isFalse);
    });

    test('markClean takes the current state as the saved one', () {
      final c = EntryEditController(vaultEntry: _entry());
      c.vaultEntry.workspaceIds.add('ws');
      expect(c.isDirty, isTrue);
      c.markClean();
      expect(c.isDirty, isFalse);
    });
  });

  group('EntryEditController tags', () {
    test('adds lower case tags, removes them and commits the pending one', () {
      final c = EntryEditController(vaultEntry: _entry());
      c.addTag('Work');
      expect(c.vaultEntry.tags, ['work']);
      expect(c.isDirty, isTrue);
      c.pendingTag = 'HOME';
      c.commitPendingTag();
      expect(c.vaultEntry.tags, ['work', 'home']);
      expect(c.pendingTag, isEmpty);
      c.removeTag('work');
      expect(c.vaultEntry.tags, ['home']);
    });

    test('suggestions match the lower cased query and skip selected tags', () {
      const all = ['bank', 'home', 'homelab'];
      expect(tagSuggestions(all, ['home'], ' HOM '), ['homelab']);
      expect(tagSuggestions(all, [], '  '), isEmpty);
    });
  });

  group('EntryEditScreen back', () {
    late VaultEntry original;

    /// Opens the editor over a home page and returns its state.
    Future<void> open(WidgetTester tester) async {
      original = _entry();
      await tester.pumpWidget(GetMaterialApp(home: const Scaffold(body: Text('home'))));
      Get.to(() => EntryEditScreen(vaultEntry: original));
      await tester.pumpAndSettle();
    }

    EntryEditController controllerOf(WidgetTester tester) =>
        (tester.widget(find.byType(GetBuilder<EntryEditController>)) as GetBuilder<EntryEditController>).init!;

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    testWidgets('no prompt when nothing changed', (tester) async {
      await open(tester);
      await back(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('Keep editing stays on the editor', (tester) async {
      await open(tester);
      controllerOf(tester).setValue('password', 'new-secret');
      await back(tester);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryEditScreen), findsOneWidget);
      expect(controllerOf(tester).vaultEntry.fields['password']!.value, 'new-secret');
    });

    testWidgets('Discard leaves and keeps the original entry', (tester) async {
      await open(tester);
      controllerOf(tester).setValue('password', 'new-secret');
      await back(tester);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryEditScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(original.fields['password']!.value, 'old-secret');
    });
  });
}

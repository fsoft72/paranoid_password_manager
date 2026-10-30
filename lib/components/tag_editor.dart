import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../config/app_colors.dart';
import '../controllers/entry_edit_controller.dart';
import '../models/vault_entry.dart';

// ignore_for_file: constant_identifier_names

/// Maximum number of suggestions shown under the tag input.
const MAX_TAG_SUGGESTIONS = 8;

/// Tags from [all] not yet in [selected] that contain [query]. An empty query
/// suggests nothing.
List<String> tagSuggestions(List<String> all, List<String> selected, String query) {
  final q = normalizeTag(query);
  if (q.isEmpty) return [];
  return all.where((t) => !selected.contains(t) && t.contains(q)).take(MAX_TAG_SUGGESTIONS).toList();
}

/// Tag editor of an entry: the current tags (each with a delete button) and an
/// input forced to lower case that suggests the tags in [allTags]. Submitting
/// adds the typed text, even when it is a new tag.
class TagEditor extends StatefulWidget {
  /// Controller holding the working copy of the entry.
  final EntryEditController controller;

  /// Every tag already in use in the vault.
  final List<String> allTags;

  /// Creates the editor.
  const TagEditor({super.key, required this.controller, required this.allTags});

  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Adds [tag] to the entry and empties the input.
  void _add(String tag) {
    widget.controller.addTag(tag);
    _text.clear();
    widget.controller.pendingTag = '';
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tags = widget.controller.vaultEntry.tags;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Obx(() => Wrap(
              spacing: 8,
              children: [
                for (final tag in tags)
                  Chip(
                    label: Text(tag),
                    onDeleted: () => widget.controller.removeTag(tag),
                  ),
              ],
            )),
        TextField(
          controller: _text,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            TextInputFormatter.withFunction(
              (_, value) => value.copyWith(text: value.text.toLowerCase()),
            ),
          ],
          decoration: const InputDecoration(
            hintText: 'Add tag...',
            filled: true,
            fillColor: AppColors.INPUT_FILL_BLUE,
          ),
          onChanged: (value) => setState(() => widget.controller.pendingTag = value),
          onSubmitted: _add,
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final tag in tagSuggestions(widget.allTags, tags.toList(), _text.text))
              ActionChip(label: Text(tag), onPressed: () => _add(tag)),
          ],
        ),
      ],
    );
  }
}

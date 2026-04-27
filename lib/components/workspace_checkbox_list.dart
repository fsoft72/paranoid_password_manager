import 'package:flutter/material.dart';

import '../models/workspace.dart';

/// Renders a list of [CheckboxListTile]s for assigning the current item
/// (entry or OTP token) to one or more workspaces.
///
/// Selection state is fully owned by the caller via [isChecked] and
/// [onChanged]; [header] is rendered above the list when [workspaces] is
/// not empty.
class WorkspaceCheckboxList extends StatelessWidget {
  final List<Workspace> workspaces;
  final bool Function(String id) isChecked;
  final void Function(String id, bool checked) onChanged;
  final Widget? header;

  const WorkspaceCheckboxList({
    super.key,
    required this.workspaces,
    required this.isChecked,
    required this.onChanged,
    this.header,
  });

  @override
  Widget build(BuildContext context) {
    if (workspaces.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null) header!,
        ...workspaces.map((w) {
          return CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            title: Text(w.name.value),
            value: isChecked(w.id),
            onChanged: (v) => onChanged(w.id, v ?? false),
          );
        }),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import '../icons.dart';

class IconDialog extends StatelessWidget {
  final String? currentIcon;
  final Function(String?) onIconSelected;

  const IconDialog({
    super.key,
    required this.currentIcon,
    required this.onIconSelected,
  });

  @override
  Widget build(BuildContext context) {
    final List<MapEntry<String, IconData>> icons = AppIcons.iconMap.entries.toList();

    return AlertDialog(
      title: const Text('Select Icon'),
      content: SizedBox(
        width: double.maxFinite,
        child: GridView.builder(
          shrinkWrap: true,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 6,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: icons.length,
          itemBuilder: (context, index) {
            final entry = icons[index];
            return InkWell(
              onTap: () {
                onIconSelected(entry.key);
                Navigator.pop(context);
              },
              child: Icon(
                entry.value,
                color: currentIcon == entry.key ? Theme.of(context).colorScheme.primary : null,
                size: 24,
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            onIconSelected(null);
            Navigator.pop(context);
          },
          child: const Text('Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  static Future<void> show({
    required BuildContext context,
    required String? currentIcon,
    required Function(String?) onIconSelected,
  }) async {
    await showDialog(
      context: context,
      builder: (BuildContext context) => IconDialog(
        currentIcon: currentIcon,
        onIconSelected: onIconSelected,
      ),
    );
  }
}

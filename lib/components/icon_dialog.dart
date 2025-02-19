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
    return AlertDialog(
      title: const Text('Select Icon'),
      content: SizedBox(
        width: double.maxFinite,
        height: 400, // Fixed height for scrollable content
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: AppIcons.iconCategories.length,
          itemBuilder: (context, categoryIndex) {
            String categoryName = AppIcons.iconCategories.keys.elementAt(categoryIndex);
            List<String> categoryIcons = AppIcons.iconCategories[categoryName]!;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Text(
                    categoryName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 6,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: categoryIcons.length,
                  itemBuilder: (context, index) {
                    final iconKey = categoryIcons[index];
                    final icon = AppIcons.iconMap[iconKey]!;
                    return InkWell(
                      onTap: () {
                        onIconSelected(iconKey);
                        Navigator.pop(context);
                      },
                      child: Icon(
                        icon,
                        color: currentIcon == iconKey ? Theme.of(context).colorScheme.primary : null,
                        size: 24,
                      ),
                    );
                  },
                ),
                const Divider(),
              ],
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

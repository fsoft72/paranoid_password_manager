import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import '../icons.dart';

class IconDialog extends StatefulWidget {
  final String? currentIcon;
  final Color? currentColor;
  final Function(String?, String?) onIconSelected;

  const IconDialog({
    super.key,
    required this.currentIcon,
    this.currentColor,
    required this.onIconSelected,
  });

  @override
  State<IconDialog> createState() => _IconDialogState();
}

class _IconDialogState extends State<IconDialog> {
  late Color pickerColor;
  bool _initialized = false;
  bool _showColorPicker = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      pickerColor = widget.currentColor ?? Theme.of(context).colorScheme.primary;
      _initialized = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = AppIcons.getIconCategories();

    return AlertDialog(
      title: const Text('Select Icon'),
      content: SizedBox(
        width: double.maxFinite,
        height: 500,
        child: Column(
          children: [
            if (widget.currentIcon != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Text('Icon Color',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              )),
                          const Spacer(),
                          IconButton(
                            icon: Icon(_showColorPicker ? Icons.expand_less : Icons.expand_more),
                            onPressed: () {
                              setState(() {
                                _showColorPicker = !_showColorPicker;
                              });
                            },
                          ),
                        ],
                      ),
                      if (_showColorPicker) ...[
                        const SizedBox(height: 16),
                        BlockPicker(
                          pickerColor: pickerColor,
                          onColorChanged: (Color color) {
                            setState(() => pickerColor = color);
                          },
                          availableColors: const [
                            Colors.red,
                            Colors.pink,
                            Colors.purple,
                            Colors.deepPurple,
                            Colors.indigo,
                            Colors.blue,
                            Colors.lightBlue,
                            Colors.cyan,
                            Colors.teal,
                            Colors.green,
                            Colors.lightGreen,
                            Colors.lime,
                            Colors.yellow,
                            Colors.amber,
                            Colors.orange,
                            Colors.deepOrange,
                            Colors.brown,
                            Colors.grey,
                            Colors.blueGrey,
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: categories.length,
                itemBuilder: (context, categoryIndex) {
                  String categoryName = categories.keys.elementAt(categoryIndex);
                  List<String> categoryIcons = categories[categoryName]!;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 8.0),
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
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 16,
                          childAspectRatio: 1,
                        ),
                        itemCount: categoryIcons.length,
                        itemBuilder: (context, index) {
                          final iconKey = categoryIcons[index];
                          final iconInfo = AppIcons.iconMap[iconKey]!;
                          final isSelected = widget.currentIcon == iconKey;

                          return Material(
                            color: isSelected
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Theme.of(context).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                final colorHex = pickerColor.toARGB32().toRadixString(16).substring(2);
                                widget.onIconSelected(iconKey, colorHex);
                                Navigator.pop(context);
                              },
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                child: Icon(
                                  iconInfo.icon,
                                  color: isSelected ? pickerColor : Theme.of(context).colorScheme.onSurfaceVariant,
                                  size: 32,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            widget.onIconSelected(null, null);
            Navigator.pop(context);
          },
          child: const Text('Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (widget.currentIcon != null)
          TextButton(
            onPressed: () {
              final colorHex = pickerColor.toARGB32().toRadixString(16).substring(2);
              widget.onIconSelected(widget.currentIcon, colorHex);
              Navigator.pop(context);
            },
            child: const Text('Confirm Color'),
          ),
      ],
    );
  }
}

Future<void> showIconDialog({
  required BuildContext context,
  required String? currentIcon,
  Color? currentColor,
  required Function(String?, String?) onIconSelected,
}) async {
  await showDialog(
    context: context,
    builder: (BuildContext context) => IconDialog(
      currentIcon: currentIcon,
      currentColor: currentColor,
      onIconSelected: onIconSelected,
    ),
  );
}

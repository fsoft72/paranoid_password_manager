import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/app_colors.dart';

/// Reusable search bar used by the password vault and OTP list screens.
class VaultSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final RxString query;
  final String hintText;

  const VaultSearchBar({
    super.key,
    required this.controller,
    required this.query,
    required this.hintText,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      constraints: const BoxConstraints(maxWidth: 600),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: colorScheme.primary.withAlpha(20),
              blurRadius: 12,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Obx(() => TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: TextStyle(color: Colors.grey[600], fontSize: 15),
                prefixIcon: Icon(Icons.search, color: colorScheme.primary.withAlpha(180)),
                suffixIcon: query.value.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 20, color: Colors.grey[500]),
                        onPressed: () {
                          controller.clear();
                          query.value = '';
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppColors.INPUT_FILL_BLUE,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colorScheme.primary.withAlpha(100), width: 1.5),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            )),
      ),
    );
  }
}

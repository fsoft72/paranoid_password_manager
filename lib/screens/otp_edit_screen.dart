import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../components/icon_dialog.dart';
import '../config/app_colors.dart';
import '../config/store.dart';
import '../icons.dart';
import '../otp/otp_entry.dart';
import '../otp/otp_parser.dart';
import '../otp/totp.dart';
import '../utils/color_utils.dart';
import '../utils/snackbar_helper.dart';

/// Create / edit screen for a single OTP token.
///
/// When [entry] is null, creates a new token. Otherwise edits the existing one.
/// Shows a live TOTP preview card at the top when a valid secret is entered.
class OtpEditScreen extends StatefulWidget {
  final OtpEntry? entry;

  const OtpEditScreen({super.key, this.entry});

  @override
  State<OtpEditScreen> createState() => _OtpEditScreenState();
}

class _OtpEditScreenState extends State<OtpEditScreen> {
  late TextEditingController _serviceNameCtrl;
  late TextEditingController _usernameCtrl;
  late TextEditingController _secretCtrl;
  late OtpAlgorithm _algorithm;
  late int _digits;
  late int _period;
  String? _icon;
  String? _iconColor;
  late List<String> _workspaceIds;
  bool _secretVisible = false;
  Timer? _timer;

  bool get _isEditing => widget.entry != null;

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

    // Tick every second so the live preview countdown updates in real time.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _serviceNameCtrl.dispose();
    _usernameCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  /// Attempts to parse the secret field as an otpauth:// URI and fill fields.
  void _tryParseUri() {
    final text = _secretCtrl.text.trim();
    if (!text.startsWith('otpauth://')) return;

    final parsed = parseOtpAuthUri(text);
    if (parsed == null) return;

    setState(() {
      if (_serviceNameCtrl.text.isEmpty) _serviceNameCtrl.text = parsed.serviceName;
      if (_usernameCtrl.text.isEmpty) _usernameCtrl.text = parsed.username;
      _secretCtrl.text = parsed.secret;
      _algorithm = parsed.algorithm;
      _digits = parsed.digits;
      _period = parsed.period;
    });
  }

  void _save() {
    final serviceName = _serviceNameCtrl.text.trim();
    final secret = _secretCtrl.text.trim().replaceAll(' ', '').toUpperCase();

    if (serviceName.isEmpty) {
      _showError('Service name is required');
      return;
    }
    if (secret.isEmpty) {
      _showError('Secret is required');
      return;
    }

    final entry = widget.entry ?? OtpEntry(serviceName: serviceName, secret: secret);
    entry.serviceName = serviceName;
    entry.username = _usernameCtrl.text.trim();
    entry.secret = secret;
    entry.algorithm = _algorithm;
    entry.digits = _digits;
    entry.period = _period;
    entry.icon = _icon;
    entry.iconColor = _iconColor;
    entry.workspaceIds.assignAll(_workspaceIds);

    appStore.otpVault.addEntry(entry);
    Get.back();
  }

  void _showError(String message) {
    showSafeSnackbar(
      title: 'Error',
      message: message,
      backgroundColor: Colors.red.withAlpha(200),
    );
  }

  /// Reusable preview entry to avoid UUID allocation on every timer tick.
  late final OtpEntry _previewEntry = OtpEntry(serviceName: 'Preview', secret: '');

  Widget _previewCard() {
    final secret = _secretCtrl.text.trim().replaceAll(' ', '').toUpperCase();
    if (secret.isEmpty) return const SizedBox.shrink();

    try {
      _previewEntry.serviceName = _serviceNameCtrl.text.trim().isEmpty ? 'Preview' : _serviceNameCtrl.text.trim();
      _previewEntry.secret = secret;
      _previewEntry.algorithm = _algorithm;
      _previewEntry.digits = _digits;
      _previewEntry.period = _period;
      final code = generateTotp(_previewEntry);
      final remaining = secondsRemaining(_period);

      return Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.FIELD_ROW_BG,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.FIELD_ROW_BORDER),
        ),
        child: Column(
          children: [
            Text(
              'Live Preview',
              style: TextStyle(fontSize: 12, color: Colors.grey[500]),
            ),
            const SizedBox(height: 8),
            Text(
              code,
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
                letterSpacing: 4,
                color: remaining <= 5 ? Colors.red : Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${remaining}s remaining',
              style: TextStyle(fontSize: 12, color: Colors.grey[500]),
            ),
          ],
        ),
      );
    } catch (_) {
      return Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.red.withAlpha(30),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text(
          'Invalid secret — check the base32 value',
          style: TextStyle(color: Colors.red),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.DEEP_DARK,
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Token' : 'Add Token'),
        backgroundColor: AppColors.NAVY_DARK,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _previewCard(),

                  // Icon selector
                  Center(
                    child: GestureDetector(
                      onTap: () {
                        showIconDialog(
                          context: context,
                          currentIcon: _icon,
                          currentColor: colorFromHex(_iconColor),
                          onIconSelected: (iconKey, colorHex) {
                            setState(() {
                              _icon = iconKey;
                              _iconColor = colorHex;
                            });
                          },
                        );
                      },
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: colorFromHex(_iconColor) ?? colorScheme.primary.withAlpha(60),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Center(
                          child: _icon != null && _icon!.isNotEmpty
                              ? AppIcons.getColoredIcon(_icon, 'FFFFFF', 32)
                              : const Icon(Icons.security, size: 32, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Service name
                  _buildTextField(
                    controller: _serviceNameCtrl,
                    label: 'Service Name',
                    hint: 'e.g. Google, GitHub',
                  ),
                  const SizedBox(height: 16),

                  // Username
                  _buildTextField(
                    controller: _usernameCtrl,
                    label: 'Username / Account',
                    hint: 'e.g. user@example.com',
                  ),
                  const SizedBox(height: 16),

                  // Secret
                  TextField(
                    controller: _secretCtrl,
                    obscureText: !_secretVisible,
                    onChanged: (_) {
                      _tryParseUri();
                      setState(() {});
                    },
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      labelText: 'Secret (base32 or otpauth:// URI)',
                      labelStyle: TextStyle(color: colorScheme.primary.withAlpha(200)),
                      hintText: 'JBSWY3DPEHPK3PXP',
                      filled: true,
                      fillColor: AppColors.INPUT_FILL,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(_secretVisible ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _secretVisible = !_secretVisible),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Algorithm / Digits / Period row
                  Row(
                    children: [
                      // Algorithm
                      Expanded(
                        child: _buildDropdown<OtpAlgorithm>(
                          label: 'Algorithm',
                          value: _algorithm,
                          items: OtpAlgorithm.values,
                          labelFn: (a) => a.toJsonString(),
                          onChanged: (v) => setState(() => _algorithm = v!),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Digits
                      Expanded(
                        child: _buildDropdown<int>(
                          label: 'Digits',
                          value: _digits,
                          items: const [6, 7, 8],
                          labelFn: (d) => d.toString(),
                          onChanged: (v) => setState(() => _digits = v!),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Period
                      Expanded(
                        child: _buildDropdown<int>(
                          label: 'Period',
                          value: _period,
                          items: const [15, 30, 60, 90],
                          labelFn: (p) => '${p}s',
                          onChanged: (v) => setState(() => _period = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),

                  _buildWorkspaceSection(context),
                  const SizedBox(height: 16),

                  // Save button
                  ElevatedButton.icon(
                    onPressed: _save,
                    icon: Icon(_isEditing ? Icons.save : Icons.add),
                    label: Text(_isEditing ? 'Save' : 'Add Token'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: colorScheme.primary.withAlpha(200)),
        hintText: hint,
        filled: true,
        fillColor: AppColors.INPUT_FILL,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildDropdown<T>({
    required String label,
    required T value,
    required List<T> items,
    required String Function(T) labelFn,
    required ValueChanged<T?> onChanged,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: colorScheme.primary.withAlpha(200))),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.INPUT_FILL,
            borderRadius: BorderRadius.circular(12),
          ),
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            dropdownColor: AppColors.NAVY_DARK,
            items: items.map((item) {
              return DropdownMenuItem(value: item, child: Text(labelFn(item)));
            }).toList(),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  /// Renders the "Workspaces" section for OTP entries.
  ///
  /// One CheckboxListTile per existing workspace; toggling adds/removes the
  /// workspace ID on the in-progress edit. Hidden when no workspaces exist.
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
}

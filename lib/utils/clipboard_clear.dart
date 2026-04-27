import 'dart:async';

import 'package:flutter/services.dart';

/// Default seconds before the clipboard is wiped after copying a sensitive
/// value.
const int CLIPBOARD_CLEAR_SECONDS = 30;

Timer? _clearTimer;

/// Copies [value] to the clipboard. When [sensitive] is true, schedules a
/// cancellable timer that wipes the clipboard after [seconds]. Subsequent
/// sensitive copies cancel any pending wipe so only the most-recent
/// countdown applies.
Future<void> copyToClipboard(
  String value, {
  bool sensitive = false,
  int seconds = CLIPBOARD_CLEAR_SECONDS,
}) async {
  await Clipboard.setData(ClipboardData(text: value));

  if (!sensitive) return;

  _clearTimer?.cancel();
  _clearTimer = Timer(Duration(seconds: seconds), () {
    Clipboard.setData(const ClipboardData(text: ''));
    _clearTimer = null;
  });
}

/// Cancels any pending clipboard wipe without altering the clipboard.
void cancelClipboardClear() {
  _clearTimer?.cancel();
  _clearTimer = null;
}

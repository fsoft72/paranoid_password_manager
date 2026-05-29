# Global Sync Activity Indicator - Design

Date: 2026-05-29
Status: Approved

## Goal

1. Ensure sync runs at app startup when Google Drive sync is configured.
2. Show lightweight, non-blocking visual feedback that a sync is in progress,
   visible on every screen of the app.

The earlier idea of a blocking modal with a cancel button was dropped: sync
stays a background, non-blocking operation. The only addition is a small,
unobtrusive on-screen indicator.

## Requirement 1: startup sync (already satisfied)

No code change is required. The flow already exists:

- `AppStore.init()` loads sync settings and calls `_initSyncBackend()`, which
  constructs and registers the `GoogleDriveBackend` when sync is enabled.
- After the master password is validated, `LoadingScreen.fetchData()`
  (`lib/screens/loading_screen.dart:83`) calls `appStore.syncScheduler.start()`.
- `SyncScheduler.start()` returns early if `syncEnabled` is false; otherwise it
  runs an immediate check + sync (`_runSync()`) and starts the periodic poll.

Action: verify this fires on a real launch with Google Drive configured. No
implementation change planned unless verification shows it does not run.

## Requirement 2: global in-progress indicator

### Form factor

A small floating "pill" in the top-right corner: a compact spinner with a short
`Sync` label. It is purely informational - non-interactive - and does not block
or dim the UI.

### Visibility

Shown only while a sync is actively in progress, defined as
`appStore.syncStatus.value` being either:

- `SyncStatus.checking`
- `SyncStatus.syncing`

Hidden for all other states (`idle`, `pendingPush`, `synced`, `error`,
`offline`). Transient success/error/offline feedback is intentionally NOT shown
by this indicator - that remains the job of the existing `SyncStatusBanner`.

A short fade transition (AnimatedSwitcher / AnimatedOpacity) avoids flicker on
fast checks.

### Component

New widget: `lib/components/sync_activity_indicator.dart`

- `SyncActivityIndicator` - `StatelessWidget`.
- `build()` wraps an `Obx` reading `appStore.syncStatus`.
- Returns the pill when the status is `checking`/`syncing`, otherwise an
  empty/transparent placeholder (so the AnimatedSwitcher can fade it out).
- Styling consistent with the existing design system (`AppColors`,
  blue accent matching the current "Syncing..." banner). Small `CircularProgressIndicator`
  (strokeWidth 2) plus the label inside a rounded, semi-transparent container.

### Global mounting

Mounted once in `lib/main.dart` via the `GetMaterialApp` `builder:` callback so
it overlays every route without editing individual screens:

```dart
builder: (context, child) {
  return Stack(
    children: [
      child ?? const SizedBox.shrink(),
      const Positioned(
        top: 0, right: 0,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(8),
            child: SyncActivityIndicator(),
          ),
        ),
      ),
    ],
  );
}
```

`SafeArea` keeps the pill clear of the system status bar / notch. The indicator
sits above page content but is small and non-interactive. To guarantee it never
intercepts touches (even the pill area itself), the overlay is wrapped in an
`IgnorePointer`, so all pointer events reach the underlying screen.

### Existing SyncStatusBanner (unchanged)

The inline `SyncStatusBanner` usages in `home.dart` and `otp_list_screen.dart`
are kept as-is. They continue to surface `synced` / `error` / `offline`
feedback, which the corner spinner deliberately does not. During an active sync
those two screens will briefly show both the banner and the corner pill; this
minor overlap is accepted in exchange for keeping the richer error feedback.

## Out of scope

- Blocking modal / cancel button (explicitly dropped).
- Any change to sync scheduling, merge logic, or cancellation semantics.
- Changing which states the existing banner shows.

## Testing / verification

- Static: `flutter analyze` clean.
- Manual: with Google Drive sync configured, launch the app and confirm:
  1. Sync runs at startup (observe `syncStatus` transitions / banner / logs).
  2. The corner spinner appears during `checking`/`syncing` on multiple screens
     (home, config, entry view, OTP list, etc.) and disappears afterward.
  3. The spinner does not appear when sync is disabled.

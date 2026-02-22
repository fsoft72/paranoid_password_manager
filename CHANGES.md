# Changes

## 2026-02-22 - Settings Screen Tabbed Layout

### Updated
- **Tabbed Configuration Screen**: Restructured the Settings/Configuration screen with three tabs:
  - **Security**: Biometric enable, inactivity timeout, and master password change
  - **Sync**: New Google Drive and FTP server sync settings (UI scaffolding)
  - **Misc**: Save vault as JSON toggle (moved from main settings view)
- Added `ConfigurationController` fields for sync settings (Google Drive path, FTP host/port/user/password/path)
- Sync features show placeholder "not yet implemented" snackbar on Sync Now buttons

## 2025-12-05 - Search Filter Persistence and UX Improvements

### Fixed
- **Search filter persistence**: Search text now persists when navigating back from editing an item
  - Moved `searchQuery` from HomeScreen instance variable to AppStore global state
  - Updated TextField to use TextEditingController that syncs with AppStore
  - Search filter is now preserved across navigation throughout the app session

### Added
- **Clear search button**: Added X icon button in search field to quickly clear the search text
  - Button appears only when search field has text
  - Icon positioned on the right side (suffixIcon) of the search field
  - Clears both the TextField controller and the global search state

## 2025-12-05 - Icon Color Parsing Fix

### Fixed
- **Icon color parsing error**: Fixed `FormatException` when parsing icon colors
  - Updated `entry_edit_controller.dart` to handle '#' prefix in hex colors
  - Updated `home.dart` to properly parse hex colors with radix 16
  - Updated `entry_view.dart` to use consistent color parsing
  - All color parsing now uses `replaceFirst('#', '')` and `radix: 16`
  - Fixed icon color in home list: changed from '#FFFFFF' to 'FFFFFF' for AppIcons.getColoredIcon()

## 2025-12-05 - Home Screen Layout Redesign

### Updated
- **Bottom Navigation Bar**: Redesigned with modern Material Design 3 layout
  - Added `CircularNotchedRectangle` shape for FAB integration
  - Updated icon set to match reference design (key, grid_view, search, settings)
  - Changed color scheme to use theme-aware colors instead of hardcoded grey
  - Added tooltips for better accessibility

- **Floating Action Button**: Made more prominent
  - Positioned at center-docked location (centerDocked)
  - Increased icon size to 32 for better visibility
  - Elevated with shadow for better depth perception
  - Integrated with bottom bar notch for seamless design

- **Password List Layout**: Completely redesigned for better organization
  - Added alphabetical section headers (A, B, C, etc.)
  - Implemented grouped entries by first letter
  - Removed card borders and elevation for cleaner look
  - Simplified list item design with direct ListTile
  - Increased icon size to 56x56 for better visibility
  - Icon background color now uses entry's iconColor
  - Icons displayed in white color for consistency
  - Subtitle now shows first field value instead of field count
  - Reduced vertical padding for more compact layout

### Visual Improvements
- Bottom bar now respects dark mode theme colors
- Icons have proper alpha blending for inactive states
- Larger touch targets (28px icons) for better usability
- Space allocation for FAB in bottom navigation layout
- Section headers with primary color for visual hierarchy
- More compact and organized password list
- Better use of screen space with grouped layout

# UI Style Template - Paranoid Password Manager

This document defines the visual design system extracted from the **master_password_screen** and **home** screens. All new and existing screens should follow these guidelines for a cohesive dark-blue aesthetic.

All colors are centralized in **`lib/config/app_colors.dart`**. Always use `AppColors.*` constants instead of hardcoded hex values.

---

## Color Palette

### Background Colors

| Constant              | Hex         | Usage                                        |
|-----------------------|-------------|----------------------------------------------|
| `AppColors.DEEP_DARK` | `#161620`   | Scaffold background, form panels, content bg |
| `AppColors.NAVY_DARK` | `#0D1030`   | AppBar background, gradient top              |
| `AppColors.NAVY_DEEP` | `#0A0E2A`   | Gradient endpoint (desktop branding panel)   |
| `AppColors.NAVY_BLUE` | `#1A1A4E`   | Gradient midpoint (lerped 15% with primary)  |
| `AppColors.NAVY_BOTTOM` | `#12122E` | Bottom bar gradient top                      |

### Input / Surface Colors

| Constant                  | Hex         | Usage                                    |
|---------------------------|-------------|------------------------------------------|
| `AppColors.INPUT_FILL`     | `#252530`   | Password fields, form text inputs        |
| `AppColors.INPUT_FILL_BLUE`| `#1A1A3E`   | Search bars, lighter input fields        |
| `AppColors.FIELD_ROW_BG`  | `#1C1C30`   | Field row backgrounds (entry view)       |
| `AppColors.FIELD_ROW_BORDER`| `#2A2A45` | Field row borders (entry view)           |

### Theme Colors (from `ColorScheme.dark`)

| Constant            | Value                            | Hex / ARGB          |
|---------------------|----------------------------------|---------------------|
| `AppColors.PRIMARY` | `Color.fromARGB(255, 62, 106, 230)` | `#3E6AE6`       |
| `AppColors.SECONDARY`| `Color.fromARGB(255, 109, 133, 211)` | `#6D85D3`     |
| `AppColors.TERTIARY` | `Color.fromARGB(255, 219, 205, 8)` | `#DBCD08`       |
| `AppColors.SURFACE` | `Color(0xFF1C1B1F)`              | `#1C1B1F`           |
| `AppColors.ERROR`   | `Color(0xFFCF6679)`              | `#CF6679`           |
| onPrimary           | `Colors.white`                   | `#FFFFFF`           |
| onSurface           | `Colors.white`                   | `#FFFFFF`           |

### Grey Scale (for text)

| Usage               | Value             |
|----------------------|-------------------|
| Hint text            | `Colors.grey[600]` |
| Subtitle text        | `Colors.grey[500]` |
| Muted/version text   | `Colors.grey[700]` |

---

## Gradients

### Body Background (top to bottom)

Used for screens with a list body (e.g. home screen). The gradient fades the AppBar's navy color into the deep dark background.

```dart
gradient: LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [
    Color(0xFF0D1030),   // Navy Dark
    Color(0xFF161620),   // Deep Dark
  ],
  stops: [0.0, 0.3],
)
```

### Bottom Bar (top to bottom)

```dart
gradient: LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [
    Color(0xFF12122E),
    Color(0xFF0D1030),
  ],
)
```

### Branding Panel (desktop, top-left to bottom-right)

```dart
gradient: LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color(0xFF0D1030),
    Color.lerp(Color(0xFF1A1A4E), colorScheme.primary, 0.15)!,
    Color(0xFF0A0E2A),
  ],
  stops: [0.0, 0.5, 1.0],
)
```

### Branding Hero (mobile, top to bottom)

```dart
gradient: LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [
    Color(0xFF0D1030),
    Color.lerp(Color(0xFF1A1A4E), colorScheme.primary, 0.15)!,
    Color(0xFF161620),
  ],
  stops: [0.0, 0.6, 1.0],
)
```

### Destructive Swipe (left to right)

Used for swipe-to-delete backgrounds. Fades from transparent to red.

```dart
gradient: LinearGradient(
  colors: [Colors.red.withAlpha(0), Colors.red.withAlpha(200)],
)
```

---

## Scaffold

```dart
Scaffold(
  backgroundColor: const Color(0xFF161620),
  // ...
)
```

Always set `backgroundColor` explicitly. Do not rely on the theme's default surface color.

---

## AppBar

```dart
AppBar(
  backgroundColor: const Color(0xFF0D1030),
  elevation: 0,
  surfaceTintColor: Colors.transparent,
  centerTitle: true,
)
```

- Background: Navy Dark (`#0D1030`)
- No elevation, no surface tint
- Centered title

---

## Text Fields / Inputs

### Standard Input (password fields, form fields)

```dart
Container(
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(16),
    boxShadow: [
      BoxShadow(
        color: colorScheme.primary.withAlpha(25),
        blurRadius: 20,
        offset: const Offset(0, 4),
      ),
    ],
  ),
  child: TextField(
    decoration: InputDecoration(
      hintText: 'Field label',
      prefixIcon: Icon(Icons.lock_outline, color: colorScheme.primary),
      filled: true,
      fillColor: const Color(0xFF252530),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colorScheme.primary, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
  ),
)
```

### Search Bar Input

```dart
Container(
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
  child: TextField(
    decoration: InputDecoration(
      hintText: 'Search...',
      hintStyle: TextStyle(color: Colors.grey[600], fontSize: 15),
      prefixIcon: Icon(Icons.search, color: colorScheme.primary.withAlpha(180)),
      filled: true,
      fillColor: const Color(0xFF1A1A3E),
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
  ),
)
```

### Key Differences

| Property       | Standard Input | Search Bar Input |
|----------------|----------------|------------------|
| Fill color     | `#252530`      | `#1A1A3E`        |
| Shadow alpha   | 25             | 20               |
| Shadow blur    | 20             | 12               |
| Focus border   | primary, 2px   | primary alpha 100, 1.5px |
| Prefix icon    | primary full   | primary alpha 180 |
| Content padding| 20h, 18v       | 16h, 14v         |

---

## Buttons

### Primary Action Button (full width)

```dart
SizedBox(
  width: double.infinity,
  height: 52,
  child: ElevatedButton(
    style: ElevatedButton.styleFrom(
      backgroundColor: colorScheme.primary,
      foregroundColor: colorScheme.onPrimary,
      elevation: 6,
      shadowColor: colorScheme.primary.withAlpha(100),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.lock_open_rounded, size: 20),
        SizedBox(width: 10),
        Text('Button Label', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ],
    ),
  ),
)
```

### Circular Icon Button (e.g. biometric)

```dart
Container(
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    boxShadow: [
      BoxShadow(
        color: colorScheme.primary.withAlpha(77),
        blurRadius: 16,
        spreadRadius: 2,
      ),
    ],
  ),
  child: ElevatedButton(
    style: ElevatedButton.styleFrom(
      shape: const CircleBorder(),
      padding: const EdgeInsets.all(18),
      backgroundColor: colorScheme.primary,
    ),
    child: Icon(Icons.fingerprint, size: 36, color: Colors.white),
  ),
)
```

### FAB (Floating Action Button)

Always wrapped in a Container for the glow shadow.

```dart
Container(
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    boxShadow: [
      BoxShadow(
        color: colorScheme.primary.withAlpha(80),
        blurRadius: 16,
        spreadRadius: 2,
      ),
    ],
  ),
  child: FloatingActionButton(
    elevation: 6,
    backgroundColor: colorScheme.primary,
    child: const Icon(Icons.add, size: 32, color: Colors.white),
  ),
)
```

---

## Bottom Bar

The bottom bar uses a gradient Container wrapping a transparent `BottomAppBar`.

```dart
Container(
  decoration: BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF12122E), Color(0xFF0D1030)],
    ),
    border: Border(
      top: BorderSide(
        color: colorScheme.primary.withAlpha(40),
        width: 1,
      ),
    ),
  ),
  child: BottomAppBar(
    color: Colors.transparent,
    elevation: 0,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        IconButton(
          icon: Icon(
            Icons.grid_view_rounded,
            color: colorScheme.primary.withAlpha(150),
            size: 26,
          ),
        ),
        // ...more buttons
      ],
    ),
  ),
)
```

- Icon tint: `colorScheme.primary.withAlpha(150)`
- Icon size: **26**
- Use `_rounded` icon variants where available
- Top border: `colorScheme.primary.withAlpha(40)`, 1px

---

## Section Headers (list dividers)

```dart
Container(
  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
  decoration: BoxDecoration(
    color: colorScheme.primary.withAlpha(15),
    border: Border(
      bottom: BorderSide(
        color: colorScheme.primary.withAlpha(25),
        width: 0.5,
      ),
    ),
  ),
  child: Text(
    'A',
    style: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.bold,
      color: colorScheme.primary.withAlpha(200),
      letterSpacing: 1,
    ),
  ),
)
```

---

## List Item Icons (leading avatars)

```dart
Container(
  width: 48,
  height: 48,
  decoration: BoxDecoration(
    color: customColor ?? colorScheme.primary.withAlpha(60),
    borderRadius: BorderRadius.circular(12),
    boxShadow: [
      BoxShadow(
        color: (customColor ?? colorScheme.primary).withAlpha(30),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ],
  ),
  child: Center(
    child: Icon(Icons.lock, size: 28, color: Colors.white),
  ),
)
```

- Size: 48x48
- Border radius: **12** (rounded square)
- Default background: `primary.withAlpha(60)`
- Shadow: matching color at alpha 30, blur 8, offset (0,2)

---

## Dividers and Borders

| Context            | Color                                | Width |
|--------------------|--------------------------------------|-------|
| Bottom bar top     | `colorScheme.primary.withAlpha(40)`  | 1px   |
| Section header     | `colorScheme.primary.withAlpha(25)`  | 0.5px |
| Desktop panel      | `colorScheme.primary.withAlpha(40)`  | 1px   |
| Tagline pill       | `colorScheme.primary.withAlpha(50-60)` | 1px |

---

## Typography

### Headings

| Context         | Size | Weight | Spacing | Color            |
|-----------------|------|--------|---------|------------------|
| App title (lg)  | 36   | w800   | 2       | `onSurface`      |
| App title (sm)  | 26   | w800   | 2       | `onSurface`      |
| Page title      | 28   | w700   | 0.5     | `onSurface`      |
| Section title   | 18   | w600   | -       | `onSurface`      |

### Body

| Context         | Size | Weight | Spacing | Color                  |
|-----------------|------|--------|---------|------------------------|
| Subtitle (lg)   | 18   | w300   | 4       | `primary.withAlpha(200)` |
| Subtitle (sm)   | 14   | w300   | 3       | `primary.withAlpha(200)` |
| Description     | 14   | normal | -       | `Colors.grey[500]`     |
| Small desc      | 13   | normal | -       | `Colors.grey[600]`     |
| List item title | 16   | w500   | -       | `onSurface` (default)  |
| Section letter  | 14   | bold   | 1       | `primary.withAlpha(200)` |

### Labels & Meta

| Context         | Size | Weight | Spacing | Color              |
|-----------------|------|--------|---------|---------------------|
| Tagline         | 11-13| normal | 1.2-1.5 | `Colors.grey[500]` |
| Version         | 11   | normal | -       | `Colors.grey[700]` |
| Button label    | 16   | w600   | -       | `onPrimary`         |
| Small label     | 13   | normal | -       | `Colors.grey[500]` |

---

## Shadows & Glows

### Input Shadow (subtle)

```dart
BoxShadow(
  color: colorScheme.primary.withAlpha(20-25),
  blurRadius: 12-20,
  offset: Offset(0, 2-4),
)
```

### Button Glow (prominent)

```dart
BoxShadow(
  color: colorScheme.primary.withAlpha(77-100),
  blurRadius: 16,
  spreadRadius: 2,
)
```

### Icon Avatar Shadow (subtle)

```dart
BoxShadow(
  color: matchingColor.withAlpha(30),
  blurRadius: 8,
  offset: Offset(0, 2),
)
```

### Pulsing Glow (animated, branding only)

```dart
BoxShadow(
  color: colorScheme.primary.withAlpha((60 * pulseValue).round()),
  blurRadius: 40 * pulseValue,
  spreadRadius: 8 * pulseValue,
)
```

---

## Border Radii

| Element            | Radius |
|--------------------|--------|
| Input fields       | 16     |
| Search bars        | 16     |
| Primary buttons    | 16     |
| Pills / tags       | 16-20  |
| List item icons    | 12     |
| Cards              | 16     |
| Generic rounded    | 28     |

---

## Spacing Conventions

| Context                      | Value     |
|------------------------------|-----------|
| Horizontal screen padding    | 16-28px   |
| Section vertical gap         | 24-32px   |
| Between title and subtitle   | 6-8px     |
| Between form fields          | 24px      |
| List item vertical padding   | 4px       |
| List item horizontal padding | 16px      |
| Section header padding       | 16h, 8v   |
| Content max width            | 400-600px |

---

## Animations (branding screens only)

### Shield Pulse

- Duration: 2400ms, repeat reverse
- Opacity: 0.6 to 1.0
- Curve: `Curves.easeInOut`
- Affects: border alpha, shadow blur/spread, icon alpha

### Fade In

- Duration: 900ms, forward once
- Curve: `Curves.easeOut`
- Applies to: form panels on initial load

### Particles

- Duration: 20 seconds, repeat
- Count: 25 (mobile), 40 (desktop)
- Particle radius: 1.0 - 2.5
- Alpha range: 30 - 180
- Motion: orbital (sin/cos) with random speed 0.3-1.0

---

## Checklist for New Screens

1. Set `Scaffold.backgroundColor` to `Color(0xFF161620)`
2. Set `AppBar.backgroundColor` to `Color(0xFF0D1030)` with `elevation: 0` and `surfaceTintColor: Colors.transparent`
3. Wrap the body in a `Container` with the body gradient (navy to deep dark, stops `[0.0, 0.3]`)
4. Use `Color(0xFF252530)` for input fill colors (or `#1A1A3E` for search-style inputs)
5. Add `primary.withAlpha(20-25)` box shadows to input containers
6. Use `colorScheme.primary` with alpha for borders, not solid colors
7. Use `borderRadius: 16` for inputs and buttons, `12` for icon avatars
8. Wrap FABs and prominent buttons in a Container with a primary glow shadow
9. Use the bottom bar gradient pattern if the screen has bottom navigation
10. Prefer `_rounded` icon variants (e.g. `Icons.settings_rounded`)
11. Never use default `surfaceContainerHighest` or `surfaceContainerLow` for backgrounds -- use the palette above

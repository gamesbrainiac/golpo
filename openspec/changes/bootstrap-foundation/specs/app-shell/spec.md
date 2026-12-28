# Spec Delta

## Purpose

Defines how Golpo launches, how users move between its primary areas, and the visual and accessibility baseline every later screen inherits.

## ADDED Requirements

### Requirement: Launch to the library
The app SHALL open on the Library tab on both iOS and Android and SHALL be interactive within 2 seconds of a cold start on the reference device (the owner's Android phone).

#### Scenario: First launch
- **WHEN** the user opens the app for the first time
- **THEN** the Library tab is shown with its empty state

#### Scenario: Cold start budget
- **WHEN** the app is cold started in profile mode on the reference device, the owner's Android phone
- **THEN** the first interactive frame is rendered in under 2 seconds

### Requirement: Primary navigation
The app SHALL provide a bottom navigation bar with exactly four destinations in this order: Library, Search, Downloads, Settings. The selected destination SHALL be visually distinct by more than colour alone.

#### Scenario: Switching tabs
- **WHEN** the user taps the Search destination
- **THEN** the Search screen is shown and the Search destination is marked selected

#### Scenario: Tab state is kept
- **WHEN** the user scrolls the Library list, switches to Settings and returns to Library
- **THEN** the Library list is at the same scroll position

#### Scenario: Android back from a non-default tab
- **WHEN** the user presses system back on the root of the Downloads tab
- **THEN** the app returns to the Library tab
- **AND** a second back press leaves the app

### Requirement: Empty states
Each primary destination SHALL show an empty state with a title, one sentence of guidance and, where an action exists, a primary action, until it has content.

#### Scenario: Empty library
- **WHEN** the library contains no books
- **THEN** the Library tab explains how to add audiobooks and offers an import action placeholder

### Requirement: Theme
The app SHALL ship a dark theme using the Golpo ink and amber tokens and a light variant, SHALL follow the system setting by default, and SHALL let the user choose System, Dark or Light in Settings. The choice SHALL persist across restarts.

#### Scenario: Following the system
- **WHEN** the theme setting is System and the device switches to light mode
- **THEN** the app switches to the light variant without restart

#### Scenario: Explicit choice persists
- **WHEN** the user selects Dark and restarts the app while the device is in light mode
- **THEN** the app starts in the dark theme

### Requirement: Accessibility baseline
All interactive elements in the shell SHALL have a touch target of at least 44 by 44 points, a screen reader label, and text contrast of at least 4.5:1. Layouts SHALL remain usable at 200% text scale.

#### Scenario: Screen reader navigation
- **WHEN** a screen reader user moves focus across the navigation bar
- **THEN** each destination is announced with its name, its role and whether it is selected

#### Scenario: Large text
- **WHEN** the system text scale is 200%
- **THEN** no shell text is clipped or overlaps and all destinations remain reachable

### Requirement: Orientation and safe areas
The shell SHALL support portrait and landscape on phones and tablets, SHALL respect device safe areas in every orientation, and SHALL keep the current screen and scroll position when the device rotates. Playback continuity across rotation is specified by the playback changes.

#### Scenario: Device with a notch
- **WHEN** the app runs on a device with a display cutout in portrait or landscape
- **THEN** no shell content or control is obscured by the cutout or the system gesture area

#### Scenario: Rotating to landscape
- **WHEN** the user rotates a phone to landscape on the Library tab
- **THEN** the Library tab is still shown at the same scroll position

### Requirement: Landscape navigation
In landscape on phones, and on wide windows, the four primary destinations SHALL be presented as a vertical navigation rail on the leading edge in the same order as the bottom bar, and list screens SHALL use the extra width with a multi-column layout.

#### Scenario: Navigation rail in landscape
- **WHEN** a phone is in landscape
- **THEN** Library, Search, Downloads and Settings appear in a rail on the leading edge and the bottom bar is not shown

#### Scenario: Rail accessibility
- **WHEN** a screen reader user moves focus across the rail
- **THEN** each destination is announced with its name, its role and whether it is selected, and each target is at least 44 by 44 points

### Requirement: About and diagnostics
Settings SHALL show the app version and build number and a screen listing open-source licences.

#### Scenario: Viewing version
- **WHEN** the user opens Settings
- **THEN** the app version and build number are visible

### Requirement: A page covers the one underneath
Every page that opens inside a tab SHALL have a solid background over its whole area, so that nothing of the page underneath is visible through it while it slides in, is swiped back or closes, in light and dark mode.

#### Scenario: Opening a page on iPhone
- **GIVEN** an iPhone with the Settings tab open
- **WHEN** the user opens the playback settings and the page is halfway in
- **THEN** nothing of the Settings page is visible through the new page

### Requirement: Leaving a text field on iPhone and iPad
On iPhone and iPad every text field, on a screen, in a sheet or in a dialog, SHALL lose the on-screen keyboard when the user touches anything outside it or drags the content around it, by one rule for the whole app. The touch SHALL still act on the control it lands on, and a touch in another field SHALL move the focus without closing the keyboard in between. With a hardware keyboard a touch outside SHALL leave the focus in the field.

#### Scenario: A field in a dialog
- **WHEN** the user of an iPhone types in the text field of a dialog and taps the dialog's title
- **THEN** the keyboard closes and the dialog stays open with the typed text

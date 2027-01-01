# Proposal

## Why

The Settings tab is one long page: 13 sections under each other, each with its heading, its explanation and its controls. The owner, 2027-01-01: "Change the way settings is displayed. Every section should have its own icon. Right now it just looks like a wall of text." Of four mockups the owner chose version B, a short list with the state of each section.

## What Changes

- **The Settings tab becomes an overview** (`app/lib/features/settings/`): one row per section with its own icon, its name and one line that says how it is set, in four groups. A tap opens the section's page.
- **Each section has a page of its own.** Explanations and controls move there unchanged. Sections that already open a page keep it.
- **On a wide window** the overview stands on the left and the open page on the right.

## Capabilities

### New Capabilities

- `settings-overview`: the overview, its rows and groups, the pages behind it, and the wide layout.

### Modified Capabilities

None. What each setting does, its words and where it is stored stay as they are.

## Out of scope

- New settings, and changes to what a setting does.
- A search field for settings.
- The pages of plugins, of playback and of the AI sources, except for their place beside the list on a wide window.

## Impact

- Tests and journeys that reach a control on the Settings tab go through its page.
- No new dependency and no database schema change.

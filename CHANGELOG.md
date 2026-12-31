# Changelog

## Unreleased

- Enabling tiling eases managed windows from their current rectangles into the computed tile frames over about 0.7 seconds. Turning tiling off eases those windows back to their saved frames, unless Reduce Motion is on.
- A click-through peach overlay draws a shared rounded outline around the tiled cluster and fills a bridge between facing edges while those windows are close. The overlay does not reshape other apps' windows.
- When tiling turns off, the overlay can shrink toward the Dock as a visual only. CosmicTile still restores window frames and does not take ownership of minimize.

## 0.4.15

- See each timer’s live countdown in the timer list, even when its card is hidden. Click a saved URL in the list to open it in your default browser.

## 0.4.14

- After clicking **Já bebi**, the message with your daily water total closes automatically after five seconds. You can also close it manually.

## 0.4.13

- Click **Já bebi** to log one serving and see a congratulatory message with the total water logged today in milliliters.

## 0.4.12

- Edit **Nome** to name each countdown. The name is saved and appears on the card and in the timer list.
- When the countdown finishes, the card comes forward with an amber border and a highlighted completion banner. If a URL is saved, click **Abrir link** on the finished card to open it.

## 0.4.11

- Run multiple countdowns and hide each card independently. A hidden card reappears when its countdown finishes, even if CosmicTile was closed and is reopened after the deadline.
- Paste an optional URL or use **Usar página atual** to capture the active tab from a supported browser. Click **Abrir link** on the finished card to open the page in your default browser.

## 0.4.10

- Hydration statistics now opens full screen with colorful gradient bars and clearer volume totals. Browse by day, week, or month, and press Escape to close.

## 0.4.9

- Open **Hydration statistics** to see how much water you logged. The day view shows milliliters by hour. The week and month views show daily totals. Choose a date in the calendar or use the arrows to browse earlier periods. **Today** returns to the current period.

## 0.4.8

- Choose **Already drank** to record the time and serving size, or **Skip** to dismiss a hydration reminder. View your local history and totals for today, the last seven days and all time in Hydration statistics. Each logged drink keeps its original volume.

## 0.4.7

- Schedule the daily check from the last saved check, including after wake. Update offers distinguish skipping a release from deferring it until the next check.

## 0.4.6

- Optionally download, verify and install updates in place, then reopen CosmicTile automatically. Enable this in the quick controls.

## 0.4.5

- Remember the Keep awake setting across app and computer restarts. Quitting releases the power request until the next launch.

## 0.4.4

- Resume an active countdown after quitting CosmicTile or restarting the Mac. Paused timers stay paused, and a timer that expired while the app was closed shows its alert on reopening.
- Remember the last hydration notification and the next scheduled reminder. Multiple missed intervals produce one alert and keep the original cadence.

## 0.4.3

- Add an optional floating countdown with a visual alert when time runs out.
- Add optional recurring hydration reminders with a visual alert. Configure both features independently from the menu bar.

## 0.4.2

- Install approved updates in place and reopen CosmicTile automatically.
- Restore the previous version when the replacement fails to start.
- Add an opt-in launch at login setting.
- Link to the official website from Settings.

## 0.4.1 — 2026-11-18

- Add a session-only Keep awake menu toggle backed by native power management, with release on disable or exit.

## 0.4.0

### Updates
- Detect compatible newer GitHub releases, including current preview releases.
- Add manual update checks and persistent daily/startup automatic-check controls.
- Show version, notes and download size with explicit Download ZIP / Later / Release notes choices.
- Download only after approval; verify architecture, repository HTTPS URL, expected byte length and GitHub SHA-256 digest.
- Stream bounded responses, remove partial files and avoid overwriting existing downloads.
- Reveal the verified ZIP for manual installation; never extract, execute or replace the running app.
- Add selection, consent single-flight and integrity regression tests, plus metadata-only diagnostic.

## 0.3.1

### Branding
- Apply the shared CosmicTile icon to the app bundle, Finder, native settings and quick controls.
- Replace the placeholder menu-bar character with an OS-tinted template of the shared three-window mark.
- Include canonical brand artwork and a packaged-resource verification command.
- Sign in clean staging and create the distribution ZIP before file-provider metadata can be attached.

## 0.3.0

### Added
- Independent tiling switches for every monitor in quick controls and native settings.
- Control + Option + T / Y toggles the focused monitor; Control + Option + Shift + T toggles all connected monitors.
- Click-through active-window outline with persistent enable state, cyan/violet/orange accents and 2/3/5 pt widths.
- Native settings window, illustrative layout preview, keyboard guide and real interface screenshots.
- Temporary unmodified arrow hotkeys during resize mode; Escape and Return end the mode.
- Safe signal handling for normal SIGTERM/SIGINT shutdown and frame restoration.

### Fixed
- Reserve the primary menu-bar top inset on secondary displays when macOS reports their entire frame as usable.
- Disabling a monitor restores only its own managed windows; other monitors remain active.
- Transfers to a disabled monitor leave the window floating.
- Clamp restored frames to the connected monitor's usable bounds.
- Replace the blocking native status menu with a transient popover, outside-click dismissal, explicit close button and Escape handling.
- Exclude modal save/open panels, sheets, dialogs, utility windows and nonresizable auxiliary windows using Accessibility metadata.
- Preserve the selected window for commands invoked from quick controls.

### Documentation
- Expanded English README and Portuguese guide with installation, Accessibility, per-monitor workflows, active hints, shortcuts, troubleshooting and current limits.
- Added release validation notes and 7 monitor/geometry and 5 window-eligibility regression tests (27 tests total).

## 0.2.0

- Fix new windows being omitted from the layout when they already have keyboard focus.
- Add previous-focus placement and automatic split orientation.
- Prefer larger tiles when the focused tile is too crowded to split comfortably.
- Stop reapplying all window frames unconditionally on every polling tick.
- Pause reconciliation during mouse dragging.
- Add axis-specific resizing, resize mode with an on-screen guide, and split rotation.
- Add COSMIC-inspired tiling/floating shortcut aliases.
- Extend regression coverage for placement, resizing and rotation.

## 0.1.0

- Initial Swift/AppKit menu bar prototype.
- Independent monitor layouts, floating windows, global hotkeys, adjustable gaps, and best-effort frame restoration.

# v0.3 validation

## Automated

- `swift test`: 27 tests, zero failures.
- `./build-app.sh`: release bundle built on Apple Silicon, Swift 6.2.3 / Xcode 26.2.
- `codesign --verify --strict dist/CosmicTile.app`: verify local ad-hoc signature.
- `plutil -lint dist/CosmicTile.app/Contents/Info.plist`: verify bundle metadata.

## Native UI

The native settings window was opened and inspected through Accessibility. Both monitor switches, highlight controls, keyboard guide and key explanations were visible. Documentation screenshots capture only this app's native window. The embedded layout illustration does not demonstrate external window control.

The original native NSMenu became unresponsive to external inspection while tracking. v0.3 replaces it with transient NSPopover quick controls and explicit Escape/close handling. The final running bundle was inspected with the quick controls open; sending Escape dismissed the panel and returned to the settings window. Outside-click behavior uses NSPopover.transient; it has not been isolated in an automated regression test.

## Geometry evidence

On the development setup the primary usable frame reserves a 30 pt top menu bar; the secondary visibleFrame covers its entire 1920 × 1080 pt display while actual windows begin at y = 40 pt with a 10 pt gap. The new geometry reserves that menu inset on secondary screens too. Regression tests include a display above the primary and negative coordinates.

## Remaining manual checks

Validate enabled/disabled monitors independently using actual application windows, resize mode registration and cleanup, outline following focus, apps with restrictive minimum sizes, display disconnect/reconnect, Spaces, auto-hidden menu bars, and restoration. Replacing an ad-hoc signed bundle can require renewed Accessibility permission. Do not treat the automated geometry tests as end-to-end validation of these scenarios.

## v0.3.1 branding

The packaged app verifies its ICNS, application PNG and menu-bar template with `--verify-brand`. The shared application artwork is byte-identical to the Windows repository copy. The 27 layout tests passed after resource integration. After the Mac was unlocked, the running v0.3.1 settings and quick-controls windows were visually inspected: both display the shared CosmicTile icon. Documentation screenshots were refreshed, and Escape dismissal was rechecked.

## v0.4.0 GitHub updates

- `swift test`: 36 tests passed, including version ordering, architecture selection, consent state, asset URL policy, bounded notes and SHA-256 validation.
- Release bundle built successfully; packaged branding verification passed.
- A metadata-only query against the public GitHub API selected the published v0.3.1 arm64 package when testing with current version 0.1.0.
- The running v0.4.0 app displayed the new controls. A manual check returned the native “No compatible update found” dialog and dismissed correctly. Automatic checks were left enabled.
- No live package download was authorized during UI validation. Download consent and integrity behavior were covered by automated tests; installation remains manual.

## Window pagination desktop checks

Run these checks in a signed-in macOS desktop session with the app bundle built from the PR. Use a test account and empty documents. Record the macOS version, the bundle revision, display arrangement and scale, whether displays have separate Spaces, and the results.

1. Launch the app with Accessibility permission disabled and verify that enabling tiling prompts for permission. In System Settings → Privacy & Security → Accessibility, enable the exact test bundle. Restart the app if needed. Use the bundle's `--diagnose` flag and record `accessibility=true` and the monitor count. Confirm that the running menu bar app can tile a TextEdit window.
2. Start with tiling off. On one display, open windows one at a time across TextEdit, Finder, Safari, Preview and Terminal. Use additional windows from those apps to reach nine. Enable tiling with one open. At every count, record which eligible windows are on screen and focused. Verify that opening the fifth and ninth in the foreground activates their pages and that the page sizes at nine are 4, 4 and 1.
3. Use both page shortcuts and the quick controls. Wrap from last to first and from first to last. Resize or swap two tiles, turn away, and verify the same geometry on return. Select a parked window from the Dock and from an app's Window menu. Check the correct page and type in the requested window to verify input focus. Switch apps with Command + Tab and verify that the page follows the actual window macOS activates.
4. Open a TextEdit Open panel/sheet and a fixed-size window such as Finder → About Finder. Verify that each stays visible at its size without consuming a tile. Manually minimize a visible tile. Disable tiling, then repeat with normal quit. Verify that parked windows return to their saved frames and the manually minimized tile remains minimized.
5. Repeat with two displays and different scale factors. Leave the second display off first. Enable it and put more than four windows on each display. Navigate on one display while comparing the page and geometry on the other. Drag a window and use the transfer shortcut in each direction. Close the last window of an active page, move a window to a display with tiling off, then unplug a display while it has parked windows. Verify focus, page membership and restoration across each change.

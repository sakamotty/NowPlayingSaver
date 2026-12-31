# Now Playing Saver

English | [日本語](README.ja.md) · [❤️ Support development](https://github.com/sponsors/sakamotty)

A screen-saver-style menu bar app for macOS 14 and later. It shows a photo slideshow with information about the song playing in Music or Spotify on top.

When you've been idle for a while it goes full screen, and it closes as soon as you move the mouse or press a key. It's designed for laptops, so it uses as little power as possible while waiting and while showing.

![Now Playing Saver showing a sunset over calm water with the track info block in the bottom-left corner](docs/screenshot.jpg)

## Features

- **Lives in the menu bar**: No Dock icon. The menu has Show Now, Edit Layout, Show Automatically When Idle (on/off), Settings, ❤️ Support Development and Quit
- **Automatic display**: Goes full screen after a set time without input (5 minutes by default). You can turn this off and only show it manually
- **Keyboard shortcut**: Press ⌃⌥⌘S (default) in any app to show it, and press it again to close. You can change the combination in Settings
- **Photo slideshow**: Shuffles jpg / heic / png files in a folder you choose (including subfolders) and cross-fades between them (choose from 5 seconds to 10 minutes; every 5 seconds by default)
- **Clock**: Optionally shows glass-style clock digits with the date (off by default). Drag the clock in Edit Layout to move it, or drag its bottom-right corner to resize it. Choose left, center or right alignment within the clock block in Photos settings. The layout is saved relative to the screen size; Reset layout in Photos restores the top-center position. Uses the system locale and time format. macOS 26 and later use Liquid Glass, and earlier versions use a translucent material
- **Track info block**: Shows the artwork, title, artist and "Album [Year]" together in one block
  - If a song has no year, the `[]` is left out
  - If a song has no artwork, only the text is shown
  - Works with both Music and Spotify. If both have a song, it shows the one that's playing (or, if both are playing, the one that changed most recently)
  - Spotify doesn't provide the year, so only the album name is shown. Spotify artwork is downloaded from Spotify's servers (https)
  - The block is hidden while playback is stopped (and, by default, while paused)
- **Layout editing**: Drag the block to move it, and drag its bottom-right corner to resize it. Position and size are saved relative to the screen size, so the layout holds on displays with different resolutions

## Requirements

- macOS 14 Sonoma or later (Apple silicon / Intel)
- Music or Spotify (for track info)

The app is available in English and Japanese. It uses Japanese when macOS is set to Japanese, and English otherwise.

Use this app at your own risk.

## Download and install

1. Download `NowPlayingSaver.dmg` from [Releases](https://github.com/sakamotty/NowPlayingSaver/releases/latest)
2. Open the dmg and drag `NowPlayingSaver.app` onto the Applications folder next to it
3. Open Now Playing Saver from your Applications folder

The app isn't notarized by Apple, so the first time you open it macOS shows a warning and blocks it. To open it:

1. Close the warning with Done
2. Open System Settings > Privacy & Security, scroll down, and click Open Anyway next to the message about NowPlayingSaver
3. If asked again, click Open. If macOS asks for a password, enter your Mac login password

After that it opens normally. Once running, its icon appears in the menu bar (not in the Dock).

To start it at login, turn on Launch at login in the General tab of Settings. If you move the app, turn the option off and on again.

## Building from source

You need Xcode. To build from the command line:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project NowPlayingSaver.xcodeproj -target NowPlayingSaver -configuration Release build
```

If `xcode-select` already points to Xcode, you can leave out `DEVELOPER_DIR=…`. The app is written to `build/Release/NowPlayingSaver.app`.

You can also open `NowPlayingSaver.xcodeproj` in Xcode and build and run it there.

Run regression tests with the command below. They use isolated settings, temporary images and simulated notifications without launching the app, Music or Spotify.

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

Copy the built app to `/Applications` to use it:

```bash
ditto build/Release/NowPlayingSaver.app /Applications/NowPlayingSaver.app
```

## First-time setup

1. **Choose a photo folder**: Settings opens the first time you launch the app. Click Choose… in the Photos tab and select a folder
2. **Allow control of Music / Spotify (Automation)**: Needed to get the artwork (and the year, for Music)
   - Each app needs its own permission. A dialog asks once, while that app is running and the slideshow isn't showing. Click Allow
   - You can also check or request it per app with Check / Request Permission in the General tab of Settings
   - Without it, the title, artist and album are still shown
   - To change it later, open System Settings > Privacy & Security > Automation

No Accessibility or Input Monitoring permission is needed.

> The app is signed ad hoc for local use. When you rebuild it the signature changes, so macOS may ask for the Automation permission again.

## Settings

| Tab | Options |
|---|---|
| General | Show automatically when idle, idle time, don't show while an app is preventing sleep (e.g. playing video), Show Now, keyboard shortcut (on/off, combination), launch at login, access to music apps (Music / Spotify) |
| Photos | Folder, interval, longer interval on battery (multiplier), fill the screen, show on all displays, show clock (off by default), slow zoom (Ken Burns) |
| Track Info | Items (artwork / title / artist / album [year]), artwork size, text size, font (with a preview), text color, bold title, background opacity, horizontal alignment, vertical alignment (top / center / bottom, bottom by default), hide the block while paused, edit layout, reset |

### Fonts

The font you choose in the Track Info tab is used for all three lines: title, artist and album. The list shows each font name in its own font, and marks fonts without Japanese characters as "No Japanese" (you can also show only fonts that support Japanese).

- If you choose a font without Japanese, any Japanese text is shown in the system font
- If a font has no bold style and Bold title is on, the text is slightly thickened instead

### Choosing a keyboard shortcut

In the General tab of Settings, click the shortcut button and press the new combination (Esc cancels). These combinations can't be registered:

- Ones without ⌘, ⌥ or ⌃ (they would conflict with typing)
- Ones with only ⌘, or only ⌘⇧ (most apps use these in their menus)
- macOS shortcuts (those enabled in System Settings > Keyboard > Keyboard Shortcuts, plus Lock Screen, Force Quit, ⌘Tab and so on)

Conflicts with other menu bar apps or with app menu shortcuts can't be detected. If there is one, the key works in only one of them. The shortcut is registered with Carbon's `RegisterEventHotKey`, which doesn't need Accessibility or Input Monitoring permission.

## Battery use

- While waiting, it runs a single one-shot timer (with generous tolerance) set to fire when the remaining idle time runs out. It doesn't poll at a fixed interval. Turning off automatic display stops this timer too
- Timers stop while the display or system is asleep and while another user is active
- When not showing, the slideshow timer and drawing stop completely, and images are released from memory
- It doesn't take a power assertion, so the display dims and sleeps as usual while it's showing
- After the screen dims (from one minute before display sleep), the first input doesn't close it: the screen brightens and the slideshow continues. Input again to close it
- It closes when the display goes fully dark (sleeps) or the screen locks
- Photos are downscaled to the screen size with ImageIO as they're loaded
- The always-moving animation (Ken Burns) is off by default
- On battery, the photo interval can be made longer (on by default, ×3)
- By default the slideshow appears only on the main display, and other displays are covered in black
- Song changes come from Music's distributed notification `com.apple.Music.playerInfo` (no polling). The year and artwork are fetched with AppleScript only when the song changes while showing. Spotify works the same way with `com.spotify.client.PlaybackStateChanged`, and its artwork is downloaded once from the URL returned by AppleScript. AppleScript is never sent to an app that isn't running

## Making a release

See [RELEASING.md](RELEASING.md).

## Project structure

```
NowPlayingSaver/
├── App.swift                Entry point
├── AppActions.swift         Actions called by Settings and layout editing views
├── HotKey.swift             Keyboard shortcut registration and conflict checks
├── AppDelegate.swift        Menu bar item, menu and Settings window
├── IdleMonitor.swift        Idle time detection
├── OverlayController.swift  Full-screen windows and closing on input
├── WakeInputState.swift      Input grace period after waking a dimmed display
├── OverlayView.swift        Slideshow, track info block and layout editing
├── Photos.swift             Downscaled image loading, shuffling and power state
├── NowPlaying.swift         Distributed notifications and AppleScript
├── Settings.swift           Saved settings
├── FontCatalog.swift        Font list (Japanese support) and font creation
├── SettingsView.swift       Settings window
├── StatusIcon.swift         Menu bar icon (a template image shaped like the app icon)
├── Localizable.xcstrings    English translations of UI strings
├── InfoPlist.xcstrings      English translation of the permission dialog text
└── Assets.xcassets          App icon
Support/
├── Info.plist               LSUIElement, NSAppleEventsUsageDescription and more
└── NowPlayingSaver.entitlements
```

UI strings are written in Japanese in the source (the development language is Japanese), and their English translations live in `Localizable.xcstrings`. When you add a string, building in Xcode adds it to the catalog; then add the English translation.

To replace the icon, export the `.icns` with `iconutil -c iconset <file>.icns` and replace the images in `NowPlayingSaver/Assets.xcassets/AppIcon.appiconset` with the exported ones (same file names).

App Sandbox is off, because the app uses AppleScript and distributed notifications with Music and Spotify.

## Troubleshooting

- **No year or artwork**: Check the permission for the app you use (Settings > General > Access to Music Apps). You can watch the log with:

  ```bash
  log stream --info --style compact --predicate 'subsystem == "local.nowplayingsaver.app"'
  ```

- **Can't find the menu bar icon**: With many icons, it may be hidden behind the notch. Hold ⌘ and drag other icons to rearrange them
- **Doesn't show automatically**: It won't show while another app is keeping the display awake, such as when playing video (you can change this in Settings > General). It also won't show while the screen is locked

## License

[MIT License](LICENSE)

The screenshot uses a demo track and artwork drawn by the app's demo mode. The background photo is ["Sunset sky water"](https://commons.wikimedia.org/wiki/File:Sunset_sky_water.jpg) (author unknown), released under CC0 on Wikimedia Commons.

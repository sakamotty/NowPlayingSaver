# Making a release

The dmg isn't kept in the repository. It's attached to GitHub Releases instead (so binaries don't pile up in the Git history).

1. Bump the version: edit `MARKETING_VERSION` (the version shown, e.g. 1.1) and `CURRENT_PROJECT_VERSION` (the build number) in `NowPlayingSaver.xcodeproj`, then commit
2. Build the Release configuration (see Building from source in [README.md](README.md))
3. Make the dmg with the commands below. When opened, it shows the app next to a shortcut to the Applications folder, for drag-and-drop install, with the LICENSE file below them

```bash
STAGE=$(mktemp -d)
ditto build/Release/NowPlayingSaver.app "$STAGE/src/NowPlayingSaver.app"
ln -s /Applications "$STAGE/src/Applications"
cp LICENSE "$STAGE/src/LICENSE"
hdiutil create -srcfolder "$STAGE/src" -volname "Now Playing Saver" -fs HFS+ -format UDRW -ov "$STAGE/rw.dmg"
hdiutil attach -readwrite -noverify -noautoopen "$STAGE/rw.dmg"
osascript <<'EOF'
tell application "Finder"
    tell disk "Now Playing Saver"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 740, 640}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set position of item "NowPlayingSaver.app" of container window to {140, 160}
        set position of item "Applications" of container window to {400, 160}
        set position of item "LICENSE" of container window to {270, 310}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
hdiutil detach "/Volumes/Now Playing Saver"
mkdir -p dist
hdiutil convert "$STAGE/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o dist/NowPlayingSaver.dmg
```

If the `osascript` step asks for permission to control Finder, allow it. `dist/` is excluded in `.gitignore`.

4. Tag and create the release with the dmg attached (use the version from step 1)

   ```bash
   gh release create v1.1 dist/NowPlayingSaver.dmg --title "Now Playing Saver 1.1" --notes "What changed"
   ```

The Download link in the README always points to the latest release, so it doesn't need updating for each release.

To open without the warning, the app would need to be signed with a Developer ID and notarized, which requires the (paid, yearly) Apple Developer Program.

## Updating the screenshot

`docs/screenshot.jpg` is taken in demo mode, so it contains no copyrighted artwork or real track info. Demo mode shows a made-up track with artwork drawn in code (`NowPlayingSaver/DemoMode.swift`) and never talks to Music or Spotify. Launch arguments only apply to that run; saved settings are not changed.

| Argument | Effect |
|---|---|
| `-DemoMode YES` | Turn on demo mode |
| `-DemoPhotos <folder>` | Use this photo folder instead of the saved one |
| `-DemoShowAfter <seconds>` | Show the slideshow automatically after this many seconds |
| `-DemoTitle`, `-DemoArtist`, `-DemoAlbum`, `-DemoYear` | Change the demo track info (default: Morning Light / Quiet Harbor / Coastlines / 2024) |
| `-fillScreen YES`, `-slideInterval 10`, `-slowOnBattery NO` | Override other settings for this run |

1. Put a few photos you're allowed to use (your own, or CC0 / public domain) in a folder
2. Quit the app, then launch it in demo mode and capture the screen while it's showing. Don't touch the mouse or keyboard until the capture is done

   ```bash
   open /Applications/NowPlayingSaver.app --args -DemoMode YES -DemoPhotos ~/Pictures/demo -DemoShowAfter 3 -fillScreen YES
   sleep 8 && screencapture -x -m screenshot.png
   ```

3. Resize it and save it as `docs/screenshot.jpg`, then update the photo credit at the end of both READMEs

   ```bash
   sips -Z 1600 -s format jpeg -s formatOptions 85 screenshot.png --out docs/screenshot.jpg
   ```

4. Quit the app and open it normally to go back to your own settings

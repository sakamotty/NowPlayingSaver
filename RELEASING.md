# Making a release

The dmg isn't kept in the repository. It's attached to GitHub Releases instead (so binaries don't pile up in the Git history).

1. Bump the version: edit `MARKETING_VERSION` (the version shown, e.g. 1.1) and `CURRENT_PROJECT_VERSION` (the build number) in `NowPlayingSaver.xcodeproj`, then commit
2. Build the Release configuration (see Building from source in [README.md](README.md))
3. Make the dmg with the commands below. When opened, it shows the app next to a shortcut to the Applications folder, for drag-and-drop install

```bash
STAGE=$(mktemp -d)
ditto build/Release/NowPlayingSaver.app "$STAGE/src/NowPlayingSaver.app"
ln -s /Applications "$STAGE/src/Applications"
hdiutil create -srcfolder "$STAGE/src" -volname "Now Playing Saver" -fs HFS+ -format UDRW -ov "$STAGE/rw.dmg"
hdiutil attach -readwrite -noverify -noautoopen "$STAGE/rw.dmg"
osascript <<'EOF'
tell application "Finder"
    tell disk "Now Playing Saver"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 740, 480}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set position of item "NowPlayingSaver.app" of container window to {140, 160}
        set position of item "Applications" of container window to {400, 160}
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

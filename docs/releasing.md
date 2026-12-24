# Releasing Skua

Each release ships the Mac app, the iPhone and watch build, and the site together.

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `ios/project.yml` on every target,
   then run `SKUA_DEV_TEAM=U7L4P2YHWJ xcodegen generate` in `ios`. Features raise the minor
   version. Every TestFlight upload needs a new build number.
2. Run `go build ./...`, `go vet ./...`, `go test ./...`, and `golangci-lint run ./...`, then the
   phone tests, and build the Mac and watch apps. Push and wait for CI to pass.
3. Archive the Mac app, export it with Developer ID, notarize it, staple it, and check it with
   `spctl`. Confirm `codesign -dv` shows `TeamIdentifier=U7L4P2YHWJ`. Zip it as
   `Skua-<version>-macOS.zip`.
4. Cut the GitHub release with `gh release create vX.Y.Z --generate-notes --title "vX.Y.Z:
   <description>"` and attach the Mac zip. The release workflow adds the command-line binaries.
5. Archive the iPhone app and upload it to TestFlight with an App Store Connect export.
6. Copy the Mac zip to `site/Skua-macOS.zip` and deploy the site.
7. When the release changes how the app looks, re-shoot every app picture on the site from the
   release build in the same release. Picture files carry the date they were shot, e.g.
   `dashboard-2026-12-20.webp`, so a stale one is easy to spot.

## Crash symbols for the Go core

`SkuaCore.xcframework` holds static libraries, so the Go code is linked into the Skua program itself
and its symbols are in `Skua.app.dSYM`. There is no separate symbol file for SkuaCore, and none is
needed. The app and widget targets link the framework with `embed: false`. Embedding it would ship an
empty shell that nothing loads, and that shell is what the upload warns has no symbols.

To check an archive, `find <archive> -iname '*SkuaCore*'` prints nothing, and
`nm <archive>/dSYMs/Skua.app.dSYM/Contents/Resources/DWARF/Skua | grep -c ' [tT] _\{0,1\}runtime\.'`
prints a count well above zero.

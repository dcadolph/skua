# Releasing Skua

Each release ships the Mac app, the iPhone and watch build, and the site together.

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `ios/project.yml` on every target,
   then run `SKUA_DEV_TEAM=U7L4P2YHWJ xcodegen generate` in `ios`. Features raise the minor
   version. Every TestFlight upload needs a new build number.
2. Rebuild the Go core with `ios/core.sh build`, then run `ios/core.sh check`. The framework is not
   in git, so without this the apps ship whatever core was last built on the Mac. The check compares
   the commit the core was built from with the Go code here. When it stops, stop the release.
3. Run `go build ./...`, `go vet ./...`, `go test ./...`, and `golangci-lint run ./...`, then the
   phone tests, and build the Mac and watch apps. Push and wait for CI to pass.
4. Archive the Mac app and run `ios/core.sh check <archive>`. Export it with
   Developer ID, notarize it, staple it, and check it with `spctl`. Confirm `codesign -dv` shows
   `TeamIdentifier=U7L4P2YHWJ`. Zip it as `Skua-<version>-macOS.zip`.
5. Cut the GitHub release with `gh release create vX.Y.Z --generate-notes --title "vX.Y.Z:
   <description>"` and attach the Mac zip. The release workflow adds the command-line binaries.
6. Archive the iPhone app, run `ios/core.sh check <archive>`, and upload it to
   TestFlight with an App Store Connect export.
7. Copy the Mac zip to `site/Skua-macOS.zip` and deploy the site.
8. When the release changes how the app looks, re-shoot every app picture on the site from the
   release build in the same release. Picture files carry the date they were shot, e.g.
   `dashboard-2026-12-20.webp`, so a stale one is easy to spot.

## Crash symbols for the Go core

`SkuaCore.xcframework` holds static libraries, so the Go code is linked into the Skua program itself
and its symbols are in `Skua.app.dSYM`. There is no separate symbol file for SkuaCore, and none is
needed. The app and widget targets link the framework with `embed: false`. Embedding it would ship an
empty shell that nothing loads and that has no symbol file.

To check an archive, `find <archive>/Products -iname '*SkuaCore*'` prints nothing, and
`nm <archive>/dSYMs/Skua.app.dSYM/Contents/Resources/DWARF/Skua | grep -c ' [tT] _\{0,1\}runtime\.'`
prints a count well above zero.

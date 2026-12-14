# Releasing

1. Update the changelog and verify the bundled version, checksums, licences and
   `NOTICE`. Check G2's release notes and wait at least two weeks after
   upstream publication before adopting an update.
2. Run `swift test`, `swift test -c release`, `node Tests/Engine/engine-test.mjs`
   and `Scripts/build-docc.sh`.
3. Ensure CI passes on the release commit and the README requirements and
   supported-platform claims match the evidence.
4. Set the version and release date in `CITATION.cff` and the `from:` version
   in the README and `GettingStarted.md`.
5. Commit the release changes, create an annotated version tag on that commit,
   and publish release notes with the user-visible changes and the G2 and G
   versions. The Swift Package Index rebuilds the documentation for the new tag.

To update the engine, run `Scripts/update-upstream.sh <g2> <g> <g-svg> <esbuild>`
with exact versions. It refuses versions younger than two weeks, resolves
dependencies as of two weeks ago, rebuilds the bundle and regenerates
`Licenses/THIRD-PARTY.md`. Review the diff, update `G2Renderer.g2Version` and
`gVersion`, run the Node engine test, and bump `ArtworkKey.currentRevision` if
output can change. `--check` verifies the committed bundle against the
lockfile. `Scripts/update-fonts.sh` does the same for Liberation Sans.

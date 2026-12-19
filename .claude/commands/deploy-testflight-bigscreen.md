---
description: Bump the BigScreen (tvOS) build number, archive, and distribute to TestFlight (internal only)
---

# Deploy BigScreen (tvOS) to TestFlight (Internal Only)

BigScreen is its **own App Store record** with its own version and build number. This command never
changes, archives or tags the iOS/watchOS app.

## Progress Tracking

Before starting, print the full progress list. After completing each step, reprint the entire list with updated status indicators. Use exactly this format:

```
👨🏻‍🔧 Bump build number (in progress)
⏳ Archive project (pending)
⏳ Verify archive (pending)
⏳ Upload to TestFlight (pending)
```

Always show ALL steps. Mark completed steps with ✅, the current step with 👨🏻‍🔧, and future steps with ⏳. If a step fails, mark it with ❌.

## Step 1: Bump the build number

1. Read `SolarLens.xcodeproj/project.pbxproj`.
2. Find the two `CURRENT_PROJECT_VERSION = <number>;` lines with a **literal number**. Only the
   `Solar Lens BigScreen` target (Debug and Release) has those; every other target uses
   `"$(APP_VERSION_BUILDNO)"`. Confirm that both sit in a block with
   `PRODUCT_BUNDLE_IDENTIFIER = "com.marcduerst.solarlens-bigscreen"`. If there are not exactly
   two, stop and tell the user.
3. Increment the number by 1 in both lines.
4. Never touch `APP_VERSION` or `APP_VERSION_BUILDNO`: they belong to the iOS/watchOS app.
5. Tell the user the marketing version (`MARKETING_VERSION` in the same blocks) and the new build number.

## Steps 2–3: Archive the project and verify it

```bash
.claude/scripts/archive-bigscreen.sh
```

The script archives into Xcode's dated folder, so the archive appears in Xcode Organizer. It then
exports a copy signed for the App Store and checks version, build number, signature and
entitlements. It uploads nothing. The archive itself is unsigned on purpose; the script explains why.

Save the `ARCHIVE_PATH` value from the last line, you will need it in the next step.

**If the script prints `STOP`, do not upload.** For compile errors: fix them and retry (up to 3
times). For anything about signing or entitlements: report it to the user.

## Step 4: Distribute to TestFlight

```bash
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist ExportOptions-testflight.plist \
  -allowProvisioningUpdates
```

This uses the same `ExportOptions-testflight.plist` as iOS, which is configured for `testFlightInternalTestingOnly`.

## Step 5: Report result

Tell the user:
- The version and new build number
- Whether the archive and upload succeeded
- If the upload succeeded, that the build will appear in TestFlight shortly for internal testers

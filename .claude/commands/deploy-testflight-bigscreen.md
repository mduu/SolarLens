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

## Step 2: Archive the project

The archive path **must** use Xcode's dated subfolder convention so the archive appears correctly in Xcode Organizer with distribution status tracking.

```bash
ARCHIVE_PATH="$HOME/Library/Developer/Xcode/Archives/$(date '+%Y-%m-%d')/Solar Lens BigScreen $(date '+%d-%m-%Y, %H.%M').xcarchive" && \
xcodebuild -project SolarLens.xcodeproj \
  -scheme "Solar Lens BigScreen" \
  -configuration Release \
  -archivePath "$ARCHIVE_PATH" \
  -destination 'generic/platform=tvOS' \
  -allowProvisioningUpdates \
  archive && echo "ARCHIVE_PATH=$ARCHIVE_PATH"
```

The target uses automatic signing. `-allowProvisioningUpdates` lets Xcode create or renew the tvOS
profile; without it the archive fails as soon as no valid profile is on this Mac.

Save the `ARCHIVE_PATH` value — you will need it in the next steps.

If the archive fails, read the build output, analyze errors, fix them, and retry (up to 3 times).

## Step 3: Verify the archive before uploading

```bash
APP="$ARCHIVE_PATH/Products/Applications/Solar Lens BigScreen.app" && \
plutil -p "$APP/Info.plist" | grep -E '"CFBundle(Identifier|ShortVersionString|Version)"' && \
codesign --verify --deep --strict "$APP" && echo "signature OK"
```

The bundle ID must be `com.marcduerst.solarlens-bigscreen`, and version and build number must match
the bump. **If anything differs, do not upload**; report it to the user.

There is no `aps-environment` check as in the iOS flow: BigScreen does not register for pushes.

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

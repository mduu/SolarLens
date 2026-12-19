---
description: Bump the BigScreen (tvOS) build number, check translations, archive, and distribute to App Store Connect for public release
---

# Deploy BigScreen (tvOS) Release to App Store Connect

BigScreen is its **own App Store record** with its own version and build number. This command never
changes, archives or tags the iOS/watchOS app.

## Progress Tracking

Before starting, print the full progress list. After completing each step, reprint the entire list with updated status indicators. Use exactly this format:

```
👨🏻‍🔧 Check translations (in progress)
⏳ Check marketing version (pending)
⏳ Bump build number (pending)
⏳ Archive project (pending)
⏳ Verify archive (pending)
⏳ Upload to App Store Connect (pending)
⏳ Create git tag (pending)
⏳ Generate "What's New" notes (pending)
⏳ Create GitHub release (pending)
```

Always show ALL steps. Mark completed steps with ✅, the current step with 👨🏻‍🔧, and future steps with ⏳. If a step fails, mark it with ❌.

## Step 1: Check for missing translations

Same check as step 1 of `.claude/commands/deploy-release.md`: every key in
`Shared/Localizable.xcstrings` without `"shouldTranslate": false` needs `de`, `da`, `fr` and `it`.
If any are missing, list them, ask the user to run `/translate` first, and **STOP**.

## Step 2: Check the marketing version

Read `MARKETING_VERSION` of the BigScreen target (the two lines with a literal version number) and
run `git tag --list 'releaseTvOs/<MARKETING_VERSION>'`. If that tag exists, the version is already
released: ask the user for the new version, set it in both lines, then continue.

## Steps 3–5: Bump, archive, verify

Follow steps 1–3 of `.claude/commands/deploy-testflight-bigscreen.md` exactly. Keep the
`ARCHIVE_PATH`. **If the verification fails, do not upload.**

## Step 6: Distribute to App Store Connect

```bash
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist ExportOptions-release.plist \
  -allowProvisioningUpdates
```

## Step 7: Create git tag

The tag must point at a commit that contains the bumped build number. If the bump is not committed
yet, ask the user before committing and pushing it.

BigScreen tags use the prefix `releaseTvOs/`, never `release/` (that one is iOS):

```bash
git tag releaseTvOs/<MARKETING_VERSION>
git push origin releaseTvOs/<MARKETING_VERSION>
```

## Step 8: Generate "What's New" release notes

Cover the commits since the previous `releaseTvOs/*` tag
(`git tag --list 'releaseTvOs/*' --sort=-v:refname`). Follow the writing guidelines and the
five-language format of step 7 in `.claude/commands/deploy-release.md`, with one addition:

- Most commits in the range are about iPhone, iPad, Apple Watch, CarPlay, widgets or automations.
  **Only mention what a user sees on the Apple TV**: changes under `Solar Lens BigScreen/`, and
  changes in `Shared/` that BigScreen really uses. Check the code when unsure.

Save the notes to `marketing/release-notes/bigscreen-<MARKETING_VERSION>.md`.

## Step 9: Create GitHub release

Use the **English** notes as the body. `--latest=false` keeps the iOS release marked as "Latest".

```bash
gh release create releaseTvOs/<MARKETING_VERSION> \
  --title "Solar Lens BigScreen <MARKETING_VERSION>" \
  --latest=false \
  --notes "<English What's New bullet list>"
```

Use a HEREDOC for the notes to preserve formatting.

## Step 10: Report result

Tell the user:
- The version and new build number
- Whether the archive and upload succeeded
- The git tag and the GitHub release URL
- If the upload succeeded, that the build will appear in App Store Connect shortly
- The "What's New" texts, ready to copy into App Store Connect

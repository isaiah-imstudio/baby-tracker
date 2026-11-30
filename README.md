# Baby Tracker

A native SwiftUI baby tracker for iPhone, built with standard iOS components
(`TabView`, `NavigationStack`, `List`/`Form`, sheets, SF Symbols, system colors)
and stored locally with SwiftData.

Requires Xcode 16 or later and iOS 17 or later.

## Open in Xcode

1. Open `BabyTracker.xcodeproj`.
2. Select the **BabyTracker** target, open **Signing & Capabilities**, choose your
   team and set the bundle identifier (it ships as `com.example.BabyTracker`).
3. Run on a simulator or device.

The project uses a synchronized folder group, so any file added under
`BabyTracker/` is picked up by Xcode automatically.

## What's in it

**Activity**
- Header with the selected child, today's date and age. Switch children from the toolbar.
- Sections for Feed, Pump, Diaper, Sleep, Routine, Baby Firsts, Growth and Health.
  Each shows the last entry ("Last feeding 1h 8m ago · Left, last side"),
  today's entries behind a Show/Hide toggle, and a link to all past entries.
- Feed: breastfeed with left/right timers that keep running after you close the
  sheet, a "last side" marker and manual duration adjustment; bottle with breast
  milk/formula and "use last amount"; solids with meal type and a searchable food
  picker with custom foods, where foods the child has eaten before get a green
  seal and new ones are marked **New**; combo feed (breast + bottle).
- Sleep: start/stop timer from the section header, or log a past sleep.
- Growth: weight, height, head size and milestones. Health: medical and vaccines.
- Every entry has notes and an optional photo, and can be edited or deleted.
- **Edit Activities** toggles sections and feeding types and reorders sections.

**History**
- Seven-day grid with days as columns and a 24-hour vertical axis. Timed
  activities draw as blocks, other events as thin bars, colored by category.
  Tap a block to edit the entry.
- Filters by category, entries with notes, and entries with photos.
- Share this week or all history as a CSV file.

**Account**
- Your profile, the Family screen (children with name, birthdate and age;
  caregivers), and unit settings (mL/oz, metric/imperial).

## Code layout

```
BabyTracker/
  App/          App entry point, tab view, first-launch seed data
  Models/       SwiftData models (Child, Caregiver, Entry, Food) and enums
  Utilities/    Formatting, units, Edit Activities preferences
  Views/
    Activity/   Activity tab, category sections, per-category history, Edit Activities
    Editors/    Entry editor sheet, breastfeed timer, solids + food picker
    History/    Week timeline, filters, CSV export
    Account/    Account, Family, child and caregiver editors
    Shared/     Reusable rows, avatars, measurement field, notes/photo
```

## iCloud sync

The app has the iCloud (CloudKit) and push notification entitlements, with the
container `iCloud.com.imstudio.BabyTracker`. SwiftData syncs automatically to
every device signed in to the same Apple ID.

In Xcode, after choosing your team, open **Signing & Capabilities → iCloud** and
make sure the `iCloud.com.imstudio.BabyTracker` container is checked (click **+**
to create it the first time).

Sharing with other caregivers' Apple IDs (CKShare) is the next step. SwiftData
doesn't support CloudKit sharing yet, so that part will go through Core Data's
`NSPersistentCloudKitContainer` sharing APIs.

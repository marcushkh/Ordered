Quick Finish order checks (from the Ordered project directory):

```sh
xcrun swiftc Ordered/Model/QuickFinishOrder.swift Tests/QuickFinishOrderTests.swift -o /tmp/ordered-order-tests
/tmp/ordered-order-tests
```

These checks use an isolated preferences suite and cover independent copies of All Events, per-order visibility and sorting, renaming, selected-order persistence, and added/removed library entries. They do not touch app data.

Manual UI check: tap All Events → Add New Order; verify the title becomes a focused New Order field. Rename it, use the pencil to reorder/hide categories and events, then switch to All Events and back. Confirm All Events is unchanged, the custom layout is restored after relaunch, and closing the editor with Done or a swipe retains changes without a Save button.

Category display persistence and lightweight migration checks:

```sh
mkdir -p /tmp/ordered-category-models
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/OneTimePlan.xcdatamodel /tmp/ordered-category-models/Old.mom
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/CategoryDisplayState.xcdatamodel /tmp/ordered-category-models/New.mom
xcrun swiftc -parse-as-library -module-cache-path /tmp/ordered-category-module-cache Tests/CategoryDisplayPersistenceTests.swift -o /tmp/ordered-category-persistence-tests
/tmp/ordered-category-persistence-tests /tmp/ordered-category-models/Old.mom /tmp/ordered-category-models/New.mom
```

These checks use a temporary SQLite database. They verify migration preserves existing categories and their identifiers, then reopen the store to verify minimized state and same-day finished-category expansion persist, including Uncategorized.

Manual UI check: minimize a category, relaunch, and verify it remains minimized. Expand it and relaunch again. Complete all non-hidden events, reopen the automatically minimized category, and relaunch on the same day; it should remain expanded and marked Finished. On the next day, its Finished label should clear while manually minimized categories remain minimized.

Category toggle refresh regression check: on Quick Finish, tap the same category arrow at least six times without scrolling. Verify each tap immediately changes both the arrow direction and tile visibility. Repeat for a newly created category (first saved preference), an existing saved category after relaunch, Uncategorized, and a finished category. Reopened finished categories must retain their tick and remain open until explicitly minimized again.

Event creation paywall continuation checks:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/ordered-event-creation-module-cache Ordered/ViewModel/EventCreationGate.swift Tests/EventCreationGateTests.swift -o /tmp/ordered-event-creation-gate-tests
/tmp/ordered-event-creation-gate-tests
```

These checks cover the existing 50-event free limit, Premium bypass, purchase/restore authorization, cancellation, failure and retry, and consuming the pending Create request only once.

Sandbox purchase UI check: with 50 active library events and no Premium entitlement, open a category, tap Create Event, and enter a name and emoji. Tap Create, buy Premium, and verify exactly one event is created and selected in the still-open category editor after the paywall dismisses. Repeat with Restore Purchases for an account with Premium. Cancel or fail a purchase and confirm the draft is still present and no event was created. A restore without Premium must not create the event. If saving fails after purchase, the draft must remain available for retry without another purchase.

Subscription status regression checks:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/ordered-event-creation-module-cache Ordered/ViewModel/PremiumAccessState.swift Tests/PremiumAccessStateTests.swift -o /tmp/ordered-premium-state-tests
/tmp/ordered-premium-state-tests
```

These checks verify unknown status is distinct from free access, cached active access can seed startup, older responses cannot overwrite a newer purchase or expiry, and newer renewal data restores access. Run the EventCreationGate checks above alongside them.

Sandbox subscription UI checks: launch with an existing Premium purchase and create the 51st event without Restore Purchases; background and return after changing entitlement status; start offline with cached Premium; start without cached info and make the check fail (keep the draft and show a retryable error, not a purchase requirement); verify a confirmed expiry removes Premium access. Test both purchase and restore callbacks plus delayed customer-info responses. Dashboard validation must confirm the exact case-sensitive entitlement identifier `Premium` is attached to each paid product; the app uses RevenueCat's anonymous identity and does not implement account login.

Onboarding category persistence checks (from the Ordered project directory):

```sh
mkdir -p /tmp/ordered-onboarding-tests/generated
/Applications/Xcode.app/Contents/Developer/usr/bin/momc --action generate --swift-version 5.0 Ordered/Ordered.xcdatamodeld /tmp/ordered-onboarding-tests/generated
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/CategoryDisplayState.xcdatamodel /tmp/ordered-onboarding-tests/Model.mom
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -parse-as-library -module-cache-path /tmp/ordered-onboarding-tests/cache /tmp/ordered-onboarding-tests/generated/*.swift Ordered/ViewModel/WelcomeVM.swift Tests/OnboardingCategoryTests.swift -o /tmp/ordered-onboarding-tests/checks
/tmp/ordered-onboarding-tests/checks /tmp/ordered-onboarding-tests/Model.mom
```

These checks use an in-memory store to verify advancing through every category writes nothing until onboarding finishes, repeated finishes do not duplicate records, empty selections create nothing, selected defaults and custom events retain their display order and category relationship, deselected events are excluded, adding creates no completion history, and revisiting the completed step creates no duplicates.

Manual UI check: on a fresh launch, verify onboarding opens directly on Morning with no progress bar, Welcome page, or Projects page. Verify all five categories appear in order, with a three-column grid and Custom Event always last. Tap a suggestion twice to check Added!/Add and Create Category/Skip toggle together. Add a custom name and emoji; verify it appears selected before Custom Event. Cancel another custom event and confirm nothing is added. Create one category and skip another, then finish onboarding and confirm only the created category and selected events appear in Library and Quick Finish, unfinished. Check scrolling on a small device and with larger text; verify each new category starts scrolled to the top. Use Back between categories and from the privacy page; selections and custom events should remain intact, and Back should be disabled on Morning. Skip every category and verify the final Skip stays on Food with an explanation that at least one event in a category is required. Use Back to select a default or custom event, then verify continuation succeeds.


Tutorial interaction and explanation checks:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -module-cache-path /tmp/ordered-tutorial-module-cache Ordered/ViewModel/AppTutorial.swift Tests/AppTutorialTests.swift -o /tmp/ordered-tutorial-tests
/tmp/ordered-tutorial-tests
```

Verify the user finishes the highlighted event, opens the rectangle tab, and deletes only the practice completion. After opening Library, tapping anywhere should explain the category plus, highlight the existing category, automatically open its editor to show Create Event, and dismiss the editor without saving. Open Stats, then tap anywhere for the pin and unpin explanations and to finish at the ending. Confirm the tutorial creates no additional categories or events and changes no pin preferences. Tapping outside the highlight must not bypass the actual finish or delete steps. Verify each text box sits beside its highlight with a small gap, stays within the screen, and remains readable with larger text. Verify there is no Skip Tutorial button or tap-to-continue hint. The category editor must not be dismissible by swiping during the tutorial. The original Library event must remain after deleting its practice completion.

Order-switch expansion check: minimize categories in Home, including a finished category, then select another saved order or All Events. Only minimized unfinished categories in the selected order should expand immediately, including Uncategorized; finished categories should remain as completed pills. Repeat with a search active, then clear it to verify categories outside the search results were expanded too. Minimize a category again and relaunch without switching orders to confirm its saved state still restores. Adding a new order should also expand only its minimized unfinished categories; renaming the current order should not reset them. The explicit Expand all menu action should still expand every visible category, including finished categories.

Daily hide/unhide database checks:

```sh
mkdir -p /tmp/ordered-daily-visibility-models
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/DailyEventVisibility.xcdatamodel /tmp/ordered-daily-visibility-models/Old.mom
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/DailyVisibilityOverride.xcdatamodel /tmp/ordered-daily-visibility-models/New.mom
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -parse-as-library -module-cache-path /tmp/ordered-event-creation-module-cache Tests/DailyEventVisibilityTests.swift -o /tmp/ordered-daily-visibility-tests
/tmp/ordered-daily-visibility-tests /tmp/ordered-daily-visibility-models/Old.mom /tmp/ordered-daily-visibility-models/New.mom
```

UI check: open a category containing both a daily-hidden event and an order-hidden event. Both should show eye.slash buttons in the pop-up. Tap either button and verify the event reappears on Home, its eye.slash clears in the pop-up, and no completion is recorded. Relaunch and verify restored visibility lasts for today. The next app day, the order-hidden event should again follow the order's visibility settings. Hiding a restored event again through hide mode must take effect immediately. Restoring an unfinished event must remove the category's completed status.

Automatic saving UI checks: edit an existing category name and icon, add/remove an event, and reorder events. Close with Done and repeat using sheet dismissal; relaunch to verify persistence. Rename an existing event and change its emoji, close it, and relaunch. In Quick Finish, rename a custom order, change category/event visibility, and reorder both; verify changes survive closing, switching orders, and relaunching. Repeat reordering in All Events and verify Library shares the new order. Empty category/event names must not replace the last valid saved name or allow closing until corrected. Failed saves must keep the editor open with edits available for retry. Opening editors or advancing the tutorial without editing must create no records. New categories retain Create; new reusable events retain Create and one-time events retain Add. Canceling those creation drafts must create nothing. Swipe-delete confirmation must still preserve the event on Cancel and deactivate it on Delete.

Rectangle calendar swipe check: drag the week left/right and verify dates follow the finger, then slide into the adjacent week. A short drag must snap back without changing the selected date. A completed swipe must keep the same weekday selected, update the month header and completion list, and share the newly selected day. Repeat across month/year boundaries and after many consecutive swipes. Today and the date picker must return to the correct week; date buttons must still work. With Reduce Motion enabled, week selection must work without the settling animation. VoiceOver Previous week/Next week actions must still change weeks.

### Category migration and statistics

Run from the Ordered project directory. These tests use temporary stores.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
d=$(mktemp -d)
mkdir "$d/generated"
xcrun momc --action generate --swift-version 5.0 Ordered/Ordered.xcdatamodeld "$d/generated"
xcrun momc Ordered/Ordered.xcdatamodeld "$d/Ordered.momd"
xcrun swiftc -parse-as-library -module-cache-path "$d/cache" "$d"/generated/*.swift Ordered/Persistence.swift Tests/BadHabitMigrationTests.swift -o "$d/migration"
"$d/migration" "$d/Ordered.momd"
xcrun swiftc -parse-as-library -module-cache-path "$d/cache" "$d"/generated/*.swift Ordered/ViewModel/CompletionSnapshotStore.swift Ordered/ViewModel/StatViewModel.swift Ordered/ViewModel/DayPlannerViewModel.swift Ordered/Model/MyCalendar.swift Ordered/Component/Date+Ext.swift Tests/TabPerformanceTests.swift -o "$d/checks"
"$d/checks" "$d/Ordered.momd/StandardCategories.mom"
```

Both legacy models upgrade to StandardCategories. Check that the empty built-in category disappears, customized and populated categories survive, and all completions count once in the same chart.

### Morning screen and Apple Reminders

The historical migration test covers the introduction of ReminderSync. Run the sync checks with the current model. The following tests do not
request Reminders permission or change the user's real reminders:

```sh
mkdir -p /tmp/ordered-reminders-tests/generated
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/StandardCategories.xcdatamodel /tmp/ordered-reminders-tests/Current.mom
/Applications/Xcode.app/Contents/Developer/usr/bin/momc --action generate --swift-version 5.0 Ordered/Ordered.xcdatamodeld /tmp/ordered-reminders-tests/generated
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/ReminderSync.xcdatamodel /tmp/ordered-reminders-tests/New.mom
/Applications/Xcode.app/Contents/Developer/usr/bin/momc Ordered/Ordered.xcdatamodeld/BadHabitCategory.xcdatamodel /tmp/ordered-reminders-tests/Old.mom
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -parse-as-library -module-cache-path /tmp/ordered-reminders-tests/cache /tmp/ordered-reminders-tests/generated/*.swift Ordered/Model/PlanItem.swift Ordered/Model/MyCalendar.swift Ordered/Component/Date+Ext.swift Ordered/ViewModel/ReminderSyncService.swift Tests/ReminderSyncTests.swift -o /tmp/ordered-reminders-tests/checks
/tmp/ordered-reminders-tests/checks /tmp/ordered-reminders-tests/Current.mom
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -parse-as-library -module-cache-path /tmp/ordered-reminders-tests/cache Tests/ReminderMigrationTests.swift -o /tmp/ordered-reminders-tests/migration
/tmp/ordered-reminders-tests/migration /tmp/ordered-reminders-tests/Old.mom /tmp/ordered-reminders-tests/New.mom
```

The tests cover matching precedence, ambiguous names, today-only imports, separate
linked occurrences, repeated reconciliation, completion/undo isolation, queued
local writes winning over stale snapshots, recurring rollover, deletion tombstones,
and preservation of IDs, category flags, plan ordering and history during migration.

Device acceptance checks:

- First opening on a new device calendar day shows “Good morning,” only the exact
  `Morning` category, and Order rows. Its events remain tickable and the top bar is
  hidden. Selecting an Order (or All Events) restores Home until the next day,
  including after relaunch. Missing Morning or no saved Orders must not block entry.
- Hold an event to plan it. Allow Reminders access and verify one reminder appears
  in the `Ordered` list, due today with no timed alarm. Hold it again: no duplicate.
  Deny access: the local plan remains usable and Settings explains how to reconnect.
- Hold a category header or pill. Cancel creates nothing; confirm adds only visible
  events in display order. Existing planned events are skipped. Category export is
  saved locally as a batch before remote writes, with failures retained for retry.
- Add reminders due today in multiple lists, plus overdue, future, and undated
  controls. Only today is imported automatically. Title matches take precedence
  over list matches. Two differently named reminders in a list named for an event
  remain two plan items; each completion counts once toward that event.
- Tick in either app; reopen Ordered after completing in Reminders while Ordered
  is closed. Repeated refreshes must not duplicate history. Uncheck in Reminders or
  use Uncheck in Ordered's completed list: only that occurrence is undone. A main
  event tile completes its first unfinished linked item in plan order.
- Remove a linked plan item or clear the plan: corresponding Apple Reminders are
  deleted, not just unlinked. Pending deletions retry after access is restored.
- Settings → Apple Reminders → Link an existing reminder supports explicit event
  selection and reminder search. Future/undated explicit links remain out of today's
  plan until due today. Deleting a remote incomplete reminder removes it from the
  visible plan; completed history is retained.
- Test recurring reminders with the user's actual account provider, revoked access,
  read-only shared lists, offline account sync, midnight, and changes on another
  device. Automatic refresh occurs on foreground entry, EventKit changes and every
  30 seconds while the content view is active; background instant sync is not promised.

Ordering stays local to Ordered. Matching ignores case and surrounding spaces;
ambiguous duplicate event names remain one-time items until explicitly linked.
Reminder due dates follow the device's calendar day, while completion history honors
Ordered's configured day-start hour. A queued local change takes precedence over a
remote state observed before that write is flushed.

### Completion stamp preferences

Settings → Event completion offers all animations for free. Red and blue are free. Purple, pink, orange and the final custom picker require Premium. Buying or restoring Premium leaves the animation unchanged. Check that a custom color survives switching to blue and relaunching. Cat uses the selected ink; snowman uses a brighter, more saturated shade on its hat and nose with solid black eyes/buttons. The selected color and the last custom color are saved separately on this device. Playback snapshots its style, color and a temporary random tilt so settings changes do not recolor, rotate or restart an active celebration. Cat angles vary from ±6–14° and snowman angles from ±2–20°. Angles exist only for that playback and are not stored in the database. Legacy `catStamp` (Finish cat) preferences migrate to `plainCatStamp` (regular cat) at launch.

`CompletionStampSettingsTests.swift` checks the retired-selection migration against the production preference enum. Run `python3 Tests/run_completion_stamp_settings.py` to extract and test the production preference enum. Other animation selections remain unchanged.

### Two-pane navigation

Run from the Ordered project directory to check the four companion tabs and compact navigation.

```sh
d=$(mktemp -d)
sed -n '/^enum TabBarItem/,$p' Ordered/View/BottomBar/TabBar.swift > "$d/Tabs.swift"
swiftc "$d/Tabs.swift" Tests/PaneTabsTests.swift -o "$d/tabs" && "$d/tabs"
```

On iPhone Duo, finish onboarding and unfold in landscape. Check that Home stays on the left with no left bar. Select each of the four right tabs and verify the Home scroll position and selected order persist. Check that completing a Home event updates Previously Done alongside it. Rotate to portrait and verify one page with five bottom tabs. Fold and confirm one page with five tabs on the right. Choose Home and unfold in landscape again to restore the previous right tab.

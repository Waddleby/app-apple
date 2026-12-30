# Waddleby native layout review

17 December 2026 · Apple clients · Synthetic workspace

## What changed

The project now targets iPhone and iPad in both build configurations. The signed mobile app declares both device families and all four iPad orientations. The Mac app keeps its sidebar and inspector. Mobile navigation adapts to the available window and display region.

The design pass covered 77 screens, sheets, editors and shared controls. Three further reviews covered navigation, decisions and media across the five layouts. The source reviews followed loading, empty, populated, offline, editing, waiting, confirmation and recovery paths wherever they apply. Platform-specific views were checked on their applicable platforms. The original notes describe the state at review time. Some predate iPad enablement and the fixes below.

- Chat keeps the destination visible when a call belongs to another topic. The composer reflects busy state and keeps draft errors with their conversation.
- For You and Tasks give each decision a single background. Snooze keeps a visible label in the full header. Poll controls and approval details adapt to available space.
- Booking edits survive leaving the card or snoozing in the same session. An edit stays tied to its revision. Closing the app can still lose unsaved booking text.
- Project, research and document views keep evidence legible when the window narrows. Research details can remain presented after a running row disappears.
- Settings and editors use persistent labels, inline validation and more specific recovery instructions. Call and approval views keep consequential actions explicit.

Design references include Apple’s [layout guidance](https://developer.apple.com/design/human-interface-guidelines/layout), [Liquid Glass overview](https://developer.apple.com/documentation/TechnologyOverviews/liquid-glass) and [adaptive layout session](https://developer.apple.com/videos/play/tech-talks/111463/).

## Evidence

| Layout | Check performed | Scope |
| --- | --- | --- |
| Mac | Rendered 32 offscreen SwiftUI samples from 280 to 1,024 points. Inspected selected narrow and wide project views, polls, settings, task sheets and For You. | Offscreen rendering cannot establish live window focus, glass composition or every scroll state. |
| iPad | Opened native chat on an 11-inch simulator. Selected a poll option, switched to For You and checked the same unsent selection. Checked the revised decision spacing. | Also measured 30 hosted scenes at four sizes and two text settings. |
| iPhone | Checked the chat composer, poll selection across tabs, disabled and enabled actions, task editor with keyboard, failed plan loading and the Snooze menu. | The fixture intentionally had no reachable server. No decision was submitted. |
| Duo outer | Inspected the short-screen conversation and composer, entered a draft and checked the closed layout again after opening. | Synthetic conversation with a brief and multiple actions. |
| Duo inner | Checked the open and partially folded conversation and draft. Rechecked the half-open header after removing the misplaced avatar at the fold. | Did not run a live call across the fold. |

The 240 hosted layout checks used 834 × 1,194, 1,194 × 834, 375 × 620 and 320 × 480 points at Large and Accessibility 3. All returned finite sizes with positive height. No scene reported a fitted width more than a point over its proposal. This check cannot detect every truncated label, obscured control or misplaced accessibility focus.

The conversation, server chat, attachment, activity, speech API and call teardown suites passed. The server chat suite also checks an oversized draft across topic changes. Both signed release builds passed signature verification.

## Remaining manual checks

Use the [screen inventory](view-inventory.md) with disposable accounts. Prioritize VoiceOver reading order and focus after dismissal, the largest text size with the keyboard up, reduced transparency and motion, and folding with an active call or open sheet. Check interrupted saves and revalidation on two devices. Exercise actual microphone, notification and permission dialogs on hardware before release.

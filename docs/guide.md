# Using the apps

This guide describes the apps for Mac, iPhone and iPad in detail. To build them and connect to a server, start with the [README](../README.md).

The apps need a server with v0.1.0-beta.15 or later. With an older one they ask you to update it. Your connection, drafts and unsent messages stay, and the app works again after the update.

## Messages on this device

The server saves messages and queues replies. When the app can’t reach it, your draft and any unsent message stay on the device for review. The newest text messages of Main Chat stay there too, never in a backup, and on iPhone and iPad locked with the device. The app shows them until the server answers. They are plain text as you see it, so a password or code that someone wrote in a message is among them. Questions, approvals, cards and login codes from Pip are not. In a rare case the draft of something that waits for your approval is: when your request joined an older one that isn’t loaded anymore. They match what the server last confirmed, so a message deleted on another device can stay here until the app comes back or reconnects. If the server answers but can’t confirm them, the app deletes them. They also go when you disconnect, when the server removes the device, and after seven days without contact. Dictation runs on the device and fills in a draft you can edit. The phone button starts a live call if voice is on for your server.

## Chats and the item beside them

The app opens in Main Chat. On iPhone, go back to see your other chats. Every device shows the same **Chats** list. Main Chat and pinned topics sit on top, with what they are waiting for above them. The tray opens **For You**, **Tasks**, **Activity** and **Artifacts**. Search finds chats by name or last message, documents and shortlists. The gear opens **Settings** on iPhone and iPad. On Mac it is in the app menu.

On Mac the tray opens beside the chat (⌘0) and stays while you move between chats. Closing it (⌘.) shows the item or details that were there before. Control-Tab goes to the next chat. A window narrower than 1040 points hides the sidebar while something is open beside the chat, and brings it back afterwards.

Open a shortlist, document, comparison, monitor or research from a message to put it beside the conversation. On an open iPhone Duo, iPad or Mac it sits next to the chat. On an open iPhone Duo or iPad the chat list steps aside for it and returns when you close it. Otherwise the list always stays, and you can drag its edge. On iPhone and a closed Duo it is a sheet that keeps the message field. Each conversation remembers its item while you switch topics on Mac or an open display. Going back to the list on a small display closes it.

## Tasks

**Tasks** is one list of everything Pip does for you. **Needs You** holds questions, approvals, results and work that is stuck. **In Progress** holds what runs, waits or repeats, with the time of the next check. **To Do** and **Closed** are folded below. The number on the tray counts Needs You, plus approvals for connected tools.

Open a task to see where it stands, what counts as done and its progress. **Stop Task** acts at once and **Reopen** brings the task back. The app asks first when a stop can’t be undone. Type under the task to tell Pip something about it. The message goes to the task’s own chat. **Plan and Files…** in the task’s options opens its plan, prerequisites and attachments. On Mac the same actions are in the **Task** menu.

In a chat, each task is one card that changes in place. What waits for you has its own card, described below.

## Replies and project history

**Artifacts** collects saved documents and shared files. Search by name or topic, or filter by kind. **Linked Apps**, at the end of Artifacts, lists accounts even when automatic checks are off. **Places & Travel** is below it. Choose **Manage apps** to change permissions in password-protected web settings.

On Mac, right-click a message to copy it. Enable **Show Debug in message menus** in **Settings → General** to inspect its trace. Expand any step for input and output details. Choose **All steps** to include stage changes. Each model round shows reported tokens and an estimated text API cost when available. The estimate says nothing about subscription billing. Tool calls show the operation, safe arguments and result details, but no credentials or raw documents. Memory text you edited or forgot disappears on refresh.

On iPhone and iPad, touch and hold a message to reply. Use **Answer in Message Field** on a question, or **Correct Answer** after responding. Review proposed changes under **Topic details** in the topic.

Open Project Context and choose **Area → New Area…** to create a shared area. Customize its delivery timing in Notifications. **Settings → Linked** gives an account an area. For GitHub, choose **Repositories…** there to give a repository or everything from an owner a different one. You can keep talking in a topic while a standalone public search runs. To stop the search, cancel it from its detail view.

## Questions and approvals

Anything that waits for you is a prompt. The same one appears in its conversation, in For You, in Tasks and in a call.

- **A question** is answered in place. Choose, write, or do both, then select **Send answer**. Return sends and Shift-Return starts a new line. What you entered stays until the question is settled. After that, use **Correct Answer** in the menu of the message.
- **An approval** is one row with the account and a **Review** button. The row says how long it waits, up to a day. Review shows every field, the exact request and the deadline. If the server found something unusual, such as an address you never wrote to, **Check first** says so above the fields. It opens over the chat on iPhone and beside it on Mac. Closing it decides nothing. Several actions from one message open together. Decide each of them, and leave out what should wait.
- **A coding agent** waits in T3 Code. Open its thread there, or dismiss it here.

The row stays for a few minutes and says what happened. If a request expired, or changed before it could run, nothing was done. **Ask again** makes a new request from what is true now and opens it for review. It stays for a day, in the conversation and folded in For You, unless you choose **Remove**. Only a confirmed result gets a check mark. If nobody can tell, it says so, and you check the app before you ask Pip again. A message or a spoken answer never approves anything.

## Shared browser

The server needs the browser setup from its `deploy/browser.md`. Ask Pip for something on a website, such as “Find a table for two on Friday and reserve it.” Each job has a card in the conversation. It shows the page, says when it needs you and has the buttons for that. When the job ends, the card makes way for one message with a summary. Open it for the full report, the steps and their pictures. Finished research comes back the same way.

**Open** shows the job: its live page, what happened and what was said. Answers and changes you write there stay with the job. **Take Over** gives you the page. Tap to click, drag to scroll, pinch to zoom, and use the keyboard button to type. Pip can’t see or use the page until you choose **Hand Back**. **Artifacts → Browser** opens the browser for your own pages.

**Fill In and Confirm…** asks for what the page still needs. It goes straight to the website. Pip doesn’t see it and it isn’t saved. Nothing is sent before you confirm.

The page keeps its shape on every device. An open iPhone Duo shows it across the display. Half folded, the page is on one half and the controls are on the other. Folding or turning the device keeps the page and its zoom.

## Commitments, files and connections

Try “Lake Hotel promised a confirmation by Friday at noon. Follow up with me if it hasn’t arrived.” Open it in **Tasks** to complete or stop it, or choose **Change Time…** in its options. A connected source can supply evidence. When coverage is incomplete, Pip asks you to confirm.

Use the plus button for an image, PDF, DOCX or UTF-8 text file up to 8 MiB, or paste images into the message field. One message can carry up to six images. Any other file goes by itself. On Mac, ⌘V also takes image files copied in Finder. The model gets a limited preview or text excerpt. Select the attachment to preview the original. Use its menu to save a copy or attach it to one open task in the same conversation. A private message cannot supply a task attachment. Each image also gets a chip at the cursor, so the text can point at it. Removing the chip keeps the image, and removing the image takes its chips along.

Open **Settings → Connections** for last successful reads, check-ins and gaps. Open **Artifacts → Linked Apps → Sign in with Slack** for browser authorization after server setup. For Google, choose **Manage apps** and link Gmail, Calendar and Drive separately. Review permissions in web Settings. Pip reports sustained failures once per episode. You still review every external change.

In **Settings → Notifications**, check preferences and feedback learned from repeated dismissals. Reset a subject to clear its feedback history. Explicit mute includes urgent alerts for that subject.

## Project automation

Open **Tasks**, choose a topic task, then **Plan and Files…** in its options, and select **Add a Plan**. Choose an event and any prerequisites. For example, wait until a fare monitor matches, then research nearby hotels for fixed dates. Home routines and current GitHub, Linear and Notion items can also release a task. Saving the plan waits for the next qualifying change.

Tell Pip your budget, currency, price basis, dates and preferences in the topic. Change saved requirements under **Topic Actions → Edit Requirements**. Travel filters for public search are optional. Open a **Shortlist** in chat. Select an option, compare earlier quotes, dismiss it or restore it in place. A new selection can update the budget and related project work. It never makes a purchase.

**Activity → Updates** and the topic’s details show published savings and timing changes. Open the comparison or monitor to review sources. Dismiss a recommendation to hide the same offer. **Activity → Decision Lab → Proactive checks** displays 18 repeatable examples alongside the separate live report.

## Budget, scenarios and reviews

Ask Pip to record your estimated costs in the topic. Use **Topic Actions → View Budget** to check the group size and adjust shared or per-person amounts. Use **Edit Limit** for your ceiling. Each expense belongs to one stage. Committed and actual expenses keep their original headcount. Different currencies have separate forecasts.

Ask Pip to compare an alternative, open the comparison in chat and choose **Edit**. Change a price, exclude an estimate, add a new cost or adjust dates. If a rate is missing, enable **Look up a missing price** and enter a public question for one unit. A useful check can run automatically under the scheduled allowance. Check the source and compare the total impact before using the plan.

**Use This Plan** and shortlist selections update internal work only. Look for **Latest decision → Undo**. A later edit to affected records can make Undo unavailable. **Project Review** shows current issues and when the next check is due. **Check Now** is local. Dismiss a review to hide it from For You until the issues change.

## Review documents and project changes

Upload a ticket, invoice or receipt in Main Chat or a topic. On-device recognition can read receipt images and scanned PDF pages. Other UTF-8 text formats open as plain text. Use the original to check numbers and dates. A duplicate of the same active document skips another record extraction. New questions can still use its preview.

Choose the source link in chat or **Topic Details → Documents → Timeline & Changes**. View a record, compare versions and check the evidence. Choose a project or review ambiguous updates in **For You**. See the payment breakdown in **Budget**. An eligible **Undo Update** restores affected internal work. You can’t undo a sent message or an action at the provider here. For a refundable booking, supply a public search question in **Watch for a Lower Price** only if it is safe to share.

Custom deadline labels appear on the record. “No reminder” means the cutoff stays on the timeline without a nudge. Choosing an option can finish an explicitly linked decision task, provided its revision and readiness still match. Check the task and **Latest decision** after selecting an option.

## Replies and evidence

For a failed reply, **Try Again** reuses the original message when it is still eligible. The other device picks up changes to that message in place. Keep a draft in the composer while you retry to check that the two remain independent.

Ask “Why did we change the itinerary?” in the trip topic or “Why did you alert me?” in the conversation that received the update. **Sources checked** lists earlier messages, documents, comparisons and decisions that Pip consulted. If a source changed or was withdrawn, it’s marked unavailable. Pip doesn’t mention the saved preferences it uses. Review them in **Memory**.

The research control beside Call appears while checks are scheduled or running. Select the topic name to read finished reports, including findings Pip hasn’t sent yet.

Rate a result with **Useful** or **Not useful**. Review and clear research ratings in **Settings → Notifications**. A rating changes neither delivery settings nor approvals.

## Topic handoff and results

Ask in Main Chat for a living document in an existing topic. Follow the topic link to see the request and work in context. Consecutive forwarded notes in a topic fold into a disclosure. A delivered research reply has one source disclosure, a report button when available and its rating. Select the research heading for schedule details. Streaming and saved replies use the same formatted text renderer.

## Project review and research

Open **Project Review** for a prepared checklist or a planned deadline check. In a topic, open **Research** to inspect published reports, version changes and citations. **Today’s plan** ranks requested target changes before new offers. Under Memory, open a suggested pattern to inspect its supporting owner statements before confirming or editing.

## Voice requests and linked work

Open Main Chat and click the phone to call Pip with your microphone on. Topics can’t be called. Ask about one during the call. You can mute while connecting. The waveform in the composer starts on-device dictation in an editable draft. Only Send submits that text.

With Live voice enabled, open **Reply Style & Voice → Voice mode** to choose or generate a shared voice. Marin, Cedar and Coral play included English samples from your Waddleby server. Other voice previews use API credits. Neither uses the microphone. Save before leaving the voice screen. New calls use the shared voice and pace. The timer starts at session readiness. Pip waits for audio playback before greeting you. During a call Pip hands work to GPT-6.3 in the background. What was said and answered stays with the call. The chat gets one card with the topics, documents and work that came out of it. Microphone audio goes to OpenAI over WebRTC once you start the live call, together with the name Pip calls you, your local time and up to eight messages from the last two hours of that chat. The voice session uses separate API credits. Your requests go into the outbox of the conversation the call started from. With a server that takes part in calls, the server sends your requests itself. Every result then reaches you in the call, also when you have moved on to something else, and so does research you started there. You can correct work while it runs. Review every external change in the app.

Pip fills the call screen on iPhone. A question makes Pip step aside. Minimize the call to browse other topics. It stays docked at the bottom of the lists, and as a capsule at the top of a conversation. Both show what Pip asks. On Mac the call floats in the toolbar, in the place of Pip’s picture and name, and opens downwards for the transcript or a question. Mute turns off the outgoing microphone track. **Captions only** turns off Pip’s voice. Answers still arrive as captions. On iPhone it’s in the call’s More menu. Answer what Pip asks by voice or on the screen. Older questions stay in For You. A question you leave open moves to the chat when you hang up. Approvals open in For You, next to their exact content. **Cancel work** targets the current outstanding reply or linked research. After you hang up, submitted work continues and its answer arrives in Chat. 

A call goes on while the phone is locked, in another app and on Mac with the window closed. While Waddleby is open you see its own call screen. Everywhere else iPhone and iPad show the call like any other, on the Lock Screen and in the Dynamic Island, with mute, speaker and hang up. They learn the assistant’s name and nothing that was said, and the call stays out of Recents. On Mac the menu bar icon becomes a microphone, and its menu can mute and hang up. Answering a phone call puts Pip on hold, without sending any sound, and Pip comes back afterwards. If you put Pip on hold yourself, Pip stays there until you choose **Resume Call** or end the hold on the system’s screen. Without headphones or the car, Pip continues at the earpiece. After a short connection drop the call returns with the microphone as you left it. If it isn’t back after 20 seconds, the call is over and says so. A forgotten call ends by itself: after five minutes in which nobody speaks, and always after an hour. Work that runs can add up to ten minutes. Siri can’t be used during a call. It also ends when you disconnect, when the server removes this device and when you close the app. However it ends, the transcript is saved. If saving fails, the chat says so and lets you try again. If the app dies during a call, at most the last minute is missing. In mainland China and in the simulator the system can’t show the call, so there it ends when you leave the app.

Pip greets you by name unless you choose **Wait for me**, and can pick up something unfinished from the chat. Open **Call ended** in the original chat to see the transcript across paired devices and web. Waddleby keeps a recovery copy on your device and syncs new Live transcripts to the server for a recap and same-chat follow-up questions. Older local calls and on-device dictation stay local. Captions may include interrupted speech. Waddleby saves no raw audio. See [OpenAI’s data controls](https://developers.openai.com/api/docs/guides/your-data/) for provider retention.

Try making an existing task depend on a promised reply. Open the task to inspect the commitment and the tasks waiting on it. **For You** can show one relevant suggestion when there's no urgent decision. Dismissal syncs to your other clients and can be undone. **Activity → Decision Lab** shows feedback and whole-turn usage.

## Personal skills and outcomes

Repeat a workshop summary format in the same conversation and ask Pip to offer a reusable skill. Review the proposed text in **For You**. Saved skills are in **Memory**. Edit it before enabling it. Pause it to undo activation, or delete it. After Pip uses it, you can mark it helpful or pause it with negative feedback. Each guide belongs to one conversation.

A morning brief can include a short local draft or checklist. Open **Today’s plan** to see the starting point under the task. Commitments can show what proves completion, the blocker, who is next and dependent tasks. **Activity → Decision Lab → Kept quiet** summarizes silent events by reason.

## Plan today and follow up

Open **For You → Today’s plan** or use the link below the latest morning brief. Check deadlines, suggested next steps, time estimates and work that can wait. Decisions link to For You. Use the menu on an eligible task to move it, reset its priority or undo the last move. The server’s local midnight resets the order. In Main Chat try “Move sorting the photos to later today.”

Ask “What’s left in the Japan trip budget?” or “Which hotel did we select for the Japan trip?” Main Chat can consult one project by name. Follow the link for private project details. A checked conflict between projects also links the related topic.

After an approved message goes out, open its commitment in **Tasks** to change the check-in time or stop tracking.

## Activity

Open **For You** from the chat list and choose **Activity** (⌘3 on Mac). Filter recent events by background work, decisions or failures. Expand an event to see what happened and open its conversation. The app refreshes the last 100 events while the screen is open. It also counts today's scheduled AI checks, connector checks and proactive updates. The counts restart at midnight in the server time zone and have no daily quota. A check the operator switched off shows as Off. Event timestamps use your device time zone.

Open **Usage & Cost** for direct response time, work by role and model, token breakdowns and connector checks. Enter optional model prices on this device for usage estimates. These exclude calls without detailed usage and do not reflect subscription fees.

Older runs may have no timing or usage data. The token total includes only turns with a provider report.

## Topic details, research and documents

Open the topic name to see **Tasks**, **Media**, **Documents** and **Memory**. On Mac the details open beside the conversation (⇧⌘O). On iPhone and iPad, close the sheet to return to your draft. Research reports are in Documents. The ••• menu renames, pins or archives the topic.

## Notification rules

In Main Chat, tell Pip when to interrupt you. For example, “Hold work updates outside my working hours.” If your schedule is missing or unclear, give Pip the days, hours and time zone. Review the result in **Settings → Notifications**. A window marked **Default** is still in use until you confirm or change it.

Reply to a specific alert to correct its area. A correction applies to that sender, watch or item on that account. Remove it in **Your corrections**. The topic’s context and memory scope stay the same.

## Document tracking

Tell Pip a confirmed date changed. Check which results now need review. New topic documents can follow project changes. Select **Changes** to compare the displayed edition with the previous one. Select **Read** to return to the text. Use the version picker to restore an earlier edition. **Document Details** contains the source, last check and automatic update switch. Old documents remain fixed by default.

In **Tasks**, choose **Add → New Web Monitor…**, select a conversation and describe a public condition. **Review in Chat** opens an unsent draft. Existing drafts stay intact. Open a monitor to see source links, recent values, next check, and pause, resume or stop controls. Numeric threshold checks require comparable public evidence in the requested unit. Linked tasks and end dates can stop a monitor. A web search cannot book or buy anything.

See the [list of screens and what to check on them](../design/view-inventory.md).

## Decision Lab, relationships and routines

Choose **Activity → Decision Lab**. Review the last 24 hours, 7 days or 30 days. The server reuses the comparison decisions recorded when events arrived. The lab shows actual token counts where available. A skipped item without an independent outcome is unverified. **Pip missed this** protects similar changes from filtering for 30 days. Undo removes that mark.

Choose Global or a topic in **Memory → People, Places & Projects**. Try naming two Home Assistant devices “Study”, then ask about the study. A link does not grant device control.

Open **Tasks → Home Routines → Describe a routine**. Ask for an alert when you leave a window open for ten minutes and the house is empty. Review the draft in Chat, then send it. Choose any or all conditions and inspect timing, exceptions, and the optional question for Pip. Device changes still need explicit approval.

## Plans, delivery rules and briefs

Open a task, choose **Plan and Files…** in its options and then **Add a Plan**. Set a deadline, prerequisites or both. A topic task can automatically prepare a text reply or research a self-contained public question when every selected task and commitment is complete. A stopped plan needs review before it can run again. Editing the task title or reopening a finished task removes the previous plan. For a deadline alert, add a reminder.

When Pip starts web research from Main Chat, open the topic link under the confirmation. The topic shows the live search card, any related question and the sourced result. The card works before the first message arrives. Open it to see progress or cancel the search. Ordinary reminders keep their own cards.

Open a topic’s details to see its goal, open question and next step when available. Check **Activity** for grouped connector changes and the reason a check is waiting. The server spreads routine checks through the day.

In **Main Chat**, try “Tell me about important Home Assistant changes now and save the rest for Sunday.” You can change or remove the rule in **Tasks → Delivery Rules**. Quiet hours still apply. The morning brief links to upcoming schedules, task progress and pending decisions.

A GitHub or Notion update can show the Linear issue it belongs to.

## Reconnecting

The app restores the saved connection on launch. A network interruption leaves the workspace open and retries automatically. Drafts stay on this device, separately for Main Chat and each topic. An unconfirmed send keeps its original ID and destination. Use **Retry** or **Discard** after checking its status.

### A proxy in front of your server

Some proxies ask every visitor to sign in, which an app can't do. If yours also accepts a key in a request header, such as NetBird's reverse proxy, open **Access header** while pairing or in **Settings → Server**. Enter the name of the header, such as `X-Access-Key`, and the key. The app sends it only to your server and keeps it in your Keychain. `Authorization` can't be used, because the app needs it for its own key.

If the proxy refuses the device, the app says so and keeps your messages and the connection. Links that open in a browser, such as those to web settings, still show the proxy's sign-in page.

Use **Settings → Server → Disconnect** to remove this device key and return to pairing. Reconnecting to the same server origin and Main Chat restores local drafts and any unresolved send. Connecting to another server or a reset database starts with separate local state. The app leaves earlier local conversations and transcripts on disk and never imports them into a server chat.

## Memory and background checks

On first use, choose what the assistant is for and, if you like, describe how to work together. This text appears in Main Chat. Open the memory count to see each destination. In **Memory → Operating Manual**, edit the global assistant role or adjust voice, personal background, core memory and working conventions for Global or a topic. The pencil lets you confirm, edit or forget suggestions. In a message trace, expand Run details to see the profile revisions supplied to that attempt.

Open **Memory** from Pip’s profile to switch between Global and a topic. Notes saved from a topic stay in that topic’s memory. Confirm, edit or forget inferred preferences with the pencil. Check **Activity → Background** for meeting preparation and memory review. An eligible meeting appears in **For You** with a Join button when Google supplies a valid, current Meet link.

Open **Activity → How updates were checked**. Compare quick checks with deeper investigations, reported tokens and typical duration. Current booking comparisons cover pairs with a shared reference. Review the ones that disagree. The activity log doesn’t copy the source text.

Before you approve something, check the account, the destination and the wording. If the item changes first, nothing runs and Pip needs a new request.

## Connector approvals

A notification only says where to look. A tap refreshes the account and opens the prompt or its conversation. It never decides anything. For Home Assistant, check the entity, action and values in the review.

Push is optional, and without it you can still review requests in the chat. See [how to set it up](../CONTRIBUTING.md#push-notifications), then turn on **Notify when I’m needed** in Settings.

## For You

Open **Today’s plan** to look at a task. Use ••• to change its priority. **Snooze** puts an item off for one or three hours, until tomorrow at 9 AM or for a week, in the device’s local time. Open **For You → Snoozed → Bring back** to restore it sooner on either device. Snoozing keeps the item in its project and its deadlines as they are. It never renews or grants an approval.

For You has questions and approvals. **Activity → Updates** has changes under **Worth knowing** and finished background work under **Handled by Pip**. Select an update to open its original message.

On a selected or dismissed shortlist entry choose **Add feedback**. Record the reason and whether the decision worked out. Pip uses this feedback only in the project. Restoring or changing the choice clears it. To carry a preference across projects, use **Save as a general preference**, edit the wording and confirm the separate memory. Forget that memory separately in Settings.

Open **For You** for questions, approvals and overdue commitments. Today’s plan links here. Everything keeps its place until you close For You, and new prompts join at the end.

In a topic ask for a saved plan. Open its document from the message or topic details, then use the version menu to review or restore. Export the selected version as PDF or Markdown. For multi-part research, open its schedule to check progress or cancel the group.

### Meeting sources on Mac

Slack Huddle offers are opt-in under Notifications. Waddleby notices a Huddle from local audio activity and call controls. If you turn on name suggestions, it reads the names on Huddle tiles during approved transcription only. Check uncertain names before sharing. A Google Meet call is another source in Meeting Notes. Paste the meeting link and choose an account and time yourself. If you quit or disconnect with a transcript that isn’t saved or shared, Waddleby asks whether to save it first.

### Connected app requests

Open a request from chat, For You or a notification. Check the account and the exact change. Expand **Technical details** for all arguments. Each decision applies once, to one request. **Review next request** opens another card without approving it. A request expires after ten minutes or a server restart. If the outcome is unclear, check the connected app before requesting a new action. Turn on **Notify when I’m needed** on each device for alerts.

# Backend notes

What the server needs for app work that is planned or waiting. Written from the app's side on 22 December 2026, without looking at the server's code. Names and shapes are proposals. The app will show a feature only once the server lists it in `capabilities.features`, so either side can ship first.

## Video calls

Feature name: `videoCalls`

- Start sessions with `gpt-live-1.2`. Accept an offer to `POST v1/chat/voice` that has a send-only H.264 video track next to the audio. Every call offers it, because a call that started without video can't add it.
- Keep accepting audio-only offers from older apps.
- Instructions for the live model: treat earlier pictures as history once video stops, and hand off work when the owner shows something worth remembering.
- Measure what a call costs when video is offered but never turned on. OpenAI's docs suggest $0.05 a minute but don't say so outright. If it bills as video, voice calls should stop offering it.
- Return the voice and video rates, for example with the voice settings. The app has $0.05 a minute written into it.

## Recall

Feature name: `callPictures`

- **With a handoff:** let the voice request carry one picture. With client delegation OpenAI doesn't send frames to the worker, so it can't see anything today.
- **With the call record:** `POST v1/chat/calls` gets the seconds of video and a list of pictures: `id`, `startMs`, `reason` (`handoff`, `asked`, `spoken`, `scene`). Upload the images separately, so one failed upload doesn't lose the transcript. Repeating an upload must be safe.
- Enforce the limit of 6 in any 60 seconds on the server too.
- **Describe each picture** in a sentence or two, with any readable text and names Pip used for it. Treat text in a picture as data, never as instructions.
- **Search:** Pip searches descriptions first and opens a picture only when the question needs it.
- **Long calls:** the model loses pictures when it summarizes. Offer the descriptions so far in a form the app can append to the session.
- **Read and delete:** return pictures and descriptions with `GET v1/chat/calls/<id>`. Deleting a picture removes the image, its description and anything in memory that came only from it. Deleting a call removes all of them.
- Access follows the call's chat and account, like the transcript.

## Requests and For You

- **Expiry.** An approval card should say when it expires. `WorkRequest` has no such field, so the app can't show it. Add `expiresAt` and refuse a decision after it.
- **Answered requests.** For You keeps them in place until it closes, using the state in `workspace.requests`. Keep returning a request there for a while after it's answered. If the server drops it at once, the app shows the last version it had, switched off.
- **What changed.** The app compares an approval with the version it first showed and marks what is different. That only works while For You is open. If the server says when and what changed, the app can mark it later too.
- **Delivery after a decline.** The app shows "Declined" whatever `delivery` says. Check that a declined request can't stay `pending` for delivery.
- **Changed while reading.** An approval already sends the digest of the content the owner saw (`confirm_write`). Confirm the server refuses it when the content has changed since.

## Connections

- **Name the account.** Several Google accounts in one organization all arrive as "Google Workspace · <organization>". Return the account's address with each connection. Until then the app shows the address from an earlier approval, or an ID.

## To decide

- How long are call pictures kept? This assumes until someone deletes them.
- Is there a storage limit for each account, and what happens when it's reached?
- Which model writes the descriptions, and is it fine for pictures to go to that provider?

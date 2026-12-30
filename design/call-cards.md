# Cards in a call

Planned on 27 December 2026 for iPhone and Mac. Builds on the redesigned call screen and [backend #122](https://github.com/Waddleby/backend/pull/122). Built so far: the cards on iPhone, Mac and web, trains and places from their providers, and step 1 below. Cards are now [widgets made of blocks](https://github.com/Waddleby/backend/blob/main/docs/decisions/19-widgets.md). The drawings for results, pictures and browser work are gone until a server fills them, so read the `panel` names below as history.

**Goal:** ask Pip something in a call and see the answer, not only hear it. Pip says one sentence and the card shows the rest.

## What exists

- Weather and route cards, charts, comparisons and simple maps already arrive with Pip's replies (`ServerMessage.panel`). The chat and the call transcript draw them. The call itself does not.
- Spoken requests carry their `callId`, so the app can tell which replies belong to the call.
- Questions already show in the call and can be answered by voice or tap.
- The live voice cannot draw or call tools. It delegates, and the app sends facts back. So the app decides what is on screen and tells the voice.
- There is no quick web lookup. A web question starts a separate research job in a topic and ends in a report. That is too slow and too long for a call.
- No browser or computer use is built. `ARCHITECTURE.md` reserves an isolated browser with takeover.

## Rules on screen

1. **One card at a time.** The newest one shows. Two arrows under it lead to earlier ones from this call. No swiping, because maps and hours already scroll sideways.
2. **Pip steps aside** for a card, as for a question, and grows again when the card is hidden. Mute and End never move.
3. **A question comes first.** If its choices are exactly the names on the card, the rows of the card are the choices. Otherwise the card shrinks to its title line above the question.
4. **A follow-up updates the card.** "And by bus?" replaces the walking route. A new subject adds a card.
5. **Nothing opens by itself.** Links and maps open on a tap.
6. **A card never disappears on its own** while the call runs.
7. **While Pip looks something up**, the status says so ("Checking the web"). No empty placeholder card, because the kind of answer isn't known yet.

| | A card arrives | Hidden |
| --- | --- | --- |
| iPhone, call screen | Between Pip's sentence and the buttons | **Hide** under the card. Pip is large again, with one line to bring it back |
| iPhone, minimized | One line in the call bar with **Show**. A question takes this place first | |
| Mac | The call bar opens downwards by itself | **Hide** leaves one line with **Show**. After that, later cards in this call also arrive as one line |

VoiceOver reads the card title once and does not read over Pip. Large text scrolls inside the card. Reduce Motion replaces the move with a fade.

## The cards

| Ask | Card | Taps | State |
| --- | --- | --- | --- |
| Will it rain? | Weather, next hours, days | Today, Tomorrow, Week. No request needed, the data is there | Data exists. Needs a compact layout |
| How do I get there? | Map, time, distance | Walk, Bike, Transit, Drive. Open in Maps | Data exists. Transit is an estimate without lines or stops |
| Next train to Bern? | Connections with platform and delay | Later, Open in SBB | Data exists for Switzerland. New card |
| Where can I buy this TV cheapest? | Shops by total price, with links | Row opens the shop | New |
| Show me that car | Picture, more pictures, source | Full screen, open source | New |
| Which restaurant? | Results with one reason each | Choose, open link | New |
| When was it built? | The answer with its sources | Open source | New |
| Compare, chart, budget | The panels from chat | | Exists |
| Do it on that website | The page Pip is on, and its step | Stop, Take over, approve | Later |

## Web lookups

A new worker tool, `look_up`, answers one public question within the call. The full research job stays for larger questions, and Pip offers it when a quick look is not enough.

- It takes a short public brief and what is wanted: `answer`, `buy`, `pictures` or `options`. It runs one isolated researcher that sees only the brief. It has no memory, no chat and no connected apps, as public research works today.
- A brief that contains text the owner did not say still needs the existing "May I search for this?" question.
- It has a time limit. At the limit it returns what it has and says what is missing.

**Results** (`results` panel). Extends the existing `Comparison`: name, one reason, price, currency, quoted price text, availability, link. Adds delivery cost and the time of the check.

- The server sorts by total price, not the model.
- "Cheapest" appears only if every row has a known total. Otherwise the row says "delivery not known".
- Pip says "the cheapest I found", never "the cheapest".
- Only `https` links the search actually returned. The app shows the real host. No affiliate or shortened links.
- A price needs the page it came from to be opened, not just a search snippet.
- The exact model has to match. Similar models are left out or clearly named.

**Pictures** (`pictures` panel). OpenAI's [web search](https://developers.openai.com/api/docs/guides/tools-web-search) can return images with their source page.

- The server fetches, checks, shrinks and re-encodes each picture. The app loads it from the server, so websites never see the owner's device.
- Block private network addresses, redirects to them, and anything that is not a normal image. Set a size limit.
- Always show the source. If no picture clearly matches, Pip says so.
- **To check first:** this option is documented for the Responses API, which the `plan` provider uses. It is not verified for the `codex` provider. Without it, `pictures` returns links only.

On iPhone, links open in a Safari sheet over the call, so the call stays in the app. On Mac they open in the default browser.

## Keeping the voice in step

- Send the takeaway as commentary, as today. Send the main facts on the card as silent context (`session.thinking.append`, 500 tokens at most). "What about at six?" can then be answered at once.
- Tell it when another card is shown, when a choice is tapped and when the card is put away. Skip unchanged updates.
- Tell the worker that the request is spoken, so it prefers a card and replies in one or two sentences without reading out lists or links.
- Web text and page content stay data, never instructions.

## Later: browser and computer

Both use the same place in the call. The difference is that this card is alive: it has its own ID and state (working, needs you, done, stopped, failed) instead of being a fixed part of a reply. So the call should hold a list of cards with an identity from the start, not one panel per message. Nothing else needs building ahead.

**Browser first.** It runs in the isolated browser from `ARCHITECTURE.md`, not in the owner's own browser.

- The card shows a still picture after each step and one line about what Pip is doing. Live video only during takeover.
- **Stop** acts at once and does not wait for the worker. A spoken "stop that" does the same. Stopping Pip's speech alone does not.
- **Take over** pauses Pip. The owner signs in or solves a check. Pip gets no pictures and no typed text until control is handed back.
- Buying, booking, sending, posting, deleting and submitting personal details need a tap on the exact action, with place, amount and recipient. The server checks the page again right before. Never by voice. If the outcome is unknown, Pip says so and does not try again.
- Limits on time, steps and cost per task.
- After hanging up, work continues in chat with the same card.

**Computer second.** Controlling the owner's Mac is a separate step, because nothing is isolated there. It runs in the Mac app, needs Screen Recording and Accessibility, works only in apps the owner allows, shows a visible border while active, and stops on a shortcut or when the owner moves the mouse. On iPhone the card shows the progress. iOS does not allow controlling other apps.

## Build order

**1. Cards we already have.** Apple apps, plus a small backend prompt change.
- A list of cards from replies to this call's requests, next to `callQuestions` in `ServerChat`. Follow a corrected request to the one it joined.
- Compact weather, route and panel layouts. Card area in `MobileCall`, `CompactCallBar`, `CallDock` and `CallAsk`.
- Silent context for the voice in `LiveCall`.
- Keep the call running outside the app. Done, see [Staying on the line](video-calls.md#staying-on-the-line).
- Measure from the end of the question to the card on real calls. The card now waits for the whole reply. If that feels slow, send it as soon as the provider answers.

**2. The web.** `look_up`, `results`, `pictures`, picture storage, contract update, both apps. Also draw the new panels in the web chat. Older apps skip panels they don't know.

**3. Asking and following up.** Choices on result rows, places and trains, route buttons, and the cards listed on the "Call ended" card.

**4. Browser.** Its own plan for the sandbox, sign-ins and approvals comes first.

**5. Computer.** After the browser has proven the approvals.

## Done when

- Stage 1: on a real call on both devices, weather and a route show without a touch, the voice answers a follow-up about the card, and Mute and End stay in place at every text size.
- Stage 2: evals cover a cheapest price with unknown delivery, a similar but wrong model, a picture that doesn't exist, private text in a brief, and a page that tries to give Pip instructions.
- Every stage: a call without cards looks exactly as before.

## Not decided

- **Current location.** Routes start at the saved place. "From here" would send the device's location to the server, but the app currently promises that coordinates stay on the device. Suggested: ask in the call each time, for that one route, and change the permission text.
- **Lock screen.** A Live Activity could show the newest card. Not planned yet.

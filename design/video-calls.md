# Voice and video calls

Planned with GPT-Live-1.2. Checked against OpenAI's docs on 22 December 2026. The call screen is ready for video. The camera, the server and recall are not built, so the app shows nothing about video yet: `LiveCall.sendsVideo` is false.

## Decided

- Voice and video are separate ways to call. Voice is the default. Either becomes the other during the call.
- Pip can recall what it was shown, also after the call.
- Pip sees the owner's camera and never sends a picture. Pip stays the bird.

## How it works on screen

| | From Apple's apps | Here |
| --- | --- | --- |
| Start | Messages: the call button offers Audio or Video | Tap for voice. Hold for Voice call or Video call |
| Voice | Phone: large caller, timer, labeled round buttons, one adds video | Pip, timer and captions, with a Video button in the row |
| Video | FaceTime: the picture fills the space, a tile in the corner, flip on the picture | The picture fills the reading side. Pip is the tile, with the caption in a bubble beside it |
| Live signs | Green camera, orange microphone | The same |

- The buttons and the question stay where they are when voice becomes video.
- The row is Speaker, Video, Mute and End, as people know it from Phone. Speaker opens the system’s list of outputs. Captions only, which turns off Pip’s voice, is in the More menu.
- On a propped iPhone Duo the picture stands up and the controls lie flat. With little room, such as next to an item, the picture is a small tile beside Pip.
- Leaving the call screen stops video, because only that screen shows the picture. The microphone stays on, and video stays off until someone turns it on again.
- Video starts with the back camera, because people mostly use it to show Pip something.

## Staying on the line

Checked against OpenAI's and Apple's docs on 29 December 2026.

- **Our screen inside, the system's outside.** While the app is open it shows its own screen. Everywhere else CallKit shows the call: Lock Screen, Dynamic Island and next to phone calls. `SystemCall` registers it. If the system can't show it, the call ends when the app leaves the screen, so a microphone is never on unseen.
- **Pip never rings.** Only the owner starts a call, in the app. There is no push and no entry in Recents. The system learns the name. CallKit takes pictures only from Contacts, so it shows Pip as a small symbol.
- **CallKit, not LiveCommunicationKit.** Apple describes the newer one as the same [without the phone interface](https://developer.apple.com/forums/thread/774784), for apps that may not use CallKit. Sound in the background alone is not enough either: any phone call would end Pip's.
- **No Siri.** On an iPhone, Siri came up during a call without CallKit and not with it, with the same sound settings. So iOS treats Pip’s call like a phone call there. We found no page of Apple’s that says so.
- **App Review is not settled.** Apple says communication apps can use CallKit and that it [can't be used for any other purpose](https://developer.apple.com/forums/thread/816408). Nothing we found says whether a call with an assistant counts. It matters only for the App Store. Mainland China excludes CallKit.
- **The owner owns the microphone.** `LiveCall.micOn` is what the owner chose. A drop, a phone call or Siri never change it, and `applyAudio` is the only place that opens the microphone. Mute on the system's screen goes there, and mute in the app is told to the system from there. On hold it is off.
- **`SystemCallRules` decides what the system's mute and hold mean.** iOS repeats every mute change from the app once more under another ID, so that many "on" are ignored and "off" always counts. Pip comes back alone only from a hold that another call caused.
- **Only a real end hangs up.** That is `session.closed`, a closed connection, or 20 seconds without one. OpenAI sends other errors [without ending the session](https://developers.openai.com/api/docs/guides/live-conversations#handle-moderation). The log gets their code and never their text.
- **One session.** OpenAI describes no way back into a session, so the same connection has to recover. WebRTC may switch networks for that. A replacement session is a later step. It costs a new start, and the server first has to accept a second session for the same call and give it what was said.
- **Limits.** Five silent minutes, or one hour. Work that really runs adds up to ten minutes, and only while the server answers. A television nearby counts as talk, so silence alone is not enough.

## What the model does

- Video has to be in the first WebRTC offer, as a send-only H.264 track. Offering it does not open the camera. So every call offers it, and voice calls can switch later.
- OpenAI adds $0.02 a minute while the caller shares video, on top of $0.05. The docs don't say outright that an offered but unused track is free. Measure it with a test call.
- The model has to be told when video starts and stops, or it treats the last picture as current.
- It samples frames. It can miss quick movements and misread small text.
- It forgets pictures when it summarizes a long call. With client delegation, which Waddleby uses, the background worker never gets pictures unless the app sends them.

Sources: [model](https://developers.openai.com/api/docs/models/gpt-live-1.2), [WebRTC](https://developers.openai.com/api/docs/guides/voice-webrtc), [sessions](https://developers.openai.com/api/docs/guides/live-conversations), [delegation](https://developers.openai.com/api/docs/guides/live-delegation?delegation-mode=client), [cost](https://developers.openai.com/api/docs/guides/voice-latency-cost).

## Recall

Decided on 22 December 2026: keep up to 6 pictures a minute, choose the important ones as the call goes, and keep a description of each. No video is recorded.

The app chooses, because only the app has every frame:

1. While video is on, look at about one frame a second on the device. Skip blurred frames and frames that look like the last one kept.
2. Rank what is left:
   - **Always:** Pip hands off work, or someone asks Pip to look at or remember something.
   - **High:** the owner has just finished speaking about what is in view.
   - **Normal:** a new scene that holds still, or readable text that wasn't there before.
3. Keep at most 6 in any 60 seconds. When it's full, a more important picture replaces the least important one from that minute. A quiet minute can keep none.
4. Send the newest picture with work Pip hands off. Send the rest with the call record.

The server describes them, stores both, and gives descriptions back to the live model in a long call. Call details show the pictures under "What Pip saw". Deleting one deletes its description too.

Say it before the first video call: "Pip sees what your camera shows and keeps some pictures to recall later. You can delete them in the call details."

At roughly 200 KB a picture, the limit is about 1.2 MB a minute or 70 MB an hour. Most calls should stay well below it.

## Still to build in the app

1. `LivePeer`: add the track before the offer, capture, and replace the track. `CallPicture` shows the capture. The WebRTC package has both parts.
2. `LiveCall.setVideo` and `flipCamera`: permission on first use, start and stop capture, tell the model. On iPhone Duo the camera in use can face the other way after folding.
3. Choosing pictures, as above, and "What Pip saw" in the call details.
4. Camera permission text, which only mentions pairing codes today. Check the Mac entitlements too.
5. The cost estimate in the call recap, and the README's list of what a call keeps.
6. Mac: the call is a bar, so the picture needs a place in its transcript panel, and its call button a Video call item.

Server work is in [backend-notes.md](backend-notes.md).

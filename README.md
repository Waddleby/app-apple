# Waddleby for iPhone, iPad and Mac

[Waddleby](https://waddleby.app/) is a personal assistant that runs on your own server. The assistant is called Pip. You chat with Pip, and Pip can watch your mail and calendar, keep track of tasks and prepare replies. Nothing goes out in your name until you approve it.

This repository contains the native apps, written in SwiftUI. They need a Waddleby server. The other parts are the [backend](https://github.com/Waddleby/backend), the [web app](https://github.com/Waddleby/app-web) and the [website](https://github.com/Waddleby/website) with the guides.

<p>
  <img src="docs/images/ipad.png" width="72%" alt="The app on an iPad. On the left the list of chats, on the right a topic about a trip to Japan in which Pip asks which area to stay in">
  <img src="docs/images/iphone.png" width="24%" alt="The app on an iPhone. It asks whether Pip may add an event to the calendar and shows its exact content">
</p>

*All names, messages and appointments in the pictures are made up.*

## What the apps do

- **Chat** with Pip in Main Chat and in topics, with images and files.
- **Approve or decline** what Pip wants to do in your accounts. You see the exact content first.
- **Follow tasks**, research and jobs in the shared browser, and stop them.
- **Call Pip** if your server has live voice.
- **Read the newest messages** of Main Chat while you are offline.

The [guide](docs/guide.md) describes every screen.

## Requirements

| For | You need |
| --- | --- |
| Building | A Mac with Apple silicon and Xcode 27.3 |
| Running | iOS or iPadOS 27.1, or macOS 27.0, or newer |
| Using the app | A Waddleby server, v0.1.0-beta.15 or later, that your device reaches over HTTPS |
| An iPhone or iPad | An Apple account in Xcode. A free one works, but without push notifications |

There is no download yet, so you build the app yourself.

## Build and run

```sh
git clone https://github.com/Waddleby/app-apple.git
cd app-apple
```

**In a simulator or on this Mac, without an Apple account.** This builds both apps.

```sh
sh build-local.sh
open build/Mac/Waddleby.app
```

The simulator app is `build/Simulator/Waddleby.app`. Drag it onto a running simulator to install it. To build only one of them, add `macosx` or `iphonesimulator`.

**On your iPhone or iPad, or from Xcode.** The project is set up for the team that maintains it, so tell it who you are first. Create a file named `Signing.local.xcconfig` next to `Signing.xcconfig`:

```
DEVELOPMENT_TEAM = YOURTEAMID
PRODUCT_BUNDLE_IDENTIFIER = com.example.waddleby
```

Choose an identifier that nobody else uses. Your team ID is on the [membership page](https://developer.apple.com/account#MembershipDetailsCard) of your Apple account. With a free account, add the line `CODE_SIGN_ENTITLEMENTS =` as well. Git ignores this file. Don't choose a team under Signing & Capabilities, because Xcode then changes the project file.

Then open `Waddleby.xcodeproj`, select the Waddleby scheme and your device, and run.

Xcode downloads one library, WebRTC for calls, and checks it against a fixed checksum.

## Try it without a server

```sh
python3 Tests/ReviewServer.py
```

This starts a small server with a made-up workspace on your Mac. Paste the line it prints into **Pair device** in the simulator or the Mac app. It forgets everything when it stops. It has no voice, connected accounts or push notifications.

## Connect to your server

1. [Install Waddleby](https://waddleby.app/docs/) and finish the setup on your server's web page.
2. Give the server an HTTPS address that your devices can reach. The backend describes this in [HTTPS with Caddy](https://github.com/Waddleby/backend/blob/main/deploy/web.md#https-with-caddy). If you use Caddy's private certificate authority, install its root certificate on each device and trust it there.
3. In the web page, open **Settings → Devices → Pair device** and create a code. It works once and for five minutes.
4. In the app, scan the QR code or paste the text. Check that the address is your server, then connect. If a proxy in front of your server asks for a key, enter it under [Access header](docs/guide.md#a-proxy-in-front-of-your-server).

Each device gets its own key, which stays in its Keychain. To disconnect a device, use **Settings → Server → Disconnect** in the app or **Settings → Devices** on the web page.

## How it is built

- There is one Xcode target for all three platforms, in Swift 6.
- The app gets everything about your chats and tasks from your server, over a WebSocket and with HTTP as a fallback. The server decides what is allowed, what an approval covers and what a connected account may do. The app shows that and sends your answer.
- Unsent messages and drafts are saved on the device. A message keeps its ID when the app sends it again, so it can't arrive twice.
- In a call, sound goes directly between the app and OpenAI over WebRTC. Your server starts the call. Dictation runs on the device.
- WebRTC is the only library that isn't part of the system.

The app code is in `Sources`, with one folder for each feature, such as `Conversation`, `Calls` or `Projects`. Three folders are for all of them: `App` has the entry point, navigation and pairing, `Server` the client that talks to your server, and `Shared` the building blocks that several features use. `Server` has no views and compiles on its own, because the server's tests use it too.

The checks are in `Tests`. Notes about the design and a [map of the code](design/swiftui-structure.md) are in [design](design/README.md).

## Contribute

[CONTRIBUTING.md](CONTRIBUTING.md) explains the checks, push notifications and pull requests. Report security problems [privately](SECURITY.md).

## License

The original code is licensed under the [Apache License 2.0](LICENSE). [NOTICE](NOTICE) lists the third-party parts.

The license does not cover our artwork: Pip, the app icons, the logo, and our own pictures and screenshots. Here that is the three `.icon` folders and `Previews.xcassets` in `Sources`, everything in `docs/images`, and the drawing of Pip in `Sources/Assistant/Companion.swift`. All rights to it are reserved. You may use it unchanged to build, run, contribute to and pass on Waddleby itself, including its container images. You may not use it for another product, or to make a changed version look like the official Waddleby.

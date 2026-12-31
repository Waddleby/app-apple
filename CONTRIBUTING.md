# Contributing

Report security problems [privately](SECURITY.md), not in an issue. Our [code of conduct](CODE_OF_CONDUCT.md) applies everywhere in the project.

## Before you start

A small fix can go straight to a pull request. For anything larger, [open an issue](https://github.com/Waddleby/app-apple/issues/new/choose) first, so nobody works in vain. If the app needs something new from the server, change the [backend](https://github.com/Waddleby/backend) first.

Build the app as described in the [README](README.md#build-and-run). You don't need a server for most changes. `python3 Tests/ReviewServer.py` has a made-up workspace.

## Checks

```sh
python3 ci.py
```

This is the check for each change. It builds the Mac app and runs the checks inside it, with their own bundle identifier and temporary files. It opens no window, runs at low priority and needs no Apple account.

Before you ask for a review, run `python3 ci.py --pr` once. It also builds the app for iPhone and iPad. If you changed `Sources/Server`, it runs the app's client against a real server in Docker too. That needs a [backend](https://github.com/Waddleby/backend) checkout in `../backend`, or its path in `WADDLEBY_BACKEND_DIR`. Without one, `ci.py` prints `skip`.

GitHub runs everything else for each pull request: optimized builds, the checks that open windows, and a few iPhone screens in a simulator, at normal and at the largest text size (`python3 ci.py --layouts`). On your Mac that is `python3 ci.py --release`. It takes the focus, so don't type while it runs, and don't start it over SSH. Before a release we run it with the real server as well. If GitHub says that a job was not acquired by a runner, it had no free Mac. Nothing is wrong with the change, so start that job again.

Each step prints one line, and for a failure the reason and the log. The first run takes a few minutes. Later runs build only what changed, and `same` means that a step passed before with the same files and tools. All checkouts share the builds in `~/Library/Caches/waddleby-ci`, so a second run waits for the first. You can delete that folder. `python3 ci.py --clean` starts from nothing.

Add a check only if its failure means real harm that nothing else catches. [AGENTS.md](AGENTS.md) says what counts.

## Push notifications

The app works without them. To use them with your own build:

1. You need a paid Apple Developer account and your own bundle identifier in `Signing.local.xcconfig`. See the [README](README.md#build-and-run).
2. In your Apple account, turn on Push Notifications and Time Sensitive Notifications for that identifier and create a key for the Apple Push Notification service.
3. Give the key to your server. The backend explains it in [deploy/connectors.md](https://github.com/Waddleby/backend/blob/main/deploy/connectors.md). The topic is your bundle identifier. A build from Xcode uses Apple's sandbox.

## WebRTC

`Packages/CallAudio/Package.swift` names the version and its checksum. To build offline, download that archive, compare its SHA-256 checksum and unpack it to `Packages/CallAudio/WebRTC.xcframework`. If you change the version, update `ThirdPartyNotices.txt` too.

## App icons

The icons are Icon Composer files. After changing one, run `sh render-icon-previews.sh` and commit the new previews.

## Pull requests

- Fork the repository and branch from the latest `main`.
- [Sign your commits](https://docs.github.com/en/authentication/managing-commit-signature-verification/signing-commits). GitHub has to show them as verified.
- Start each commit subject and the title of the pull request with a [type](https://www.conventionalcommits.org/en/v1.0.0/), for example `fix(chat): keep the draft after a reconnect`. The types are `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `ci`, `style`, `chore` and `revert`.
- Rebase instead of merging `main` into your branch. The pull request becomes one commit with its title.
- Say what changes for the person using the app and how you tested it. Add pictures if something looks different.
- A maintainer has to start the checks for people who are new to the project.

Your contribution is licensed under the [Apache License 2.0](LICENSE), like the rest of the code.

Use made-up names, messages and addresses in code, tests and pictures. Never add real chats, pairing codes, server addresses, keys or signing files.

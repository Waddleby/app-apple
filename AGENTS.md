# Agent instructions

- Run `python3 ci.py` once a change is complete, and `python3 ci.py --pr` once before review. Someone may be working on this Mac, so start no second run or other build next to it, and don't repeat what passed.
- `python3 ci.py --release` opens windows and takes the focus. Run it only before a release and when the owner of the Mac agrees. GitHub runs it for each pull request.
- A check stays only if its failure means real harm that nothing else catches. That is: sign-in, tokens and approvals; private data on this device; lost, repeated or wrongly sent messages, drafts and files, also offline; the contract with older and newer servers; and one main path for each feature people use daily, including calls.
- `Tests/LayoutCheck.swift` keeps a few important iPhone screens readable at normal and at the largest text size. GitHub runs it. Add a screen only if people use it daily.
- Everything else goes: wording, other layout, formatting, small helpers, rare cases with little at stake and a second check for the same risk. That something was a bug once is not enough. When in doubt outside the list, leave it out.
- Extend an existing check. Wait for a state change, never for a fixed time.

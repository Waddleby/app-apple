# SwiftUI implementation notes

The [Xcode project](../Waddleby.xcodeproj) has one multiplatform Swift 6 target for macOS and iOS. Both Debug and Release start with the same connection flow. See the [run instructions](../README.md) and [screen inventory](view-inventory.md).

## Folders in Sources

| Folder | What is in it |
| --- | --- |
| `Server` | The client of the server: connection, messages, drafts and the types on the wire. It compiles without the rest of the app, because the backend tests it that way. So no views in here. |
| `App` | The entry point, navigation, pairing, notifications and what the device shares. |
| `Conversation` | Messages, the message field, attachments and the conversation list. |
| `Cards`, `Prompts` | What a message can show, and what waits for the owner. |
| `Browser`, `Calls`, `Meetings` | The shared browser, voice calls, and notes from meetings on Mac. |
| `Today`, `Work`, `Projects`, `Documents`, `Memory`, `Activity`, `Settings` | One page of the app each, with its details. |
| `Assistant` | Pip, and what the owner can change about it. |
| `Shared` | Building blocks that several folders use. |

A file goes with the feature it is for. It moves to `Shared` once a second one needs it. Xcode follows the folders, so the project file doesn’t change.

## Where to start

| Source | Responsibility |
| --- | --- |
| [WaddlebyApp](../Sources/App/WaddlebyApp.swift) | The windows and the menus of the Mac. |
| [Workspace](../Sources/App/Workspace.swift) | Show server setup or the connected workspace. Scope the subscription and sheets to the connection. The columns are in [MacColumns](../Sources/App/MacColumns.swift) and [MobileColumns](../Sources/App/MobileColumns.swift). |
| [Model](../Sources/App/Model.swift) | Restore the connection, map server topics and track navigation and assistant appearance. |
| [ServerConnection](../Sources/App/ServerConnection.swift) | Pairing and connection settings. |
| [ServerTimeline](../Sources/Conversation/ServerTimeline.swift) and [TimelineMessage](../Sources/Conversation/TimelineMessage.swift) | The list of a conversation and its position, and one message with everything that belongs to it. Research reports are in [Research](../Sources/Projects/Research.swift). |
| [ChatAPI](../Sources/Server/ChatAPI.swift) | Pairing, the socket with its fallback to HTTP, and the one way a request gets the device key. What pages read and change is in its extensions. The key itself is in [ChatAccount](../Sources/Server/ChatAccount.swift). |
| [ServerChat](../Sources/Server/ServerChat.swift) | The messages, workspace and prompts of one chat, drafts, sending and reconnecting. Its extensions only look things up. |
| [RecentMessages](../Sources/Server/RecentMessages.swift) | The newest Main Chat messages on the device, shown until the server answers. The server’s newest page decides what stays. |
| [MessageComposer](../Sources/Conversation/MessageComposer.swift) | Draft editing, attachment previews, dictation and send controls. |
| [Chat](../Sources/Conversation/Chat.swift) and [Topics](../Sources/Conversation/Topics.swift) | Reading column, topic navigation, search and details. |
| [ServerWork](../Sources/Work/ServerWork.swift), [Schedules](../Sources/Work/Schedules.swift) and [ServerMemory](../Sources/Memory/ServerMemory.swift) | Tasks, schedules and memory. |
| [Prompts](../Sources/Prompts/Prompts.swift) | Questions and approvals as rows, wherever they appear. [QuestionCard](../Sources/Prompts/QuestionCard.swift) takes an answer, [PromptPage](../Sources/Prompts/PromptPage.swift) shows all of an approval, and coding agents are in [CodingPrompts](../Sources/Prompts/CodingPrompts.swift). |
| [Preferences](../Sources/Settings/Preferences.swift) and [MacSettings](../Sources/Settings/MacSettings.swift) | Settings on iPhone and iPad, and on Mac. Mac settings follow Messages and Mail: names with colons on the left, checkboxes on the right. |
| [ActivityFeed](../Sources/Activity/ActivityFeed.swift) | What Pip did and why, with usage, cost and the Decision Lab. |
| [WorkList](../Sources/Shared/WorkList.swift) and [Cards](../Sources/Shared/Cards.swift) | The grouped cards every page uses. |
| [Library](../Sources/Documents/Library.swift) | Artifacts and Linked Apps. |
| [PageTabs](../Sources/Shared/PageTabs.swift) | The one switch between views of a page. |
| [ChatList](../Sources/Conversation/ChatList.swift) | Pins, rows and pictures in the conversation list. |
| [Beside](../Sources/App/Beside.swift) | The item next to a conversation, its sheet on small displays, and the For You, Tasks, Activity and Artifacts pages. They are a sheet on iPhone and iPad and a pane beside the chat on Mac. |
| [Companion](../Sources/Assistant/Companion.swift) | The drawing of Pip and how it moves. [Personalize](../Sources/Assistant/Personalize.swift) changes the name and the colors. |

The native client never seeds a local conversation. The test harness exercises transcript storage and speech teardown in isolation. Supplier replay data lives in Tests and is excluded from production app bundles.

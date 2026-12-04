# Hermes fork features

Added features on top of upstream that need to be maintained through any merges with upstream:

## Features
- Telegram style full page interactive swipe (with setting toggle) [55173656a, 96928db1d, 395de588a, decf4ee07, af3f8af41, af4e45a6d, 60bda3ea3, bf06067d6]
- Faster/smoother reply swipe interaction that interacts better with the page swipe. Also interacts more with trackpads/mice [f0b8ec437, d99affcf6, decf4ee07, 92d17e7b5, 9e4976f55, 4b57d5f2c, af4e45a6d]
    - Kept instead of upstream's `SwipeToReply`; adopted its RTL mirroring, growing reply icon on the revealed side, light haptic and `transactionId ?? eventId` key. A cancelled drag never sends a reply
- Use Alt+j/k/arrows to jump between chats, escape generally acts more like a back button (closes chats, images, pickers, edits etc) [3fb8e1e76, 55173656a, 9c2dd20e3, cf1910a39, ffd9eda27]
    - Inside a space, Alt+j/k follows the locally joined chats of the space and its direct subspaces in chat-list order, without a hierarchy request [dfaf7e649]
- Hide nested spaces from navigation rail [349c0db97, 42f34548c]
- Tapping on a message shows a popup instead of selecting it [789fa6efb, 50aa402ef, 304d2bc04, 281cf98b9, e3bab1225, 7f3bb0eca]
    - One popup route on every platform: stays above the keyboard at any interface scale and while the keyboard moves, keeps the input focused, closes on back and when the chat is left [cfc76e7e1]
    - Pin/edit/delete permissions are checked when the menu opens, not per message build [658553f92]
    - Message info for every message and Download for images, videos, stickers, audio and files [416709898]
- Choose whether to open stickers or emojis by default (always shows emojis when typing) [696ede3b3, 2aaafdad9]
- Built-in emoji search in chat, reaction, and default-reaction pickers
    - Supply Flutter Material and the app theme for the built-in search field
- Saved global interface scale (75–150%) in Appearance settings, with Ctrl/Cmd +/− and 0 on desktop
- Links tab in chat search with clickable URLs and jumps to the original messages
- In-chat search preserves each tab, shows cached matches immediately, and searches while typing
    - Cancellable history scans with page/time limits, cursor-cycle detection, and recoverable errors
- Chat-list search also finds message text in the active account's locally stored chats
- In-app Linux video playback using media-kit with the existing video controls
- Open live read-receipt details from message timestamps and reader avatars, including the overflow bubble
- Sticker picker stays open when typing on desktop and search grabs focus after opening [c5b472823, 812dabb4c, 9c2dd20e3]
- Add toggle to switch a chat between a group and direct chat [c2fb42020, 43723c09c]
- Some backfill options to copy the entire state locally for a faster scrolling/searching etc [d52bc0438, 02ace7168]
    - One loop for a room and for all chats, a Cancel button (Back also cancels), one backfill at a time, and timelines are always released
- j/k shortcuts for image scrolling [33c315829]
- Direct share integration for android [1b0b9854c, 98a65e87d, 24b253b30]
    - Shortcuts are refreshed only when a sync touches a shared chat, looked up by ID, and compared without the avatar bytes; one serialized publisher [b48497e04, c638d9553, 38f017122]
- Local full-text message search index (SQLCipher FTS5) fed by live syncs, push-handled events and a resumable history migration; follows edits and redactions
    - Chat-list search, the in-chat Messages tab and the Gallery/Files/Links tabs read the index first and fall back to the server
    - The Files and Links tabs share the search field: files match their name or caption, links their address, label or message text [cf7fc7af8]
    - Index results load while scrolling; once downloaded history is exhausted, "Search older messages" starts the capped server search on request
    - Cleared on logout and whenever a different account claims the database; left and forgotten rooms are removed [4c22c0edd, e6472dd4b]
    - Redacting an edit restores the original text; messages decrypted later (keys from backup or other devices) are indexed using locally stored keys only [39e58ccbe, ba42f1035]
    - CJK words, emoji and emoticons match anywhere in a message; global search pages by a stable cursor without duplicates [1e6d83361, 8c0d66520]
- Gallery cells fill the grid with 2px gaps and keep the jump-to-message button on the image; videos show a play icon and never download just for a preview [d6742532b]
- Bridged GIF videos (mautrix `fi.mau.gif`/`fi.mau.autoplay`) play inline, muted and looping when autoplay and timeline thumbnails are on; the viewer respects `fi.mau.loop` and `fi.mau.hide_controls` [8296c07e3]
    - Inline GIFs pause when scrolled away, covered by another screen or the app is in the background; temporary video files are written atomically
- Markdown tweaks [4caf7c224, 2eb0c4658, d6c5c6196]
    - Preserve literal angle brackets in outgoing inline and fenced code without double escaping
    - A `>` at the start of a line only starts a quote when followed by a space, so `>:(` stays literal (code blocks untouched)
- Sticker pack picker at the top of the sticker picker to quickly scroll to the right pack [68041b72a, 8f46b38e9, 186828702]
- Force mark a chat as read to clear stale unread counts [9c356f9bc, 425bf17b6, 82ec9503e]
- Unread chats filter in the navigation rail [306cfb829]
- Drag to reorder spaces in the navigation rail [5373d33b6]
- Open space actions from navigation rail icons [d96f91ce4]
- Sort space chats like the all chats list [e74b1a1dd]
- Reply with stickers
- Draggable divider between the chat list and chat, with automatic pane collapse and edge handles to reopen
    - Swipe-back follows single-column mode after divider collapse or window resizing without recreating the current page
    - Narrow chat-list rows hide timestamps before reducing secondary badges; loading rows and edit previews also adapt to pane width

## UI tweaks
- Nav rail resizes [8b642d768, c57b7f39d, 82352a97e, adb6b0dde, 927c18d4b]
- Added settings toggle to nav rail [42f34548c]
- Removed profile from search bar [428d066e5]
- Add back unread messages count from back button in chats [cac50a5c4]
- Remove gradient from chats [6c10736c2]
- Always show timestamps, not relative age (grouped for sequental messages) and dates [fdc1293aa, cf1910a39]
- Show sending text at the end of a group of sending messages [b8e5dc5a3]
- Darken sending message bubbles [8a47c3211]
- Attachment button is moved to the right of the input [9e5d0a91a, 8769006bf]
- Login layout spacing tweaks, was off on some devices for me [2bc689cd5]
- Animated chat filter toggle and sliding space selection indicator [8cb8dcaa1, 5080efdde]
- Compact chat input and emoji/sticker picker [059b6cc57, 393757b39]
- The navigation rail scrollbar only appears while the rail scrolls [6ea084b66]

## Optimizations
- Shared, bounded search-history cache across tabs and queries, with lazy gallery grids
- Different media caching [cfd6ce308]
- Sticker memory caching [b1ff170b8, f5d2f9951, 30d71b447]
- Load stickers per row [8f46b38e9, e0edab660]
- Load stickers at low resolution when in sticker picker [8602e0c9b]
- Sticker cache survives reopening the picker; Lottie data is prepared once per image [41e646fd7, 1261e2225]
- Unread chats are counted once per navigation rail build instead of per filter animation frame [d5d8c8cb0]
- Chat-list rows keep their contents while the divider is dragged; only the width wrappers rebuild [eace8fbad, 0cfc164df]
- Reply swipe reuses one snap-back controller [7f7b8bee0]

## Bug fixes

— Routes refresh their child when a page key is reused [bf06067d6]
- Search simplification and fixes, used to stop searching if it didn't immediately find matches for me [428d066e5, bb21fc274, fa012027e, 043189cb4]
- Search results jump better to chats, added the option for images etc as well, jumps back to search on back [f502ee2f1, 91f85acc7, fbea87461]
- Correct end-of-timeline detection and jump-to-bottom [3b1d369e0, 3c7ebffe5, b1fd9a3cb, fc5fb315b]
- Notification behavior: [335a8760a, bf2c95d51, 3e05215bb]
    - Clear notifications when a chat is opened/read [335a8760a]
    - Sync updates clear notifications for rooms whose normal unread state is clear, supporting reads on other devices [335a8760a]. Only the rooms in each sync are checked, batched per second, with a full sweep after the first sync and on resume (`ReadNotificationClearer`)
    - Don't get stuck on read receipt failure [bf2c95d51]
    - Notifications on macos (weren't working for me before) [0a00dacd4, a6d962f9b, 3e05215bb]
    - Deliver fresh notification taps when Android recreates the Activity on a retained Flutter engine
    - Kept on top of upstream's notification service (`lib/utils/notifications/`): the fork's `clearReadNotifications` replaces upstream's `cancelNotificationsOnSync` (removed); desktop listeners wait for plugin init and first sync; Linux notifications are tracked for clearing; macOS cold-start taps and time-sensitive presentation
- Clear pending Android shares after use [cb80b234b]
    - One Dart drain loop hands queued shares to the chat list; a share is completed only after it was presented, and a disposed chat list leaves it for the next one [b7ce02be8]
    - Queue fresh SEND payloads with their Direct Share destination until the UI accepts them
    - Copy granted content URIs to separate cache files and handle read failures before plugin attachment
    - Preserve shares through startup navigation; replace only the previous share picker or file preview
    - Show file previews without waiting for server-backed verification; verify when Send is pressed
    - Clear the Activity's share intent after capture and ignore shares restored from recent-apps history
    - Keep SEND/SEND_MULTIPLE content URIs out of Flutter navigation
- Restart stalled desktop sync after sleep or network loss [ec3867fab, 74398aa56, 2687eec6e]
- Prevent back swipes from the chat list to a blank page [82cd2cbc2, 957ac4394]
- Sanitize malformed UTF-16 in rail labels and avatars [8cb8dcaa1]
- Position chat context menus at the tap or click and prevent overflow [5f53eab66]
- Hide left spaces and remove stale cached spaces [cc7b0bca1, 868925a36]
- Sticker picker's last-pack spacer uses the real header height so pack jumps line up [69795a7ea]
- The extended "New chat" button uses a pill shape instead of a clipped circle [3164da164]
- Declining an invite (in-chat decline and the chat list context menu) always removes it locally once the server responds, so stale invites the server no longer has (withdrawn, or declined on another device) don't get stuck in the chat list

## Miscelanous
- Name/logo changes because I thought it looked/sounded cool [c5bdac807, 937c1e13d, 88d9c9d29, 0a4b1e85b, 079418639]
- Run the firebase notification integration by default [b4e009461, 416b7af71, d1d8d1e70]
- Regression tests for these features [bf06067d6, fc5fb315b, 335a8760a, 43723c09c, 30d71b447, e0edab660, 8602e0c9b]

# Next changes (planned, not confirmed yet)

Found out first:
- SwiftUI's scroll view and the code that moves the chat with the message box fight over the scroll position. Pin My Message
  therefore still fails at times (the message stopped halfway in the last test), and the whole chat is laid out again whenever the
  keyboard room changes: 99 ms going up and 312 ms coming down in the simulator.
- Haptics are tied to the text that arrives, not to the text that is shown.
- Why a glass button in the sidebar loses its background is not known yet.

1. Chat scrolling: a UIKit scroll view that alone decides the position. Room for the keyboard is an inset, so nothing is laid out again.
2. Message box: follows the finger past the keyboard with growing resistance, springs back when let go. "New chat" moves along.
3. Free space below the last message, so that it can be scrolled to the top and stays there. A sent message goes to the top.
4. A sent message grows out of the text in the box, as in Messages.
5. Haptics only when letters of the reply appear on screen.
6. Header: avatar and name of the assistant. No name or avatar above replies. No chat title outside the sidebar.
7. Sidebar top: profile scrolls away; search and folders hide when scrolling down and return at once when scrolling up, with blur behind all of it.
8. Sidebar bottom: assistant, statistics and settings; shrinks to a small pill with a spring while scrolling, as in Safari. No assistants button.
9. The main screen blurs with the finger as the sidebar opens.
10. The glass buttons keep their background: find the cause with a test of many quick swipes.

Order: 1 to 5, then 6, then 7 to 10. One IPA after each part.

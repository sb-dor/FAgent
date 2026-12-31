import 'dart:ui' show Size;

/// The smallest window, in which everything still has room.
const Size kMinWindowSize = Size(900, 600);

/// Height of the window's own title bar (it replaces the hidden native one).
const double kWindowTitleBarHeight = 38;

/// Space at the left of the title bar for the macOS window buttons.
const double kWindowButtonsInset = 78;

/// Width of the projects sidebar.
const double kSidebarWidth = 236;

/// From this window width on the right pane is open unless the user chose otherwise.
const double kWideWindowWidth = 1100;

/// The chat never gets narrower than this; the right pane gives way first.
const double kMinChatWidth = 320;

/// The editor never gets narrower than this.
const double kMinEditorWidth = 320;

/// Width of the Code view's explorer until the user drags it.
const double kDefaultExplorerWidth = 240;

/// Width of a draggable divider between two panes.
const double kPaneDividerWidth = 5;

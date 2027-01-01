# More of Claude Code in flarness, part 4

Date: 2026-12-31. The next small things from Claude Code Desktop, after
`2026-12-31-claude-code-parity-3-design.md`. Decided without the user, who asked to go on alone.

## Stage 1. The number of chats with news in the Dock

While flarness is in the background its icon in the Dock shows how many chats have news. News are those
of the sidebar's green dot. In the background the user looks at no chat, so the open one counts too;
its mark goes away when the window comes to the front again, but not a mark the user made. No chats, no badge. The switch of the
notifications in Settings turns the badge off as well.

The badge is one more method of the native code of the notifications. Archived chats do not count.

## Stage 2. Pinned chats

"Pin" and "Unpin" in the menu of a chat. The pinned chats of a project stand above its others, the one
pinned last first, with a pin beside the title. An archived chat loses its pin. ⌃Tab follows the order
on screen.

## Not taken

- A click on the title of the window to rename the chat: macOS moves and zooms the window there, and the
  sidebar renames in place.
- The usage of the context and the tokens: flarness has the ring under the message field.
- Editing `CLAUDE.md` from a menu: ⌘P opens it in the Code view.

## For every stage

Tests first; the full suite and `flutter analyze` before the end; texts in English and Russian; README
and `docs/PLAN.md` updated.

/// The command [text] of the message field stands for: one line after a `!`. Empty while only the
/// `!` is typed, `null` for a message.
String? shellCommandOf(String text) =>
    text.startsWith('!') && !text.contains('\n') ? text.substring(1).trim() : null;

/// [text] that the user did not type, as it goes into the message field: never a command, whatever
/// it starts with. The space is not sent.
String asPlainMessage(String text) => text.startsWith('!') ? ' $text' : text;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_code_agent/_core/constant/chat_constants.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/steady_sliver_list.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/feed_match.dart';
import 'package:flutter_code_agent/chat/widgets/chat_item_view.dart';
import 'package:flutter_code_agent/chat/widgets/read_group_row.dart';
import 'package:flutter_code_agent/chat/widgets/steps_row.dart';
import 'package:flutter_code_agent/chat/widgets/subagent_row.dart';
import 'package:flutter_code_agent/question_request/widgets/question_card.dart';
import 'package:flutter_code_agent/skills/models/chat_skills.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_feed}
/// The feed, newest at the bottom; it sticks to the bottom while new items
/// arrive (reversed list), and stays put when the user scrolled up. Runs of
/// file reads fold into one row, and so does what a subagent did; how much is folded is the user's
/// choice ([AppSettings.feedView]). When [jump] changes, the feed goes
/// to the row of [marked].
/// {@endtemplate}
class ChatFeed extends StatefulWidget {
  /// {@macro chat_feed}
  const ChatFeed({
    required this.items,
    required this.onAnswerPermission,
    this.onRejectAndSay,
    this.projectRoot,
    this.onOpenChange,
    this.onOpenLink,
    this.skills = ChatSkills.empty,
    this.onOpenSkill,
    this.keyboardRequestId,
    this.questionActions,
    this.onRestore,
    this.canRestore = false,
    this.marked,
    this.jump = 0,
    super.key,
  });

  /// Feed items, oldest first.
  final List<ChatItem> items;

  /// Answers a permission card.
  final void Function(String requestId, String optionId) onAnswerPermission;

  /// Declines a permission card and lets the user say why; `null` hides the button.
  final void Function(PermissionItem item)? onRejectAndSay;

  /// The chat's project folder; tool paths inside it are shown relative to it.
  final String? projectRoot;

  /// Called with the file's path when the user clicks an edit row; `null` keeps edit rows plain.
  final ValueChanged<String>? onOpenChange;

  /// Called with the address of a clicked link in an answer; `null` leaves links as text.
  final ValueChanged<String>? onOpenLink;

  /// The skills of the chat's project, for the line of a loaded skill.
  final ChatSkills skills;

  /// Called with the id of a skill when the user clicks the line of a loaded skill; `null` keeps
  /// the line plain.
  final ValueChanged<String>? onOpenSkill;

  /// `requestId` of the permission or question card the keys answer (the latest waiting one); only
  /// that card shows the key hints.
  final String? keyboardRequestId;

  /// Answers the question cards; `null` leaves them without buttons.
  final QuestionActions? questionActions;

  /// Brings the files back to before an item, a [TurnFilesItem] or a [RestoredFilesItem]; `null`
  /// hides the buttons.
  final ValueChanged<ChatItem>? onRestore;

  /// Whether files can be restored now: the agent of the chat does not work.
  final bool canRestore;

  /// The row the search of the chat is at; it gets a frame.
  final FeedMatch? marked;

  /// A new number makes the feed go to [marked].
  final int jump;

  @override
  State<ChatFeed> createState() => ChatFeedState();
}

/// The end of a feed: its last item, and how long that is when it is an answer.
typedef _End = ({int seq, int length});

/// The state of [ChatFeed]: the owner of the chat moves the feed with it.
class ChatFeedState extends State<ChatFeed> {
  final ScrollController _scroll = ScrollController();

  /// How far from the end the feed may be to count as being there.
  static const double _nearEnd = 120;

  /// What is left above a message the feed goes to.
  static const double _topMargin = 12;

  /// The last item there was while the end was in sight; `null` while it is.
  _End? _seenUntil;

  /// The `seq` of the messages of the user, the oldest first.
  List<int> _prompts = const <int>[];

  /// Counts the ways the feed was sent: a new one ends the one before.
  int _way = 0;

  /// The rows that exist now, by the `seq` of their entry: the list builds only what is near.
  final Map<int, BuildContext> _rows = <int, BuildContext>{};

  /// Position of each row in the list, by the `seq` of its entry.
  Map<int, int> _indexBySeq = const <int, int>{};

  @override
  void didUpdateWidget(ChatFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.marked == null) {
      // The search is over: its way ends where it is.
      if (oldWidget.marked != null) _way++;
    } else if (widget.jump != oldWidget.jump) {
      _goToMarked().ignore();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls to the marked row. How high the rows on the way are is not known before they are
  /// built, so it goes there in steps.
  Future<void> _goToMarked() =>
      _goTo(widget.marked!.seq, () => widget.marked == null ? null : _offsetOf(widget.marked!));

  /// Scrolls to the row of [seq], to where [place] says once it is built.
  Future<void> _goTo(int seq, double? Function() place) async {
    final way = ++_way;
    // More steps than any chat needs: a list that changes on the way must not hold it forever.
    for (var step = 0; step < 100; step++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || way != _way || !_scroll.hasClients) return;
      final index = _indexBySeq[seq];
      if (index == null) return;
      final position = _scroll.position;
      final to = (place() ?? position.pixels + _wayTo(index)).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      // Where it is already: the row is there, or the list has no more rows this way.
      if ((to - position.pixels).abs() < 1) return;
      position.jumpTo(to);
    }
  }

  /// The row of [seq] while it is one of the list. A row the user clicked into is kept when it is
  /// scrolled away, but then it has no place.
  RenderBox? _rowOf(int seq) {
    final row = _rows[seq]?.findRenderObject();
    if (row is! RenderBox || !row.hasSize) return null;
    for (RenderObject? above = row; above != null; above = above.parent) {
      if (above.parentData case SliverMultiBoxAdaptorParentData(:final keptAlive)) {
        return keptAlive ? null : row;
      }
    }
    return null;
  }

  /// Where the feed shows the place of [marked] in the middle; `null` while its row is not built.
  double? _offsetOf(FeedMatch marked) {
    final row = _rowOf(marked.seq);
    if (row == null) return null;
    return RenderAbstractViewport.of(row)
        .getOffsetToReveal(
          row,
          0.5,
          rect: Rect.fromLTWH(0, row.size.height * marked.position, row.size.width, 0),
        )
        .offset;
  }

  /// Shows the end of the feed.
  void goToEnd() {
    _way++;
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    // The last piece of the way is seen, however long it is.
    if (position.pixels > position.viewportDimension) position.jumpTo(position.viewportDimension);
    position
        .animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut)
        .ignore();
  }

  /// Goes to the message of the user above the one at the top of the window ([step] -1) or below it
  /// (1); from the last one down to the end.
  void goToPrompt(int step) {
    final feed = context.findRenderObject();
    if (feed is! RenderBox) return;
    // The first row in sight, and whether its beginning is cut off.
    int? first;
    var isCut = false;
    for (final seq in _rows.keys) {
      final box = _rowOf(seq);
      if (box == null || (first != null && seq > first)) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: feed).dy;
      if (top + box.size.height <= _topMargin) continue;
      first = seq;
      isCut = top < _topMargin - 1;
    }
    if (first == null) return;
    final at = first;
    final to = step < 0
        ? _prompts.where((seq) => seq < at || (isCut && seq == at)).lastOrNull
        : _prompts.where((seq) => seq > at).firstOrNull;
    if (to != null) {
      _goTo(to, () => _topOffsetOf(to)).ignore();
    } else if (step > 0) {
      goToEnd();
    }
  }

  /// Where the feed shows the beginning of the row of [seq] at its top; `null` while the row is not
  /// built.
  double? _topOffsetOf(int seq) {
    final row = _rowOf(seq);
    if (row == null) return null;
    // Reversed: the far edge of the window is its top.
    return RenderAbstractViewport.of(row).getOffsetToReveal(row, 1).offset + _topMargin;
  }

  bool _onMoved(Notification notification) {
    if (notification is ScrollNotification || notification is ScrollMetricsNotification) {
      final scheduler = SchedulerBinding.instance;
      if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        // A row that grows can end a movement while the feed is laid out.
        scheduler.addPostFrameCallback((_) => _lookWhereItIs());
      } else {
        _lookWhereItIs();
      }
    }
    return false;
  }

  void _lookWhereItIs() {
    if (!mounted) return;
    final isAway = _scroll.hasClients && _scroll.position.pixels > _nearEnd;
    if (isAway != (_seenUntil != null)) {
      setState(() => _seenUntil = isAway ? _end : null);
    }
  }

  _End get _end => switch (widget.items.lastOrNull) {
    AgentMessageItem(:final seq, :final text) => (seq: seq, length: text.length),
    final item => (seq: item?.seq ?? 0, length: 0),
  };

  /// About how far it is to the row at [index] from the built ones; at least half a window.
  double _wayTo(int index) {
    final built = <int>[
      for (final seq in _rows.keys)
        if (_rowOf(seq) != null) ?_indexBySeq[seq],
    ];
    if (built.isEmpty) return 0;
    final (first, last) = (built.reduce(math.min), built.reduce(math.max));
    final window = _scroll.position.viewportDimension;
    final rows = index > last ? index - last : index - first;
    final way = rows * window / built.length;
    return way.abs() < window / 2 ? way.sign * window / 2 : way;
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsConfigInhWidget.maybeOf(context)?.controller;
    if (settings == null) return _buildFeed(context, const AppSettings());
    // Rebuilds on any settings change; cheap, as only the visible rows are built.
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => _buildFeed(context, settings.settings),
    );
  }

  Widget _buildFeed(BuildContext context, AppSettings settings) {
    final view = settings.feedView;
    final rowPadding = settings.feedDensity == FeedDensity.compact ? 2.0 : 6.0;
    final entries = groupFeed(widget.items, view: view);
    _indexBySeq = <int, int>{
      for (var i = 0; i < entries.length; i++) entries[i].seq: entries.length - 1 - i,
    };
    _prompts = <int>[
      for (final entry in entries)
        if (entry case SingleEntry(item: UserMessageItem())) entry.seq,
    ];
    final seenUntil = _seenUntil;
    return NotificationListener<Notification>(
      onNotification: _onMoved,
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: _buildList(entries, view, rowPadding)),
          if (seenUntil != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: Center(
                child: _ToEndButton(hasNews: _end != seenUntil, onPressed: goToEnd),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildList(List<FeedEntry> entries, FeedView view, double rowPadding) => CustomScrollView(
    controller: _scroll,
    reverse: true,
    slivers: <Widget>[
      SliverPadding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        sliver: SteadySliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) => _buildRow(entries[entries.length - 1 - index], view, rowPadding),
            childCount: entries.length,
            // New items shift every index of the reversed list; map keys to their
            // new index so rows keep their state (an expanded group stays open).
            findChildIndexCallback: (key) => key is ValueKey<int> ? _indexBySeq[key.value] : null,
          ),
        ),
      ),
    ],
  );

  Widget _buildRow(FeedEntry entry, FeedView view, double rowPadding) {
    // The same outer padding as the composer, so both columns line up.
    return Padding(
      key: ValueKey<int>(entry.seq),
      padding: EdgeInsets.symmetric(horizontal: 24, vertical: rowPadding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kChatColumnWidth),
          child: _FeedRow(
            seq: entry.seq,
            rows: _rows,
            marked: entry.seq == widget.marked?.seq,
            // Another view opens and closes the rows anew.
            child: KeyedSubtree(
              key: ValueKey<FeedView>(view),
              child: _buildEntry(entry, expanded: view == FeedView.everything),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEntry(FeedEntry entry, {required bool expanded}) => switch (entry) {
    SingleEntry(:final item) => ChatItemView(
      item: item,
      expanded: expanded,
      onAnswerPermission: widget.onAnswerPermission,
      onRejectAndSay: widget.onRejectAndSay,
      projectRoot: widget.projectRoot,
      onOpenChange: widget.onOpenChange,
      onOpenLink: widget.onOpenLink,
      skills: widget.skills,
      onOpenSkill: widget.onOpenSkill,
      keyboardTarget: switch (item) {
        PermissionItem(:final requestId) ||
        QuestionItem(:final requestId) => requestId == widget.keyboardRequestId,
        _ => false,
      },
      questionActions: widget.questionActions,
      onRestore: widget.onRestore,
      canRestore: widget.canRestore,
    ),
    ReadGroupEntry(:final calls) => ReadGroupRow(calls: calls, projectRoot: widget.projectRoot),
    SubagentEntry() => SubagentRow(
      entry: entry,
      initiallyExpanded: expanded,
      entryBuilder: (step) => _buildEntry(step, expanded: expanded),
    ),
    StepsEntry() => StepsRow(
      entry: entry,
      entryBuilder: (step) => _buildEntry(step, expanded: expanded),
    ),
  };
}

/// A row that [rows] knows while it exists, with a frame when it is [marked].
class _FeedRow extends StatefulWidget {
  const _FeedRow({
    required this.seq,
    required this.rows,
    required this.marked,
    required this.child,
  });

  final int seq;
  final Map<int, BuildContext> rows;
  final bool marked;
  final Widget child;

  @override
  State<_FeedRow> createState() => _FeedRowState();
}

class _FeedRowState extends State<_FeedRow> {
  @override
  void initState() {
    super.initState();
    widget.rows[widget.seq] = context;
  }

  @override
  void dispose() {
    // A row that moved in the list is there again already.
    if (widget.rows[widget.seq] == context) widget.rows.remove(widget.seq);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    // As wide as the column: a short answer must not stand in its middle.
    fit: StackFit.passthrough,
    children: <Widget>[
      SizedBox(width: double.infinity, child: widget.child),
      if (widget.marked)
        // Around the row, not on its text.
        Positioned(
          left: -8,
          top: -4,
          right: -8,
          bottom: -4,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: context.colors.accent),
                borderRadius: BorderRadius.circular(AppRadius.medium),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Back to the end of the feed; a dot says that something came there.
class _ToEndButton extends StatelessWidget {
  const _ToEndButton({required this.hasNews, required this.onPressed});

  final bool hasNews;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: Localization.of(context).feedToEnd,
      child: Material(
        color: colors.surface,
        shape: CircleBorder(side: BorderSide(color: colors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 32,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Icon(Icons.arrow_downward, size: 16, color: colors.text),
                if (hasNews)
                  Positioned(
                    key: const ValueKey<String>('feed-news'),
                    top: 6,
                    right: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: colors.accent, shape: BoxShape.circle),
                      child: const SizedBox.square(dimension: 6),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

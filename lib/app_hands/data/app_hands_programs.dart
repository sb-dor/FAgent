/// The programs `AppHandsClient` runs in the app, as Dart source.
///
/// Two rules hold for all of them:
///
/// * A program never calls the app's own code. It sends gestures and keys through framework methods
///   given to futures, so that no frame of the program is on the stack: Flutter cannot parse such a
///   frame when it reports an error of the app.
/// * Text never goes into the source as a literal ([_text]): a `$` in it would run as code.
library;

/// The object group all the ids of the elements belong to.
const String handsObjectGroup = 'flutter_code_agent_hands';

/// Lists the screen. Answers `width`, `height` and `items`; the ids of the list before are gone.
String screenProgram() =>
    '''
$_scan
service.disposeGroup('$handsObjectGroup');
final items = scan();
final size = mainView().size;
answer({
  'width': size.width,
  'height': size.height,
  'items': <Object?>[
    for (final item in items)
      {...plain(item), if (item['element'] != null) 'id': service.toId(item['element'], '$handsObjectGroup')},
  ],
});
''';

/// What the list said of an element, for the programs that act on it: Flutter gives the element of a
/// row that went away to the next one, and the user may have been asked about the first.
typedef KnownElement = ({String id, String? kind, String? key, String text});

/// Taps the element [known]. Answers `item`, or `gone`, `changed` or `hidden`.
String tapElementProgram(KnownElement known) =>
    '''
$_scan
$_find
final item = find(${_text(known.id)});
if (item == null) return answer({'gone': true});
if (${_isOther(known)}) return answer({'changed': plain(item)});
if (item['point'] == null) return answer({'hidden': true});
answer({'item': plain(item)});
press(item['point'] as Offset, item['view'] as int);
''';

/// Taps the point [x], [y]. Answers `ok`, or `outside`.
String tapPointProgram(double x, double y) =>
    '''
$_scan
const at = Offset($x, $y);
final view = mainView();
if (!(Offset.zero & view.size).contains(at)) return answer({'outside': true});
answer({'ok': true});
press(at, view.flutterView.viewId);
''';

/// Replaces the text of the field [known], as if it was typed, and [submit]s it. Answers `ok`, or
/// `gone`, `changed`, `notField` or `readOnly`.
String enterTextProgram(KnownElement known, String text, {required bool submit}) =>
    '''
$_scan
$_find
final item = find(${_text(known.id)});
if (item == null) return answer({'gone': true});
if (${_isOther(known)}) return answer({'changed': plain(item)});
final state = item['field'] as EditableTextState?;
if (state == null) return answer({'notField': true});
if (state.widget.readOnly) return answer({'readOnly': true});
Element? inner;
void down(Element element) {
  if (inner != null) return;
  if (element.widget is LeafRenderObjectWidget || element.widget is MultiChildRenderObjectWidget) {
    inner = element;
  } else {
    element.visitChildElements(down);
  }
}
(state.context as Element).visitChildElements(down);
final value = state.textEditingValue;
// The intent goes the way of a key: formatters, onChanged and the keyboard of the phone see it.
final replace = Actions.handler<ReplaceTextIntent>(
  inner!,
  ReplaceTextIntent(
    value,
    ${_text(text)},
    TextRange(start: 0, end: value.text.length),
    SelectionChangedCause.keyboard,
  ),
);
if (replace == null) return answer({'readOnly': true});
answer({'ok': true});
scheduleMicrotask(state.requestKeyboard);
scheduleMicrotask(replace);
if ($submit) {
  final action = state.widget.textInputAction;
  Future<TextInputAction>.value(
    action == null || action == TextInputAction.newline || action == TextInputAction.unspecified
        ? TextInputAction.done
        : action,
  ).then(state.performAction);
}
''';

/// Reads the field [id]. Answers `item`, or `gone`.
String readFieldProgram(String id) =>
    '''
$_scan
$_find
final item = find(${_text(id)});
answer(item == null ? {'gone': true} : {'item': plain(item)});
''';

/// Scrolls towards [direction] (`up`, `down`, `left`, `right`) by [distance], or by most of what is
/// seen: the widest scroll view that still has room there, or the one around the element [id].
///
/// With [until] it scrolls on until that text is on the screen, for [work] at most, and it does not
/// scroll when the text is there already. A list gets [loading] to load more at its end.
///
/// Answers `moved` and `left` (the room that remains), with `item` when the text was found; or
/// `none` when nothing scrolls that way, or `gone`.
String scrollProgram(
  String direction, {
  required Duration work,
  required Duration loading,
  double? distance,
  String? until,
  String? id,
}) =>
    '''
$_scan
$_find
final around = ${id == null ? 'null' : 'find(${_text(id)})'};
if (${id != null} && around == null) return answer({'gone': true});
// The element itself may leave the list while it scrolls; what is around it stays.
final inside = <Element>{};
(around?['element'] as Element?)?.visitAncestorElements((element) => inside.add(element));
final wanted = ${until == null ? 'null' : '${_text(until)}.toLowerCase()'};
final time = Stopwatch()..start();
var moved = 0.0;
var ends = 0;
double? left;
double room(ScrollableState state) => state.axisDirection.name == '$direction'
    ? state.position.maxScrollExtent - state.position.pixels
    : state.position.pixels - state.position.minScrollExtent;

void step() {
  final items = scan();
  if (wanted != null) {
    for (final item in items) {
      if (item['point'] != null && '\${item['text']}'.toLowerCase().contains(wanted)) {
        final element = item['element'];
        return answer({
          'moved': moved,
          if (left != null) 'left': left,
          'item': {
            ...plain(item),
            if (element != null) 'id': service.toId(element, '$handsObjectGroup'),
          },
        });
      }
    }
  }
  ScrollableState? best;
  var bestArea = -1.0;
  var some = false;
  for (final (element, state) in scrollables) {
    if (around != null && !inside.contains(element)) continue;
    final vertical = axisDirectionToAxis(state.axisDirection) == Axis.vertical;
    if (vertical != ${direction == 'up' || direction == 'down'}) continue;
    final position = state.position;
    if (!position.hasContentDimensions || !position.hasPixels) continue;
    if (!position.physics.shouldAcceptUserOffset(position)) continue;
    final rect = seen(element.renderObject);
    if (rect == null) continue;
    some = true;
    final area = rect.width * rect.height;
    if (room(state) > 0.5 && area > bestArea) {
      best = state;
      bestArea = area;
    }
  }
  final state = best;
  if (state == null) {
    if (!some) return answer({'none': true});
    left = 0;
    if (wanted == null || ++ends > 1) return answer({'moved': moved, 'left': left});
    // The list may load more now that its end is seen.
    Future<void>.delayed(const Duration(milliseconds: ${loading.inMilliseconds}))
        .then((_) => still(step));
    return;
  }
  ends = 0;
  final position = state.position;
  final by = math.min(room(state), ${distance ?? 'position.viewportDimension * 0.8'});
  moved += by;
  left = room(state) - by;
  Future<double>.value(state.axisDirection.name == '$direction' ? by : -by)
      .then(position.pointerScroll);
  Future<void>.delayed(const Duration(milliseconds: 20)).then((_) => still(() {
    if (wanted == null || time.elapsedMilliseconds > ${work.inMilliseconds}) {
      answer({'moved': moved, 'left': left});
    } else {
      step();
    }
  }));
}

step();
''';

/// [value] as an expression that has none of its characters in the source.
String _text(String value) => 'String.fromCharCodes(const <int>[${value.codeUnits.join(',')}])';

/// Whether `item` is not what the list said of it any more.
String _isOther(KnownElement known) =>
    'isOther(item, ${_textOrNull(known.kind)}, ${_textOrNull(known.key)}, ${_text(known.text)})';

String _textOrNull(String? value) => value == null ? 'null' : _text(value);

/// Finds an element of the last list among those of now, and says whether it became another one.
const String _find = r'''
Map<String, Object?>? find(String id) {
  final Object? element;
  try {
    element = service.toObject(id);
  } catch (_) {
    return null;
  }
  if (element == null) return null;
  for (final item in scan()) {
    if (identical(item['element'], element)) return item;
  }
  return null;
}

bool isOther(Map<String, Object?> item, String? kind, String? key, String text) {
  if (item['kind'] != kind || item['key'] != key) return true;
  if (item['field'] == null) return item['text'] != text;
  // Typing changes the counter, the hint and the error of a field: some of its texts may be new or
  // gone, but not both.
  final now = (item['texts'] as List).cast<String>();
  var gone = text;
  for (final part in now) {
    gone = gone.replaceFirst(part, '');
  }
  final letter = RegExp(r'\p{L}', unicode: true);
  return gone.contains(letter) &&
      now.any((part) => part.contains(letter) && !text.contains(part));
}
''';

/// What all the programs share: `scan()` finds what can be tapped or typed into and the texts,
/// `scrollables` has the scroll views it met, `press` taps a point.
const String _scan = r'''
final service = tools[0];
final isLocal = tools[1];
final scrollables = <(Element, ScrollableState)>[];

RenderView mainView() => WidgetsBinding.instance.renderViews.first;

RenderView? viewOf(RenderObject? object) {
  var at = object;
  while (at != null && at is! RenderView) {
    at = at.parent;
  }
  return at as RenderView?;
}

// The part of an object that is inside its window.
Rect? seen(RenderObject? object) {
  if (object is! RenderBox || !object.attached || !object.hasSize) return null;
  final view = viewOf(object);
  if (view == null) return null;
  final rect = MatrixUtils.transformRect(object.getTransformTo(null), Offset.zero & object.size)
      .intersect(Offset.zero & view.size);
  return rect.width > 0 && rect.height > 0 ? rect : null;
}

String nameOf(Widget widget) => '${widget.runtimeType}'.split('<').first;

// The icons of an icon font are characters of the private use area.
String clean(String text) => String.fromCharCodes(
  text.runes.where((rune) => !(rune >= 0xE000 && rune <= 0xF8FF) && rune < 0xF0000),
).trim();

const endings = <String>[
  'Button', 'Tile', 'Chip', 'Tab', 'Switch', 'Checkbox', 'Radio', 'Slider', 'Field', 'Card', 'Item',
  'Destination',
];

// Widgets out of sight of this library are known by their names, and the project may have a widget of
// the same name: what it does not have is null.
Object? read(Object? Function() get) {
  try {
    return get();
  } catch (_) {
    return null;
  }
}

String? labelOf(Widget widget) {
  final label = widget is Semantics
      ? widget.properties.label
      : nameOf(widget) == 'Tooltip'
      ? read(() => (widget as dynamic).message)
      : null;
  return label is String && label.isNotEmpty ? label : null;
}

// What an element is called: the nearest widget around it that says so by its name, or the nearest
// one the project created. Its key is the first one up to that.
Map<String, Object?> whatIs(Element element) {
  Widget? kind;
  Element? kindElement;
  Object? key;
  String? label;
  var steps = 0;
  void look(Element at) {
    final widget = at.widget;
    final name = nameOf(widget);
    final named = !name.startsWith('_') && endings.any(name.endsWith);
    if (kind == null) label ??= labelOf(widget);
    if (kind == null && (named || isLocal(widget) == true)) {
      kind = widget;
      kindElement = at;
    }
    final widgetKey = widget.key;
    if (key == null && widgetKey is ValueKey && (named || identical(widget, kind))) {
      key = widgetKey.value;
    }
  }
  look(element);
  if (kind == null || isLocal(kind!) != true) {
    element.visitAncestorElements((at) {
      look(at);
      return ++steps < 60 && isLocal(at.widget) != true;
    });
  }
  final widget = kind;
  final name = widget == null ? nameOf(element.widget) : nameOf(widget);
  final checked = const {'Checkbox', 'Switch', 'CheckboxListTile', 'SwitchListTile',
          'CupertinoSwitch', 'CupertinoCheckbox'}.contains(name)
      ? read(() => (widget as dynamic).value)
      : null;
  final keyText = read(() => key == null ? null : '$key');
  return {
    'kind': name,
    'kindElement': kindElement ?? element,
    if (keyText != null) 'key': keyText,
    if (label != null) 'label': label,
    if (checked is bool) 'checked': checked,
    if (const {'ChoiceChip', 'FilterChip', 'InputChip', 'ListTile'}.contains(name))
      if (read(() => (widget as dynamic).selected) == true) 'selected': true,
  };
}

bool isTapped(Element element) {
  final widget = element.widget;
  if (nameOf(widget) != 'RawGestureDetector') return false;
  final gestures = read(() => (widget as dynamic).gestures);
  if (gestures is! Map || !gestures.keys.any((type) => '$type' == 'TapGestureRecognizer')) return false;
  Widget? parent;
  element.visitAncestorElements((at) {
    parent = at.widget;
    return false;
  });
  final around = parent;
  if (around == null) return true;
  return switch (nameOf(around)) {
    // The field itself is listed.
    'TextSelectionGestureDetector' => false,
    'GestureDetector' => read(() => (around as dynamic).onTap) != null ||
        read(() => (around as dynamic).onTapUp) != null ||
        read(() => (around as dynamic).onTapDown) != null,
    _ => true,
  };
}

List<Map<String, Object?>> scan() {
  final items = <Map<String, Object?>>[];
  final claimed = <RenderObject>{};
  final targets = <RenderObject>{};
  scrollables.clear();

  void walk(Element element, Map<String, Object?>? owner, bool ignored) {
    final widget = element.widget;
    final name = nameOf(widget);
    // The handles of a selected text, over the page.
    if (name == '_SelectionHandleOverlay') return;
    // A page or a dialog that another one covers.
    if (name == '_ModalScopeStatus' && read(() => (widget as dynamic).isCurrent) == false) return;
    if (widget is IgnorePointer && widget.ignoring) ignored = true;
    if (widget is AbsorbPointer && widget.absorbing) ignored = true;
    if (element is StatefulElement && element.state is ScrollableState) {
      scrollables.add((element, element.state as ScrollableState));
    }
    if (widget is EditableText) {
      final state = (element as StatefulElement).state as EditableTextState;
      final what = whatIs(element);
      final around = what['kindElement'] as Element;
      final texts = <String>[];
      void labels(Element at) {
        if (at.widget is EditableText || isTapped(at)) return;
        final object = at.renderObject;
        if (at.widget is RichText && object != null) {
          final text = clean((at.widget as RichText).text.toPlainText(includePlaceholders: false));
          if (text.isNotEmpty) texts.add(text);
          claimed.add(object);
          return;
        }
        at.debugVisitOnstageChildren(labels);
      }
      if (what['kind'] != 'SelectableText') around.debugVisitOnstageChildren(labels);
      final value = state.textEditingValue.text;
      final secret = state.widget.obscureText;
      final target = state.renderEditable;
      targets.add(target);
      items.add({
        ...what,
        'element': element,
        'box': target,
        'field': state,
        'texts': texts,
        'ignored': ignored,
        if (secret) 'hiddenLength': value.length else 'value': value,
        if (state.widget.readOnly) 'readOnly': true,
      });
      return;
    }
    if (name == 'Slider' || name == 'CupertinoSlider') {
      final object = element.renderObject;
      final value = read(() => (widget as dynamic).value);
      if (object != null && value is num && read(() => (widget as dynamic).onChanged) != null) {
        targets.add(object);
        items.add({
          ...whatIs(element),
          'element': element,
          'box': object,
          'texts': <String>[],
          'ignored': ignored,
          'value': '$value',
        });
        return;
      }
    }
    if (widget is RichText) {
      final text = clean(widget.text.toPlainText(includePlaceholders: false));
      final object = element.renderObject;
      if (text.isNotEmpty && object != null) {
        items.add({'text': text, 'box': object, 'owner': owner, 'ignored': ignored});
        (owner?['boxes'] as List<RenderObject>?)?.add(object);
      }
      return;
    }
    if (owner != null && labelOf(widget) != null) owner['label'] ??= labelOf(widget);
    final object = element.renderObject;
    if (isTapped(element) && object is RenderBox) {
      final item = <String, Object?>{
        ...whatIs(element),
        'element': element,
        'box': object,
        'boxes': <RenderObject>[],
        'ignored': ignored,
      };
      final place = items.length;
      items.add(item);
      targets.add(object);
      element.debugVisitOnstageChildren((child) => walk(child, item, ignored));
      // A tap on the empty part of a whole page, usually to hide the keyboard: not a button.
      final rect = seen(object);
      final view = viewOf(object);
      final nested = items.skip(place + 1).any((other) => other['element'] != null);
      if (nested &&
          rect != null &&
          view != null &&
          rect.width * rect.height > view.size.width * view.size.height / 2) {
        items.removeAt(place);
        targets.remove(object);
        for (final other in items) {
          if (identical(other['owner'], item)) other['owner'] = null;
        }
      }
      return;
    }
    element.debugVisitOnstageChildren((child) => walk(child, owner, ignored));
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) walk(root, null, false);

  final out = <Map<String, Object?>>[];
  for (final item in items) {
    final box = item['box'] as RenderObject;
    final isText = item['element'] == null;
    if (isText) {
      final owner = item['owner'] as Map<String, Object?>?;
      if (owner != null) (owner['texts'] ??= <String>[]) as List;
      if (owner != null) (owner['texts'] as List).add(item['text']);
      if (owner != null || claimed.contains(box)) continue;
    }
    if (!box.attached) continue;
    out.add(item);
    final rect = seen(box);
    if (rect == null) continue;
    final view = viewOf(box)!.flutterView.viewId;
    item['view'] = view;
    bool hits(Offset at) {
      final result = HitTestResult();
      WidgetsBinding.instance.hitTestInView(result, at, view);
      for (final entry in result.path) {
        final target = entry.target;
        if (identical(target, box)) return true;
        // Something else takes the tap first.
        if (!isText && targets.contains(target)) return false;
      }
      return false;
    }
    final points = <Offset>[
      rect.center,
      for (final inner in (item['boxes'] as List<RenderObject>?) ?? const <RenderObject>[])
        if (seen(inner) case final Rect part) part.center,
      for (final dy in const [0.5, 0.15, 0.85])
        for (final dx in const [0.05, 0.25, 0.75, 0.95])
          Offset(rect.left + rect.width * dx, rect.top + rect.height * dy),
    ];
    for (final at in points) {
      if (hits(at)) {
        item['point'] = at;
        break;
      }
    }
    // It is seen, but takes no taps.
    if (isText && item['ignored'] == true) item['point'] ??= rect.center;
  }
  for (final item in out) {
    if (item['element'] == null) continue;
    final text = ((item['texts'] as List?) ?? const []).join(' ');
    item['text'] = text.isEmpty ? (item['label'] ?? '') : text;
  }
  return out;
}

Map<String, Object?> plain(Map<String, Object?> item) {
  final around = (item['kindElement'] as Element?)?.renderObject;
  final rect = (item['field'] == null ? null : seen(around)) ?? seen(item['box'] as RenderObject);
  return {
    for (final name in const [
      'kind', 'key', 'text', 'value', 'hiddenLength', 'readOnly', 'checked', 'selected',
    ])
      if (item[name] != null) name: item[name],
    if (rect != null) ...{
      'x': rect.left, 'y': rect.top, 'width': rect.width, 'height': rect.height,
    },
    'visible': item['point'] != null,
  };
}

// The two events of a finger. They are sent when this program has returned.
void press(Offset at, int view) {
  final send = WidgetsBinding.instance.handlePointerEvent;
  final pointer = 700000 + DateTime.now().millisecondsSinceEpoch % 100000;
  Future<PointerEvent>.value(PointerDownEvent(viewId: view, pointer: pointer, position: at))
      .then(send);
  Future<PointerEvent>.value(PointerUpEvent(viewId: view, pointer: pointer, position: at))
      .then(send);
}
''';

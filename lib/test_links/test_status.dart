import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:shimmer/shimmer.dart';

import '../api/in_flight_client.dart';
import '../api/nominatim_client.dart';
import '../api/transitous_client.dart';
import '../navigation/open_routes.dart';
import '../navigation/tabs.dart';
import '../utils/app_log.dart';
import '../utils/app_version.dart';
import '../widgets/floating_nav_bar.dart';
import 'test_link.dart';

const String _kLog = 'TestLinks';

/// How often the status is written. Also what tells a test that the app
/// still runs, so it is written when nothing changed too.
const Duration _kWriteInterval = Duration(milliseconds: 500);

/// How many writes in a row must find the app idle and unchanged before it
/// counts as settled: a screen may ask the server a moment after it opens.
const int _kSettledWrites = 2;

/// How far a test link got.
enum TestLinkState {
  running,

  /// Done, and the app is about to start afresh. Read as [done] by the
  /// app that comes up.
  restarting,
  done,
  failed,
}

/// Writes where the app is and what is on the screen to `status.json` in
/// [folder], over and over, for a test to read instead of waiting a fixed
/// time and looking.
///
/// Starts with the first test link and from then on with the app, until
/// the folder is gone: a debug build nobody sends test links to does none
/// of this.
class TestStatus {
  TestStatus(this.folder, {required this.routes})
    : _run = '${DateTime.now().millisecondsSinceEpoch}';

  /// What the app's navigator tells what opens.
  static final OpenRoutes appRoutes = OpenRoutes();

  static TestStatus? _running;

  /// On Android the app's `code_cache/transportia_test/`.
  static Directory get appFolder =>
      Directory('${Directory.systemTemp.path}/transportia_test');

  /// The app's status, writing from now on.
  static TestStatus start() =>
      _running ??= TestStatus(appFolder, routes: appRoutes).._begin();

  /// Goes on writing after a restart if test links were used before.
  static void resume() {
    if (kTestLinksEnabled && appFolder.existsSync()) start();
  }

  final Directory folder;
  final OpenRoutes routes;

  /// Names this start of the app, so a test can tell it restarted.
  final String _run;

  Map<String, Object?>? _link;
  String? _lastContent;
  int _writesUnchanged = 0;
  SemanticsHandle? _semantics;

  File get _file => File('${folder.path}/status.json');

  void _begin() {
    TransitousClient.instance = TransitousClient(httpClient: InFlightClient());
    NominatimClient.instance = NominatimClient(httpClient: InFlightClient());
    // The labels are what a screen reader would be given, which the app
    // only works out while something asks for them.
    _semantics ??= WidgetsBinding.instance.ensureSemantics();
    folder.createSync(recursive: true);
    readLastLink();
    Timer.periodic(_kWriteInterval, (_) => write());
    AppLog.info(_kLog, 'Writing the test status');
  }

  /// Takes over what the app before a restart said of the last link.
  @visibleForTesting
  void readLastLink() {
    try {
      final json = jsonDecode(_file.readAsStringSync());
      if (json case {'link': final Map<String, dynamic> link}) {
        _link = {
          ...link,
          if (link['state'] == TestLinkState.restarting.name)
            'state': TestLinkState.done.name,
        };
      }
    } on FileSystemException {
      // The first start with test links: there is no status yet.
    } on FormatException {
      // Not written by this class; replaced by the next write.
    }
  }

  /// Notes how far the link sent with [token] got, and writes it at once.
  void linkIs(TestLinkState state, {required String? token, String? error}) {
    _link = {'token': token, 'state': state.name, 'error': ?error};
    _writesUnchanged = 0;
    write();
  }

  /// Written to a second file and moved, so a reader never gets half.
  @visibleForTesting
  void write() {
    try {
      final draft = File('${_file.path}.new')
        ..writeAsStringSync(jsonEncode(snapshot()));
      draft.renameSync(_file.path);
    } on FileSystemException catch (e) {
      AppLog.warning(_kLog, 'Could not write the test status', error: e);
    }
  }

  /// The status as it is written; see `docs/test-links.md`.
  @visibleForTesting
  Map<String, Object?> snapshot() {
    final shown = _Shown.now();
    final requests = InFlightClient.count;
    final isMoving = routes.isMoving;
    final names = routes.names;
    final content = {
      'screen': names.lastOrNull,
      'open': names,
      'tab': shown.tab,
      'nodes': _nodes(),
    };
    final isBusy =
        requests > 0 ||
        shown.isLoading ||
        isMoving ||
        _link?['state'] == TestLinkState.running.name;
    final encoded = jsonEncode(content);
    _writesUnchanged = isBusy || encoded != _lastContent
        ? 0
        : _writesUnchanged + 1;
    _lastContent = encoded;
    return {
      'run': _run,
      'at': DateTime.now().millisecondsSinceEpoch,
      'version': AppVersion.current,
      'lifecycle': WidgetsBinding.instance.lifecycleState?.name,
      'link': _link,
      'settled': _writesUnchanged >= _kSettledWrites,
      'requests': requests,
      'loading': shown.isLoading,
      'moving': isMoving,
      ...content,
    };
  }

  /// What a screen reader is told is on the screen, top to bottom as it
  /// would read it, with each one's place in physical pixels.
  static List<Map<String, Object?>> _nodes() {
    final view = RendererBinding.instance.renderViews.firstOrNull;
    final root = view?.owner?.semanticsOwner?.rootSemanticsNode;
    final nodes = <Map<String, Object?>>[];
    if (view == null || root == null) return nodes;
    final keyboard = view.flutterView.viewInsets.bottom;
    final screen = view.flutterView.physicalSize.height;
    _collect(
      root,
      Matrix4.identity(),
      nodes,
      keyboardTop: keyboard > 0 ? screen - keyboard : null,
    );
    return nodes;
  }

  static void _collect(
    SemanticsNode node,
    Matrix4 parentToScreen,
    List<Map<String, Object?>> into, {
    required double? keyboardTop,
  }) {
    final transform = node.transform;
    final toScreen = transform == null
        ? parentToScreen
        : parentToScreen.multiplied(transform);
    final described = _describe(node, toScreen, keyboardTop);
    if (described != null) into.add(described);
    // A merging node's data holds that of everything under it.
    if (node.mergeAllDescendantsIntoThisNode) return;
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      _collect(child, toScreen, into, keyboardTop: keyboardTop);
    }
  }

  /// Null for a node with nothing to read or press: one that only groups
  /// others.
  static Map<String, Object?>? _describe(
    SemanticsNode node,
    Matrix4 toScreen,
    double? keyboardTop,
  ) {
    final data = node.getSemanticsData();
    final can = [
      for (final action in _kActions)
        if (data.hasAction(action)) action.name,
    ];
    final flags = data.flagsCollection;
    if (data.label.isEmpty &&
        data.value.isEmpty &&
        data.hint.isEmpty &&
        can.isEmpty) {
      return null;
    }
    final rect = MatrixUtils.transformRect(toScreen, data.rect);
    return {
      if (data.label.isNotEmpty) 'label': data.label,
      if (data.value.isNotEmpty) 'value': data.value,
      if (data.hint.isNotEmpty) 'hint': data.hint,
      'rect': [
        rect.left.round(),
        rect.top.round(),
        rect.right.round(),
        rect.bottom.round(),
      ],
      if (can.isNotEmpty) 'can': can,
      if (flags.isChecked != CheckedState.none)
        'checked': flags.isChecked == CheckedState.isTrue,
      if (flags.isToggled != Tristate.none)
        'checked': flags.isToggled == Tristate.isTrue,
      if (flags.isSelected != Tristate.none)
        'selected': flags.isSelected == Tristate.isTrue,
      if (flags.isEnabled == Tristate.isFalse) 'disabled': true,
      if (flags.isTextField) 'field': true,
      // In the tree, but scrolled out of view: a tap would miss it.
      if (flags.isHidden) 'offscreen': true,
      // A tap on its middle would press a key.
      if (keyboardTop != null && rect.center.dy >= keyboardTop) 'covered': true,
    };
  }

  static const List<SemanticsAction> _kActions = [
    SemanticsAction.tap,
    SemanticsAction.longPress,
    SemanticsAction.scrollUp,
    SemanticsAction.scrollDown,
    SemanticsAction.scrollLeft,
    SemanticsAction.scrollRight,
    SemanticsAction.increase,
    SemanticsAction.decrease,
  ];
}

/// What the widgets on the screen, and only those, say about it.
class _Shown {
  _Shown._();

  factory _Shown.now() {
    final shown = _Shown._();
    WidgetsBinding.instance.rootElement?.debugVisitOnstageChildren(
      shown._visit,
    );
    return shown;
  }

  bool isLoading = false;

  /// Null while a screen covers the tabs.
  String? tab;

  void _visit(Element element) {
    switch (element.widget) {
      case Shimmer() || CupertinoActivityIndicator():
        isLoading = true;
      case FloatingNavBar(:final currentIndex):
        tab = AppTab.values[currentIndex].name;
    }
    element.debugVisitOnstageChildren(_visit);
  }
}

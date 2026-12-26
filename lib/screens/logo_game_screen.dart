import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/prefs_keys.dart';
import '../navigation/routes.dart';
import '../providers/theme_provider.dart';
import '../theme/accent_colors.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/dark_accent.dart';
import '../utils/color_utils.dart';
import '../utils/haptics.dart';
import '../utils/logo_game.dart';
import '../widgets/app_logo.dart';
import '../widgets/buttons/app_button.dart';
import '../widgets/custom_app_bar.dart';
import '../widgets/pressable_highlight.dart';

const Duration _kArriving = Duration(milliseconds: 450);
const Duration _kLeaving = Duration(milliseconds: 650);

/// How long someone walks from one lane to the next.
const Duration _kStep = Duration(milliseconds: 70);

/// How long someone shakes their head who has nowhere to go.
const Duration _kShake = Duration(milliseconds: 260);

/// What is kept free of trains for the title and for the words below.
const double _kBarHeight = 80;
const double _kFooterHeight = 112;
const double _kBoardMargin = 12;

/// The widest a lane gets, so a small board does not fill a tablet.
const double _kWidestLane = 52;

/// How far from someone a tap still means them, in lanes.
///
/// Not much more than the half that is theirs: the second tap of a double tap
/// would move whoever sits next to the seat just left.
const double _kReach = 0.6;

/// How far from the middle of a train or a bridge a tap is on it, in lanes.
const double _kOnTrain = 0.5;

/// The game behind the logo: its lines are trains, and people sit in the wrong
/// ones.
class LogoGameScreen extends StatefulWidget with Screen<Never> {
  const LogoGameScreen({super.key});

  @override
  State<LogoGameScreen> createState() => _LogoGameScreenState();
}

enum _Phase { arriving, playing, leaving }

class _LogoGameScreenState extends State<LogoGameScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;

  /// Runs only while something moves; the painter follows it.
  final ValueNotifier<Duration> _now = ValueNotifier(Duration.zero);
  Duration _tickerStarted = Duration.zero;
  Duration _movingUntil = Duration.zero;

  LogoGame? _game;
  _Phase _phase = _Phase.arriving;
  Duration _phaseStarted = Duration.zero;
  final Map<Passenger, _Walk> _walks = {};
  (Passenger, Duration)? _shaking;

  /// Who was tapped and has more than one way to go.
  Passenger? _asked;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    unawaited(_load());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _now.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final level = await SharedPreferencesAsync().getInt(PrefsKeys.gameLevel);
    if (mounted) _start(level ?? 1);
  }

  void _start(int level) {
    setState(() {
      _game = LogoGame(level);
      _walks.clear();
      _asked = null;
      _enter(_Phase.arriving, _kArriving);
    });
  }

  void _enter(_Phase phase, Duration length) {
    _phase = phase;
    _phaseStarted = _now.value;
    _moveFor(length);
  }

  void _moveFor(Duration length) {
    final until = _now.value + length;
    if (until > _movingUntil) _movingUntil = until;
    if (_ticker.isActive) return;
    _tickerStarted = _now.value;
    unawaited(_ticker.start());
  }

  void _tick(Duration elapsed) {
    _now.value = _tickerStarted + elapsed;
    if (_now.value < _movingUntil) return;
    _ticker.stop();
    final game = _game!;
    switch (_phase) {
      case _Phase.arriving:
        _phase = _Phase.playing;
      case _Phase.playing when game.isSolved:
        unawaited(Haptics.mediumTick());
        _enter(_Phase.leaving, _kLeaving);
      case _Phase.playing:
        break;
      case _Phase.leaving:
        _start(game.level + 1);
    }
  }

  void _tap(Offset position, _Board board) {
    final game = _game;
    if (game == null || _phase != _Phase.playing) return;
    if (game.isSolved || game.isLost) return;

    final asked = _asked;
    if (asked != null) {
      final way = board.wayAt(position, game.waysFor(asked));
      if (way != null) {
        _change(asked, way);
        return;
      }
    }
    final passenger = board.passengerAt(position);
    if (passenger == null || passenger == asked) {
      setState(() => _asked = null);
      return;
    }
    switch (game.waysFor(passenger)) {
      case []:
        setState(() => _asked = null);
        _shaking = (passenger, _now.value);
        _moveFor(_kShake);
      case [final only] when game.isObvious(passenger, only):
        _change(passenger, only);
      default:
        unawaited(Haptics.lightTick());
        setState(() => _asked = passenger);
    }
  }

  void _change(Passenger passenger, GameBridge bridge) {
    final game = _game!;
    final from = game.map.seats[passenger.train][passenger.seat];
    unawaited(Haptics.lightTick());
    setState(() {
      _asked = null;
      game.change(passenger, bridge);
      final walk = _Walk([
        from,
        bridge.fromCell,
        bridge.toCell,
        game.map.seats[passenger.train][passenger.seat],
      ], _now.value);
      _walks[passenger] = walk;
      _moveFor(walk.length);
    });
    if (game.isSolved) {
      unawaited(
        SharedPreferencesAsync().setInt(PrefsKeys.gameLevel, game.level + 1),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final colors = LogoColors.of(theme);
    final game = _game;
    return ColoredBox(
      color: colors.ground,
      child: Stack(
        children: [
          if (game != null)
            Positioned.fill(
              child: _boardOf(
                game,
                _Paints(_linesOf(theme, colors), colors.stop),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                CustomAppBar(
                  title: game == null ? '' : 'Level ${game.level}',
                  trailing: game == null ? null : _restart(game),
                ),
                const Spacer(),
                if (game != null) _footer(game),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _restart(LogoGame game) => Semantics(
    button: true,
    label: 'Start the level again',
    child: PressableHighlight(
      // Solved, the next level is already on its way.
      onPressed: () {
        if (!game.isSolved) _start(game.level);
      },
      borderRadius: BorderRadius.circular(22),
      child: Icon(
        LucideIcons.rotateCcw,
        size: 20,
        color: AppColors.accentOf(context),
      ),
    ),
  );

  Widget _boardOf(LogoGame game, _Paints paints) {
    final insets = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final board = _Board(
          game,
          Rect.fromLTRB(
            _kBoardMargin + insets.left,
            _kBarHeight + insets.top,
            constraints.maxWidth - _kBoardMargin - insets.right,
            constraints.maxHeight - _kFooterHeight - insets.bottom,
          ),
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _tap(details.localPosition, board),
          child: CustomPaint(painter: _BoardPainter(this, board, paints)),
        );
      },
    );
  }

  Widget _footer(LogoGame game) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: _kFooterHeight),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Column(
        children: [
          Text(switch (game.changesLeft) {
            _ when game.isSolved => 'All aboard',
            0 => 'No changes left',
            _ when game.isLost => 'Not enough changes left',
            1 => '1 change left',
            final left => '$left changes left',
          }, style: AppText.heading),
          const SizedBox(height: 8),
          if (game.isLost)
            AppButton.primary(
              label: 'Try again',
              onTap: () => _start(game.level),
            )
          else if (_asked != null)
            Text('Tap the train to change to', style: AppText.bodyMuted)
          else if (game.level == 1 && !game.isSolved)
            Text(
              "The dot's colour is the line they want. "
              'Tap them to change trains.',
              style: AppText.bodyMuted,
              textAlign: TextAlign.center,
            ),
        ],
      ),
    ),
  );
}

/// Someone walking to the bridge, over it and to their new seat.
class _Walk {
  _Walk(this.stops, this.started);

  final List<Cell> stops;
  final Duration started;

  late final List<double> _lengths = [
    for (var i = 1; i < stops.length; i++) stops[i - 1].distanceTo(stops[i]),
  ];

  Duration get length => _kStep * _lengths.reduce((a, b) => a + b);

  /// Where they are at [now], in lanes, or null once they sit.
  Offset? at(Duration now) {
    var walked = (now - started).inMicroseconds / _kStep.inMicroseconds;
    for (final (i, length) in _lengths.indexed) {
      if (walked < length) {
        return Offset.lerp(
          _lane(stops[i]),
          _lane(stops[i + 1]),
          walked / length,
        );
      }
      walked -= length;
    }
    return null;
  }
}

Offset _lane(Cell cell) => Offset(cell.x.toDouble(), cell.y.toDouble());

/// Where a game's lanes are on the screen.
class _Board {
  factory _Board(LogoGame game, Rect area) {
    final cells = [for (final train in game.map.trains) ...train.cells];
    final left = cells.map((cell) => cell.x).reduce(math.min);
    final right = cells.map((cell) => cell.x).reduce(math.max);
    final top = cells.map((cell) => cell.y).reduce(math.min);
    final bottom = cells.map((cell) => cell.y).reduce(math.max);
    final lane = math.min(
      _kWidestLane,
      math.min(
        area.width / (right - left + 1),
        area.height / (bottom - top + 1),
      ),
    );
    final middle = Offset((left + right) / 2, (top + bottom) / 2);
    return _Board._(game, math.max(lane, 1), area.center, middle);
  }

  const _Board._(this.game, this.lane, this._center, this._middle);

  final LogoGame game;

  /// How far two lanes are apart.
  final double lane;
  final Offset _center;
  final Offset _middle;

  Offset at(Offset lanes) => _center + (lanes - _middle) * lane;

  /// How far [position] is from the stroke between two cells, in lanes.
  double _farFromStroke(Offset position, Cell from, Cell to) {
    final start = at(_lane(from));
    final stroke = at(_lane(to)) - start;
    final tapped = position - start;
    final along =
        (tapped.dx * stroke.dx + tapped.dy * stroke.dy) /
        stroke.distanceSquared;
    return (tapped - stroke * along.clamp(0, 1)).distance / lane;
  }

  /// The one of [ways] whose bridge or train is tapped.
  GameBridge? wayAt(Offset position, List<GameBridge> ways) {
    double far(GameBridge way) {
      final train = game.map.trains[way.to];
      return math.min(
        _farFromStroke(position, way.fromCell, way.toCell),
        _farFromStroke(position, train.start, train.end),
      );
    }

    final nearest = ways.reduce((a, b) => far(b) < far(a) ? b : a);
    return far(nearest) < _kOnTrain ? nearest : null;
  }

  Passenger? passengerAt(Offset position) {
    double far(Passenger passenger) {
      final seat = game.map.seats[passenger.train][passenger.seat];
      return (at(_lane(seat)) - position).distance / lane;
    }

    final nearest = game.passengers.reduce((a, b) => far(b) < far(a) ? b : a);
    return far(nearest) < _kReach ? nearest : null;
  }
}

class _Paints {
  const _Paints(this.lines, this.stop);

  final List<Color> lines;
  final Color stop;
}

/// The logo's two colours, then the accents that differ most from those
/// already there.
List<Color> _linesOf(ThemeProvider theme, LogoColors colors) {
  final lines = [colors.t, colors.plus];
  final others = [
    for (final accent in kAccentColors)
      ensureContrast(
        theme.isDark ? darkThemeAccent(accent) : accent,
        colors.ground,
        minRatio: LogoColors.minContrast,
      ),
  ];
  double apart(Color color) =>
      lines.map((line) => _apart(line, color)).reduce(math.min);
  while (lines.length < kGameLines) {
    lines.add(others.reduce((a, b) => apart(b) > apart(a) ? b : a));
  }
  return lines;
}

/// How far two colours are apart in brightness and in blue, which is what is
/// left of the difference for someone who cannot tell red from green.
double _apart(Color a, Color b) {
  final brightness = a.computeLuminance() - b.computeLuminance();
  final blue = a.b - b.b;
  return brightness * brightness + blue * blue;
}

/// The board in the logo's own proportions, on tracks that run off the
/// screen.
class _BoardPainter extends CustomPainter {
  _BoardPainter(this.state, this.board, this.paints)
    : super(repaint: state._now);

  final _LogoGameScreenState state;
  final _Board board;
  final _Paints paints;

  // All in lanes.
  static const double _trainWidth = 0.766;
  static const double _bridgeWidth = 0.41;
  static const double _passenger = 0.27;
  static const double _passengerLine = 0.19;
  static const double _freeSeat = 0.14;

  /// How much larger somebody is drawn who is asked where to, and the free
  /// seats they can have.
  static const double _askedScale = 1.35;
  static const double _offeredSeat = 0.2;

  static const double _shakeWidth = 0.12;
  static const int _shakes = 3;

  static const double _trackStrength = 0.16;
  static const double _freeSeatStrength = 0.6;

  LogoGame get _game => board.game;
  GameMap get _map => _game.map;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    for (final train in _map.trains) {
      _paintTrack(canvas, screen, train);
    }
    final offered = switch (state._asked) {
      final asked? => {for (final way in _game.waysFor(asked)) way.to},
      null => const <int>{},
    };
    for (final (index, train) in _map.trains.indexed) {
      canvas.save();
      final away = _away(train, screen);
      canvas.translate(away.dx, away.dy);
      _paintTrain(canvas, index, isOffered: offered.contains(index));
      canvas.restore();
    }
    final bridge = _stroke(paints.stop, _bridgeWidth);
    for (final GameBridge(:fromCell, :toCell) in _map.bridges) {
      canvas.drawLine(_at(fromCell), _at(toCell), bridge);
    }
    for (final MapEntry(key: passenger, value: walk) in state._walks.entries) {
      final place = walk.at(state._now.value);
      if (place != null) {
        _paintPassenger(canvas, passenger, board.at(place), isWalking: true);
      }
    }
  }

  void _paintTrack(Canvas canvas, Rect screen, GameTrain train) {
    final at = _at(train.start);
    final track = _stroke(
      paints.lines[train.line].withValues(alpha: _trackStrength),
      _trainWidth,
    );
    if (train.isVertical) {
      canvas.drawLine(
        Offset(at.dx, screen.top - board.lane),
        Offset(at.dx, screen.bottom + board.lane),
        track,
      );
    } else {
      canvas.drawLine(
        Offset(screen.left - board.lane, at.dy),
        Offset(screen.right + board.lane, at.dy),
        track,
      );
    }
  }

  /// How far [train] still has to come in, or is already out.
  Offset _away(GameTrain train, Rect screen) {
    final passed = state._now.value - state._phaseStarted;
    double part(Duration whole) =>
        (passed.inMicroseconds / whole.inMicroseconds).clamp(0.0, 1.0);
    final away = switch (state._phase) {
      _Phase.playing => 0.0,
      _Phase.arriving => Curves.easeOutCubic.transform(part(_kArriving)) - 1,
      _Phase.leaving => Curves.easeInCubic.transform(part(_kLeaving)),
    };
    final way = train.leavesForwards ? away : -away;
    return train.isVertical
        ? Offset(0, way * screen.height)
        : Offset(way * screen.width, 0);
  }

  void _paintTrain(Canvas canvas, int index, {required bool isOffered}) {
    final train = _map.trains[index];
    canvas.drawLine(
      _at(train.start),
      _at(train.end),
      _stroke(paints.lines[train.line], _trainWidth),
    );
    for (final (seat, cell) in _map.seats[index].indexed) {
      final passenger = _game.inSeat(index, seat);
      if (passenger != null && !_isWalking(passenger)) {
        _paintPassenger(canvas, passenger, _at(cell) + _shakeOf(passenger));
        continue;
      }
      canvas.drawCircle(
        _at(cell),
        (isOffered ? _offeredSeat : _freeSeat) * board.lane,
        Paint()..color = paints.stop.withValues(alpha: _freeSeatStrength),
      );
    }
  }

  /// White, as in the logo, once they are in the right train; until then
  /// with the colour of the line they want.
  void _paintPassenger(
    Canvas canvas,
    Passenger passenger,
    Offset at, {
    bool isWalking = false,
  }) {
    final scale = passenger == state._asked ? _askedScale : 1.0;
    canvas.drawCircle(
      at,
      _passenger * scale * board.lane,
      Paint()..color = paints.stop,
    );
    if (_game.isHome(passenger) && !isWalking) return;
    canvas.drawCircle(
      at,
      _passengerLine * scale * board.lane,
      Paint()..color = paints.lines[passenger.line],
    );
  }

  bool _isWalking(Passenger passenger) =>
      state._walks[passenger]?.at(state._now.value) != null;

  Offset _shakeOf(Passenger passenger) {
    final shaking = state._shaking;
    if (shaking == null || shaking.$1 != passenger) return Offset.zero;
    final part =
        (state._now.value - shaking.$2).inMicroseconds / _kShake.inMicroseconds;
    if (part >= 1) return Offset.zero;
    final swing = math.sin(part * _shakes * 2 * math.pi);
    return Offset(swing * _shakeWidth * board.lane, 0);
  }

  Offset _at(Cell cell) => board.at(_lane(cell));

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width * board.lane;

  /// Rebuilt only when a tap changed something.
  @override
  bool shouldRepaint(_BoardPainter oldDelegate) => true;
}

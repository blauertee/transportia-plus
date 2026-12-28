import 'dart:math' as math;

import 'duration_formatter.dart';
import 'journey_line.dart';
import 'line_words.dart';

enum ChangeLook {
  /// Time to change, or until the first ride.
  fine,

  /// Shorter than planned, and only just enough.
  tight,

  /// Less time than the walk takes.
  short,

  /// The ride leaves before the other gets in.
  late,

  /// The ride after it doesn't run.
  cancelled,

  /// A walk with no ride after it to be in time for.
  walk,
}

/// Which part of a change is what: from [from] to [to] of its length.
typedef ChangePart = ({double from, double to, String text, String? more});

/// What the way from a place on the itinerary is made of, for its sheet: the
/// same numbers its sign is drawn from.
class ChangeFacts {
  const ChangeFacts._({
    required this.look,
    required this.from,
    required this.to,
    required this.stretch,
    required this.now,
    this.boards,
  });

  /// The way from place [step] of [line]; null where nothing follows it. Where
  /// the journey breaks right after that, it is the way that can't be made, and
  /// not the one to the plan that carries on.
  static ChangeFacts? of(JourneyLine line, int step) {
    if (line.lostFrom == step + 1) return _broken(line, step);
    final stretch = line.stretchOf(step);
    final first = line.toldAfter(step);
    if (stretch == null || first == null) return null;
    final isElsewhere = line.steps[first].kind == LineStepKind.board;
    final to = line.steps[isElsewhere ? first + 1 : first];
    return ChangeFacts._(
      look: !to.isService
          ? ChangeLook.walk
          : stretch.isTight
          ? ChangeLook.tight
          : ChangeLook.fine,
      from: line.steps[step],
      to: to,
      boards: isElsewhere ? line.steps[first].name : null,
      stretch: stretch,
      now: line.now,
    );
  }

  static ChangeFacts _broken(JourneyLine line, int step) {
    final from = line.missed ?? line.steps[step];
    final lost = line.steps[line.lostFrom!];
    return ChangeFacts._(
      look: line.missed == null
          ? ChangeLook.cancelled
          : from.spanMinutes < 0
          ? ChangeLook.late
          : ChangeLook.short,
      from: from,
      to: line.steps[line.lostRide!],
      boards: lost.kind == LineStepKind.board ? lost.name : null,
      stretch: LineStretch(
        there: from.spanMinutes,
        onFoot: from.walkMinutes,
        seconds: from.ends.difference(from.starts).inSeconds,
        isGuess: from.walkIsGuess,
      ),
      now: line.now,
    );
  }

  final ChangeLook look;
  final LineStep from;
  final LineStep to;
  final LineStretch stretch;
  final DateTime now;

  /// The other station the next ride leaves from; null at the same one.
  final String? boards;

  /// Where that is: the other station, or a part of this one.
  String? get leavesFrom => boards ?? to.part;

  int get _there => stretch.there;
  int get _onFoot => stretch.onFoot;
  bool get hasWalk => _onFoot > 0;

  bool get isBroken => switch (look) {
    ChangeLook.short || ChangeLook.late || ChangeLook.cancelled => true,
    _ => false,
  };

  /// Whether a service gets here, so that there is something to change from.
  bool get _isChange => !(from.arriving?.isStreet ?? true);

  static String _time(int minutes) => formatDuration(minutes * 60);
  String _about(int minutes) =>
      '${stretch.isGuess ? '≈' : ''}${_time(minutes)}';

  /// "0.29 km"; null where nobody has routed the walk.
  String? get _distance {
    final metres = from.walk?.distance ?? 0;
    return metres <= 0 ? null : formatDistanceKm(metres);
  }

  /// The words the sign has beside it on the page.
  String get title => switch (look) {
    ChangeLook.fine ||
    ChangeLook.tight when _isChange => '${_time(_there)} to change',
    ChangeLook.late => '${_time(-_there)} too late',
    ChangeLook.short => '${_time(_there)} for a ${_about(_onFoot)} walk',
    ChangeLook.cancelled => '${rideLabel(to.ride!)} is cancelled',
    ChangeLook.fine || ChangeLook.tight
        when !hasWalk || from.isOffWheels && _there > _onFoot =>
      '${_time(_there)} until it leaves',
    _ => '${_about(_onFoot)} walk',
  };

  /// What its length is made of, from the top; none for a ride that doesn't
  /// run.
  List<ChangePart> get parts {
    const whole = 1.0;
    final blocks = ['a block a minute', ?_distance].join(', ');
    return switch (look) {
      ChangeLook.cancelled => const [],
      ChangeLook.late => [
        (
          from: 0,
          to: whole,
          text: 'No time to change',
          more: hasWalk ? 'and ${_about(_onFoot)} on foot to get there' : null,
        ),
      ],
      ChangeLook.short => [
        (
          from: 0,
          to: _there / _onFoot,
          text: '${_time(_there)} until it leaves',
          more: null,
        ),
        (
          from: _there / _onFoot,
          to: whole,
          text: '${_about(_onFoot - _there)} short',
          more: ['the walk takes ${_about(_onFoot)}', ?_distance].join(', '),
        ),
      ],
      ChangeLook.walk => [
        (from: 0, to: whole, text: '${_about(_onFoot)} on foot', more: blocks),
      ],
      ChangeLook.fine || ChangeLook.tight => [
        if (hasWalk)
          (
            from: 0,
            to: math.min(whole, _onFoot / math.max(1, _there)),
            text: '${_about(_onFoot)} on foot',
            more: blocks,
          ),
        if (_there > _onFoot)
          (
            from: _onFoot / _there,
            to: whole,
            text: '${_about(_there - _onFoot)} to spare',
            more: null,
          )
        else if (_isChange)
          (from: whole, to: whole, text: 'Nothing to spare', more: null),
      ],
    };
  }

  /// What the numbers don't say themselves; null where they do.
  String? get note {
    final planned = from.change?.plannedGap;
    final gap = from.change?.gap;
    final gotShorter = planned != null && gap != null && planned > gap;
    return switch (look) {
      ChangeLook.tight when gotShorter =>
        'It got shorter: ${formatDuration(planned.inSeconds)} were planned.',
      ChangeLook.late || ChangeLook.short when now.isBefore(to.starts) =>
        'By live times, which can still change.',
      _ when stretch.isGuess && hasWalk =>
        from.change?.platformUnknown ?? false
            ? '≈ is an estimate: a platform isn’t known yet.'
            : '≈ is an estimate: the way across isn’t known.',
      _ => null,
    };
  }
}

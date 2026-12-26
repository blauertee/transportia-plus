import 'dart:math' as math;

/// A place on the board, in lanes from its top left.
typedef Cell = math.Point<int>;

/// How many lines there are, as many as can be told apart in every accent and
/// without seeing red and green. More trains than that share them, as the two
/// strokes of the logo's T do.
const int kGameLines = 4;

/// A stroke of the logo: it stands on its track, and people ride in it.
class GameTrain {
  const GameTrain(
    this.line,
    this.start, {
    required this.isVertical,
    required this.length,
    required this.leavesForwards,
  });

  final int line;
  final Cell start;
  final bool isVertical;
  final int length;

  /// Whether it leaves to the right or down, rather than left or up.
  final bool leavesForwards;

  Cell cell(int index) =>
      isVertical ? start + Cell(0, index) : start + Cell(index, 0);

  Cell get end => cell(length - 1);

  Iterable<Cell> get cells => Iterable.generate(length, cell);
}

/// A white stop where people change between two trains.
class GameBridge {
  const GameBridge(this.from, this.to, this.fromCell, this.toCell);

  /// The two trains, as their places in [GameMap.trains].
  final int from;
  final int to;
  final Cell fromCell;
  final Cell toCell;

  /// This bridge as seen from [train], or null when it does not stop here.
  GameBridge? seenFrom(int train) {
    if (train == from) return this;
    if (train == to) return GameBridge(to, from, toCell, fromCell);
    return null;
  }
}

/// The trains of a level and the bridges between them.
class GameMap {
  GameMap(this.trains, this.bridges);

  /// The logo itself, as `tool/build_app_icons.py` draws it.
  factory GameMap.logo() => GameMap(
    const [
      GameTrain(
        0,
        Cell(2, 1),
        isVertical: true,
        length: 7,
        leavesForwards: false,
      ),
      GameTrain(
        1,
        Cell(3, 0),
        isVertical: true,
        length: 6,
        leavesForwards: true,
      ),
      GameTrain(
        0,
        Cell(0, 1),
        isVertical: false,
        length: 6,
        leavesForwards: false,
      ),
      GameTrain(
        1,
        Cell(1, 2),
        isVertical: false,
        length: 6,
        leavesForwards: true,
      ),
    ],
    const [
      GameBridge(2, 3, Cell(5, 1), Cell(5, 2)),
      GameBridge(0, 1, Cell(2, 4), Cell(3, 4)),
    ],
  );

  /// Up to [count] trains in [columns] lanes by [rows], each with a bridge to
  /// one that was there before it, so everyone can get everywhere.
  factory GameMap.random(
    math.Random random, {
    required int count,
    required int columns,
    required int rows,
  }) {
    var map = GameMap(const [], const []);
    for (var i = 0; i < _placingTries && map.trains.length < count; i++) {
      final isVertical = random.nextBool();
      final length =
          _shortestTrain + random.nextInt(_longestTrain - _shortestTrain + 1);
      final room = (isVertical ? rows : columns) - length;
      if (room < 0) continue;
      final lane = random.nextInt(isVertical ? columns : rows);
      final along = random.nextInt(room + 1);
      final train = GameTrain(
        map.trains.length % kGameLines,
        isVertical ? Cell(lane, along) : Cell(along, lane),
        isVertical: isVertical,
        length: length,
        // Trains on one track leave the same way, or they would collide.
        leavesForwards:
            map._sharingTrack(isVertical, lane)?.leavesForwards ??
            random.nextBool(),
      );
      map = map._with(train, random) ?? map;
    }
    return map;
  }

  static const int _placingTries = 500;
  static const int _shortestTrain = 4;
  static const int _longestTrain = 7;

  /// The least a train seats: with a single seat, nobody could change places.
  static const int _fewestSeats = 3;

  final List<GameTrain> trains;
  final List<GameBridge> bridges;

  /// Every train's seats: its cells that nothing else is drawn over.
  late final List<List<Cell>> seats = _seats();

  List<List<Cell>> _seats() {
    final uses = <Cell, int>{};
    for (final cell in [
      for (final train in trains) ...train.cells,
      for (final bridge in bridges) ...[bridge.fromCell, bridge.toCell],
    ]) {
      uses[cell] = (uses[cell] ?? 0) + 1;
    }
    return [
      for (final train in trains)
        [
          for (final cell in train.cells)
            if (uses[cell] == 1) cell,
        ],
    ];
  }

  GameTrain? _sharingTrack(bool isVertical, int lane) => trains
      .where((train) => train.isVertical == isVertical)
      .where((train) => (isVertical ? train.start.x : train.start.y) == lane)
      .firstOrNull;

  /// This map and [train], or null if it does not fit or no bridge reaches it.
  GameMap? _with(GameTrain train, math.Random random) {
    if (trains.isEmpty) return GameMap([train], const []);
    if (trains.any((other) => _isInTheWay(other, train))) return null;
    final bridge = _bridgeTo(train, random);
    if (bridge == null) return null;
    final map = GameMap([...trains, train], [...bridges, bridge]);
    final isRoomy = map.seats.every((seats) => seats.length >= _fewestSeats);
    return isRoomy ? map : null;
  }

  /// Whether [other] is on the same track too close by, or crosses [train]
  /// where one of them ends or people change.
  bool _isInTheWay(GameTrain other, GameTrain train) {
    if (other.isVertical == train.isVertical) {
      final taken = {...other.cells, other.cell(-1), other.cell(other.length)};
      return train.cells.any(taken.contains);
    }
    final shared = other.cells.toSet().intersection(train.cells.toSet());
    final keptClear = {
      train.start,
      train.end,
      other.start,
      other.end,
      for (final bridge in bridges) ...[bridge.fromCell, bridge.toCell],
    };
    return shared.any(keptClear.contains);
  }

  GameBridge? _bridgeTo(GameTrain train, math.Random random) {
    final alone = GameMap([...trains, train], bridges).seats;
    final possible = [
      for (var from = 0; from < trains.length; from++)
        for (final a in alone[from])
          for (final b in alone.last)
            if (a.squaredDistanceTo(b) == 1)
              GameBridge(from, trains.length, a, b),
    ];
    if (possible.isEmpty) return null;
    return possible[random.nextInt(possible.length)];
  }

  /// The bridges of [train], seen from it.
  List<GameBridge> bridgesOf(int train) => [
    for (final bridge in bridges) ?bridge.seenFrom(train),
  ];

  /// How many changes [train] is away from the nearest one of [line].
  int changesTo(int line, int train) => _changesTo[line][train];

  late final List<List<int>> _changesTo = List.generate(kGameLines, (line) {
    final changes = [
      for (final train in trains) train.line == line ? 0 : trains.length,
    ];
    // Every round reaches at least one bridge further.
    for (var round = 0; round < trains.length; round++) {
      for (final GameBridge(:from, :to) in bridges) {
        changes[from] = math.min(changes[from], changes[to] + 1);
        changes[to] = math.min(changes[to], changes[from] + 1);
      }
    }
    return changes;
  });
}

/// Someone on the way to a train of [line].
class Passenger {
  Passenger(this.line, this.train, this.seat);

  final int line;

  /// The train they are in and their seat there, as places in
  /// [GameMap.trains] and [GameMap.seats].
  int train;
  int seat;
}

/// A level of the game behind the logo: everyone has to get to a train of
/// their own line, one free seat at a time.
///
/// It is made backwards. Everyone starts out in the right train, and every
/// change takes someone further away from it. A change brings one person at
/// most one train closer, so there is no shorter way back than
/// [changesNeeded], and there always is that one.
class LogoGame {
  /// The same [level] is always the same one.
  factory LogoGame(int level) {
    final random = math.Random(level);
    final map = level == 1 ? GameMap.logo() : _mapOf(level, random);
    final wanted = math.min(level + 1, _mostChanges);
    late LogoGame best;
    for (var i = 0; i < _shufflingTries; i++) {
      final game = LogoGame._(level, map, _seated(map, random));
      game._shuffle(wanted, random);
      if (i == 0 || game.changesNeeded > best.changesNeeded) best = game;
      if (best.changesNeeded == wanted) break;
    }
    final needed = best.changesNeeded;
    return best..changesLeft = needed + 1 + (needed / _changesPerSpare).ceil();
  }

  LogoGame._(this.level, this.map, this.passengers);

  /// About as many as the fullest board holds. Asking for more would only
  /// take longer to make, and vary more from level to level.
  static const int _mostChanges = 40;

  /// One change to spare for this many. Going the wrong way and back takes
  /// two.
  static const int _changesPerSpare = 4;

  static const int _fewestTrains = 3;
  static const int _mostTrains = 12;
  static const int _levelsPerTrain = 3;

  /// The board gets a lane wider for every few trains.
  static const int _fewestColumns = 5;
  static const int _mostColumns = 9;
  static const int _trainsPerColumn = 3;
  static const int _moreRowsThanColumns = 3;

  static const int _drawingTries = 20;
  static const int _shufflingTries = 30;

  /// More trains every few levels, on a board that has to fit a phone.
  static GameMap _mapOf(int level, math.Random random) {
    final count = math.min(
      _fewestTrains + (level - 2) ~/ _levelsPerTrain,
      _mostTrains,
    );
    final columns = math.min(
      _fewestColumns + count ~/ _trainsPerColumn,
      _mostColumns,
    );
    late GameMap fullest;
    for (var i = 0; i < _drawingTries; i++) {
      final map = GameMap.random(
        random,
        count: count,
        columns: columns,
        rows: columns + _moreRowsThanColumns,
      );
      if (i == 0 || map.trains.length > fullest.trains.length) fullest = map;
      if (fullest.trains.length == count) break;
    }
    return fullest;
  }

  /// Everyone in a train of their own line, with one more seat free than
  /// there are trains: any fewer, and full boards cannot be played any more.
  static List<Passenger> _seated(GameMap map, math.Random random) {
    final everyone = [
      for (final (train, seats) in map.seats.indexed)
        for (var seat = 0; seat < seats.length; seat++)
          Passenger(map.trains[train].line, train, seat),
    ]..shuffle(random);
    return everyone.sublist(map.trains.length + 1);
  }

  final int level;
  final GameMap map;
  final List<Passenger> passengers;
  int changesLeft = 0;

  /// The fewest changes that bring everyone home.
  int get changesNeeded => passengers.fold(
    0,
    (sum, passenger) => sum + map.changesTo(passenger.line, passenger.train),
  );

  bool isHome(Passenger passenger) =>
      map.trains[passenger.train].line == passenger.line;

  bool get isSolved => passengers.every(isHome);
  bool get isLost => changesNeeded > changesLeft;

  Passenger? inSeat(int train, int seat) => passengers
      .where((other) => other.train == train && other.seat == seat)
      .firstOrNull;

  /// The bridges [passenger] can take, to a train with a free seat.
  List<GameBridge> waysFor(Passenger passenger) => [
    for (final way in map.bridgesOf(passenger.train))
      if (_riding(way.to) < map.seats[way.to].length) way,
  ];

  /// Whether [way] is what [passenger] surely wants: it brings them closer to
  /// their line, or there is no other bridge.
  bool isObvious(Passenger passenger, GameBridge way) =>
      _further(passenger, way) < 0 || map.bridgesOf(way.from).length == 1;

  /// How many changes further from their line [way] takes [passenger].
  int _further(Passenger passenger, GameBridge way) =>
      map.changesTo(passenger.line, way.to) -
      map.changesTo(passenger.line, way.from);

  /// Takes [passenger] over [bridge] to the free seat nearest to it.
  void change(Passenger passenger, GameBridge bridge) {
    final seats = map.seats[bridge.to];
    int walk(int seat) => seats[seat].squaredDistanceTo(bridge.toCell);
    passenger
      ..seat = [
        for (var seat = 0; seat < seats.length; seat++)
          if (inSeat(bridge.to, seat) == null) seat,
      ].reduce((a, b) => walk(b) < walk(a) ? b : a)
      ..train = bridge.to;
    changesLeft--;
  }

  int _riding(int train) =>
      passengers.where((passenger) => passenger.train == train).length;

  void _shuffle(int changes, math.Random random) {
    for (var i = 0; i < changes; i++) {
      final ways = [
        for (final passenger in passengers)
          for (final way in waysFor(passenger))
            if (_further(passenger, way) > 0) (passenger, way),
      ];
      if (ways.isEmpty) return;
      final (passenger, way) = ways[random.nextInt(ways.length)];
      change(passenger, way);
    }
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/logo_game.dart';

/// Enough levels to see every number of trains and the fullest boards.
const int _kLevels = 80;

/// Brings everyone home with changes that each take someone closer, going
/// back on any that lead nowhere; [game] is left solved.
bool _solve(LogoGame game) {
  if (game.isSolved) return true;
  for (final passenger in game.passengers) {
    for (final way in game.waysFor(passenger)) {
      final line = passenger.line;
      if (game.map.changesTo(line, way.to) >=
          game.map.changesTo(line, way.from)) {
        continue;
      }
      final Passenger(:train, :seat) = passenger;
      game.change(passenger, way);
      if (_solve(game)) return true;
      passenger
        ..train = train
        ..seat = seat;
      game.changesLeft++;
    }
  }
  return false;
}

void main() {
  final games = [for (var i = 1; i <= _kLevels; i++) LogoGame(i)];

  test('a level is the same every time', () {
    String describe(LogoGame game) => [
      for (final train in game.map.trains) '${train.line} ${train.start}',
      for (final p in game.passengers) '${p.line} ${p.train} ${p.seat}',
    ].join(', ');

    expect(describe(LogoGame(9)), describe(LogoGame(9)));
    expect(describe(LogoGame(9)), isNot(describe(LogoGame(10))));
  });

  test('every level has someone in the wrong train and changes to spare', () {
    for (final game in games) {
      expect(game.isSolved, isFalse, reason: 'level ${game.level}');
      expect(game.changesLeft, greaterThan(game.changesNeeded));
    }
  });

  test('levels get harder', () {
    LogoGame level(int number) => games[number - 1];
    for (final (easier, harder) in [(1, 5), (5, 15), (15, 30), (30, 39)]) {
      expect(
        level(harder).changesNeeded,
        greaterThan(level(easier).changesNeeded),
      );
    }
    // From there on the board is as full as it gets.
    for (final game in games.skip(39)) {
      expect(game.changesNeeded, closeTo(40, 5), reason: '${game.level}');
    }
  });

  test('a level can be won in the fewest changes', () {
    for (final game in games.take(6)) {
      final needed = game.changesNeeded;
      final left = game.changesLeft;
      expect(_solve(game), isTrue, reason: 'level ${game.level}');
      expect(game.changesLeft, left - needed);
    }
  });

  test('everyone has a seat of their own that nothing covers', () {
    for (final game in games) {
      final seats = game.map.seats.expand((seats) => seats).toList();
      expect(seats.toSet(), hasLength(seats.length));
      final taken = {for (final p in game.passengers) (p.train, p.seat)};
      expect(taken, hasLength(game.passengers.length));
    }
  });

  test('trains on one track leave the same way', () {
    for (final game in games) {
      final ways = <(bool, int), bool>{};
      for (final train in game.map.trains) {
        final lane = train.isVertical ? train.start.x : train.start.y;
        final way = ways.putIfAbsent((
          train.isVertical,
          lane,
        ), () => train.leavesForwards);
        expect(train.leavesForwards, way, reason: 'level ${game.level}');
      }
    }
  });

  test('a change takes a free seat and one of the changes left', () {
    final game = LogoGame(1);
    final left = game.changesLeft;
    final passenger = game.passengers.firstWhere((p) => !game.isHome(p));
    final way = game.waysFor(passenger).single;

    game.change(passenger, way);

    expect(passenger.train, way.to);
    expect(game.inSeat(passenger.train, passenger.seat), passenger);
    expect(game.isHome(passenger), isTrue);
    expect(game.changesLeft, left - 1);
  });

  test('nobody can change to a full train', () {
    for (final game in games) {
      for (final passenger in game.passengers) {
        for (final way in game.waysFor(passenger)) {
          final riding = game.passengers.where((p) => p.train == way.to).length;
          expect(riding, lessThan(game.map.seats[way.to].length));
        }
      }
    }
  });

  test('a level is lost once the changes left cannot be enough', () {
    final game = LogoGame(1);
    final passenger = game.passengers.firstWhere(game.isHome);
    while (game.changesLeft >= game.changesNeeded) {
      expect(game.isLost, isFalse);
      game.change(passenger, game.waysFor(passenger).single);
    }
    expect(game.isLost, isTrue);
    expect(game.changesLeft, greaterThan(0));
  });

  test('only a way closer, or the only bridge, is obvious', () {
    for (final game in games) {
      for (final passenger in game.passengers) {
        for (final way in game.waysFor(passenger)) {
          final line = passenger.line;
          final isCloser =
              game.map.changesTo(line, way.to) <
              game.map.changesTo(line, way.from);
          final bridges = game.map.bridges
              .where((b) => b.from == way.from || b.to == way.from)
              .length;
          expect(game.isObvious(passenger, way), isCloser || bridges == 1);
        }
      }
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/hint_prefs.dart';
import 'package:opengym/stores/hint_store.dart';
import 'package:opengym/stores/tap_counter.dart';

void main() {
  group('TapCounter', () {
    late DateTime now;
    late TapCounter c;
    setUp(() {
      now = DateTime(2026, 12, 2, 10);
      c = TapCounter(now: () => now);
    });

    test('five taps in six seconds fire; four do not', () {
      for (int i = 0; i < 4; i++) {
        expect(c.tap('kg+'), isFalse);
        now = now.add(const Duration(seconds: 1));
      }
      expect(c.tap('kg+'), isTrue);
    });

    test('slow taps do not fire', () {
      for (int i = 0; i < 10; i++) {
        expect(c.tap('kg+'), isFalse);
        now = now.add(const Duration(seconds: 2));
      }
    });

    test('another button or direction starts over', () {
      for (int i = 0; i < 4; i++) {
        c.tap('kg+');
      }
      expect(c.tap('kg-'), isFalse);
      expect(c.tap('kg+'), isFalse);
    });

    test('starts over after it fires', () {
      for (int i = 0; i < 5; i++) {
        c.tap('kg+');
      }
      expect(c.tap('kg+'), isFalse);
    });
  });

  group('HintStore', () {
    test('offer makes the hint current and counts a show', () async {
      final HintStore s = HintStore(InMemoryHintRepository());
      s.offer(holdToStep10);
      expect(s.current?.id, holdToStep10);
      expect(s.stateOf(holdToStep10).shown, 1);
      s.offer(holdToStep10);
      expect(s.stateOf(holdToStep10).shown, 1);
    });

    test('one hint at a time', () {
      final HintStore s = HintStore(InMemoryHintRepository());
      s.offer(holdToStep10);
      s.offer(holdToStep5Min);
      expect(s.current?.id, holdToStep10);
      expect(s.stateOf(holdToStep5Min).shown, 0);
    });

    test('shows at most three times; hide is not a dismissal', () {
      final HintStore s = HintStore(InMemoryHintRepository());
      for (int i = 0; i < 3; i++) {
        s.offer(holdToStep10);
        expect(s.current, isNotNull);
        s.hide();
      }
      s.offer(holdToStep10);
      expect(s.current, isNull);
      expect(s.stateOf(holdToStep10).dismissed, isFalse);
    });

    test('dismiss hides it for good', () {
      final HintStore s = HintStore(InMemoryHintRepository());
      s.offer(holdToStep10);
      s.dismiss();
      expect(s.current, isNull);
      s.offer(holdToStep10);
      expect(s.current, isNull);
    });

    test('learned hides it and it never shows again', () {
      final HintStore s = HintStore(InMemoryHintRepository());
      s.offer(holdToStep10);
      s.learned(holdToStep10);
      expect(s.current, isNull);
      s.offer(holdToStep10);
      expect(s.current, isNull);
    });

    test('learned before any show keeps the hint away', () {
      final HintStore s = HintStore(InMemoryHintRepository());
      s.learned(holdToStep5Min);
      s.offer(holdToStep5Min);
      expect(s.current, isNull);
    });

    test('state survives a restart through the repository', () async {
      final InMemoryHintRepository repo = InMemoryHintRepository();
      final HintStore a = HintStore(repo);
      a.offer(holdToStep10);
      a.hide();
      a.offer(holdToStep5Min);
      a.dismiss();
      a.learned(holdToStep10);
      await Future<void>.delayed(Duration.zero);
      final HintStore b = HintStore(repo);
      await b.load();
      expect(b.stateOf(holdToStep10).shown, 1);
      expect(b.stateOf(holdToStep10).learned, isTrue);
      expect(b.stateOf(holdToStep5Min).dismissed, isTrue);
    });

    test('an unknown id is ignored', () {
      final HintStore s = HintStore(InMemoryHintRepository());
      s.offer('nope');
      expect(s.current, isNull);
    });
  });
}

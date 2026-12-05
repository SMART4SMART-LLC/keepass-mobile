// The password generator: character set, pattern, exclusions, profiles.
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/core/pw_generator.dart';

/// A source that always gives the first character of a set.
class _First implements PwRandomSource {
  @override
  int next(int maxExcl) => 0;
}

PwProfile _pattern(String p) => PwProfile()
  ..type = PwGeneratorType.pattern
  ..pattern = p;

String _gen(PwProfile p) {
  final r = pwGenerate(p);
  expect(r.error, PwgError.success);
  return r.password;
}

void main() {
  group('character set', () {
    test('default profile: 20 letters and digits', () {
      final pw = _gen(PwProfile());
      expect(pw.length, 20);
      expect(RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(pw), isTrue);
    });

    test('length 0 gives an empty password', () {
      expect(_gen(PwProfile()..length = 0), '');
    });

    test('only characters of the set are used', () {
      final p = PwProfile()
        ..length = 400
        ..charSet = PwCharSet('${PwCharSet.digits}-_ ');
      expect(RegExp(r'^[0-9\-_ ]{400}$').hasMatch(_gen(p)), isTrue);
    });

    test('exclude look-alike characters and own characters', () {
      final p = PwProfile()
        ..length = 2000
        ..charSet = PwCharSet(PwCharSet.upperCase + PwCharSet.lowerCase + PwCharSet.digits + PwCharSet.special)
        ..excludeLookAlike = true
        ..excludeCharacters = 'abc%';
      expect(RegExp(r'[O0Il1|abc%]').hasMatch(_gen(p)), isFalse);
    });

    test('each character at most once', () {
      final p = PwProfile()
        ..length = 10
        ..charSet = PwCharSet(PwCharSet.digits)
        ..noRepeatingCharacters = true;
      final pw = _gen(p);
      expect(pw.split('').toSet().length, 10);
      p.length = 11;
      expect(pwGenerate(p).error, PwgError.tooFewCharacters);
    });

    test('an empty set and a set with a tab are errors', () {
      expect(pwGenerate(PwProfile()..charSet = PwCharSet()).error, PwgError.tooFewCharacters);
      expect(pwGenerate(PwProfile()..charSet = PwCharSet('ab\t')).error, PwgError.invalidCharSet);
    });

    test('the random source selects the characters', () {
      final p = PwProfile()
        ..length = 3
        ..charSet = PwCharSet('XYZ');
      expect(pwGenerate(p, random: _First()).password, 'XXX');
    });
  });

  group('pattern', () {
    test('placeholders', () {
      expect(RegExp(r'^\d{4}$').hasMatch(_gen(_pattern('dddd'))), isTrue);
      expect(RegExp(r'^[0-9A-F]{10}$').hasMatch(_gen(_pattern('H{10}'))), isTrue);
      expect(RegExp(r'^[a-z][A-Z][aeiou][BCDFGHJKLMNPQRSTVWXYZ]$').hasMatch(_gen(_pattern('luvz'))), isTrue);
      expect(RegExp(r'^[,.;:]{30}$').hasMatch(_gen(_pattern('p{30}'))), isTrue);
    });

    test('escape, repeat and an empty repeat', () {
      expect(_gen(_pattern(r'\a{3}\-\{')), 'aaa-{');
      expect(_gen(_pattern('d{0}')), '');
      expect(_gen(_pattern('')), '');
    });

    test('own character set with removed characters', () {
      expect(RegExp(r'^[0-9,.;:]{300}$').hasMatch(_gen(_pattern('[dp]{300}'))), isTrue);
      final pw = _gen(_pattern(r'[A^\0\Ov]{2000}'));
      expect(RegExp(r'^[A-Za-z0-9]{2000}$').hasMatch(pw), isTrue);
      expect(RegExp(r'[0Oaeiou]').hasMatch(pw), isFalse);
    });

    test('the MAC address profile of KeePass', () {
      final mac = builtInProfiles().firstWhere((p) => p.name == 'MAC Address (built-in)');
      expect(RegExp(r'^[0-9A-F]2(-[0-9A-F]{2}){5}$').hasMatch(_gen(mac)), isTrue);
    });

    test('invalid patterns', () {
      for (final p in ['q', 'd{', 'd{x}', 'd{}', 'd{3', '[d', r'd\', '[d^p^l]', '[q]']) {
        expect(pwGenerate(_pattern(p)).error, PwgError.invalidPattern, reason: p);
      }
    });

    test('a pattern that is too long is refused', () {
      expect(pwGenerate(_pattern('d{30001}')).error, PwgError.tooLong);
      expect(_gen(_pattern('d{30000}')).length, 30000);
    });

    test('permute keeps the characters', () {
      final p = _pattern(r'\a\b\c\d\e\f')..patternPermutePassword = true;
      expect((_gen(p).split('')..sort()).join(), 'abcdef');
    });

    test('each character at most once, exclusions', () {
      final p = _pattern('d{10}')..noRepeatingCharacters = true;
      expect(_gen(p).split('').toSet().length, 10);
      expect(pwGenerate(_pattern('d{11}')..noRepeatingCharacters = true).error, PwgError.tooFewCharacters);
      final q = _pattern('d{500}')
        ..excludeLookAlike = true
        ..excludeCharacters = '9';
      expect(RegExp(r'[019]').hasMatch(_gen(q)), isFalse);
    });
  });

  group('profiles', () {
    test('built-in profiles', () {
      expect(builtInProfiles().map((p) => p.name), [
        'Hex Key - 40-Bit (built-in)',
        'Hex Key - 128-Bit (built-in)',
        'Hex Key - 256-Bit (built-in)',
        'MAC Address (built-in)',
      ]);
      expect(isBuiltInProfile('mac address'), isTrue);
      expect(isBuiltInProfile('MAC Address (built-in)'), isTrue);
      expect(isBuiltInProfile('My profile'), isFalse);
    });

    test('derive from a password', () {
      final p = PwProfile.deriveFromPassword('Ab1-_ x!(\u00E4\u20AC');
      expect(p.type, PwGeneratorType.charSet);
      expect(p.length, 11);
      final cs = p.charSet;
      expect(cs.containsAll(PwCharSet.upperCase + PwCharSet.lowerCase + PwCharSet.digits), isTrue);
      expect(cs.containsAll('-_ '), isTrue);
      expect(cs.containsAll(PwCharSet.special + PwCharSet.brackets + PwCharSet.latin1S), isTrue);
      expect(cs.containsAll('\u20AC'), isTrue);
      expect(cs.size, 26 + 26 + 10 + 3 + PwCharSet.special.length + 8 + 94 + 1);
    });

    test('the file form keeps the settings', () {
      final p = PwProfile()
        ..name = 'Bank'
        ..length = 33
        ..charSet = PwCharSet('${PwCharSet.upperCase}${PwCharSet.digits}-xy')
        ..pattern = 'd{4}'
        ..patternPermutePassword = true
        ..excludeLookAlike = true
        ..noRepeatingCharacters = true
        ..excludeCharacters = 'Q'
        ..collectUserEntropy = true;
      final j = p.toJson();
      expect(j['CharSetRanges'], 'U_D__m____');
      expect(j['CharSetAdditional'], 'xy');
      expect(j['GeneratorType'], 'CharSet');
      final q = PwProfile.fromJson(j);
      expect(q.name, 'Bank');
      expect(q.length, 33);
      expect(q.charSet.toString().split('').toSet(), p.charSet.toString().split('').toSet());
      expect(q.pattern, 'd{4}');
      expect(q.patternPermutePassword && q.excludeLookAlike && q.noRepeatingCharacters, isTrue);
      expect(q.excludeCharacters, 'Q');
      expect(q.collectUserEntropy, isTrue);
      expect(PwProfile.fromJson(const {}).toJson()['CharSetRanges'], 'ULD_______');
    });

    test('Latin-1 Supplement has 94 characters', () {
      expect(PwCharSet.latin1S.length, 94);
      expect(PwCharSet.latin1S.contains('\u00A0') || PwCharSet.latin1S.contains('\u00AD'), isFalse);
    });
  });

  group('random stream and placeholders', () {
    test('numbers stay below the limit and reach all values', () {
      final r = PwRandom([1, 2, 3]);
      final seen = <int>{};
      for (var i = 0; i < 2000; i++) {
        final v = r.next(7);
        expect(v >= 0 && v < 7, isTrue);
        seen.add(v);
      }
      expect(seen.length, 7);
      expect(() => r.next(0), throwsArgumentError);
    });

    test('placeholder forms are found', () {
      for (final s in ['a{TITLE}b', '{username}', '{S:pin}', '{REF:P@I:0123}', 'x%TEMP%y', '{DT_UTC_YEAR}', '{C:x}']) {
        expect(containsPlaceholder(s), isTrue, reason: s);
      }
      for (final s in ['{x}', 'a{b}c%', '{TITLE', '100%', '{}']) {
        expect(containsPlaceholder(s), isFalse, reason: s);
      }
    });

    test('a character set password with a placeholder is generated again', () {
      // The source gives "{TITLE}" first, then only "a".
      final src = _Script([0, 1, 2, 1, 3, 4, 5]);
      final p = PwProfile()
        ..length = 7
        ..charSet = PwCharSet('{TILE}a');
      final r = pwGenerateAcceptable(p, random: src);
      expect(r.result.password, 'aaaaaaa');
      expect(r.placeholder, isFalse);
      final q = pwGenerateAcceptable(_pattern(r'\{\T\I\T\L\E\}'));
      expect(q.result.password, '{TITLE}');
      expect(q.placeholder, isTrue);
    });
  });
}

/// Gives the listed numbers, then the last index of each set.
class _Script implements PwRandomSource {
  _Script(this._values);

  final List<int> _values;
  int _i = 0;

  @override
  int next(int maxExcl) => _i < _values.length ? _values[_i++] : maxExcl - 1;
}

// Password generator: a translation of the KeePass 2.61.1 generator
// (KeePassLib, Cryptography/PasswordGenerator) to Dart. A character is a
// UTF-16 code unit, as in KeePass.
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// An ordered set of characters (KeePass PwCharSet).
class PwCharSet {
  PwCharSet([String chars = '']) {
    add(chars);
  }

  static const upperCase = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const lowerCase = 'abcdefghijklmnopqrstuvwxyz';
  static const digits = '0123456789';
  static const upperConsonants = 'BCDFGHJKLMNPQRSTVWXYZ';
  static const lowerConsonants = 'bcdfghjklmnpqrstvwxyz';
  static const upperVowels = 'AEIOU';
  static const lowerVowels = 'aeiou';
  static const punctuation = ',.;:';
  static const brackets = '[]{}()<>';
  static const special = '!"#\$%&\'*+,./:;=?@\\^`|~';
  static const printableAsciiSpecial = '!"#\$%&\'()*+,-./:;<=>?@[\\]^_`{|}~';
  static const upperHex = '0123456789ABCDEF';
  static const lowerHex = '0123456789abcdef';
  static const lookAlike = 'O0Il1|';

  /// Latin-1 Supplement without U+00A0 (no-break space) and U+00AD (soft
  /// hyphen).
  static final String latin1S = String.fromCharCodes([
    for (var c = 0xA1; c <= 0xFF; c++)
      if (c != 0xAD) c,
  ]);

  final List<int> _chars = [];
  final Set<int> _set = {};

  int get size => _chars.length;

  int operator [](int i) => _chars[i];

  void clear() {
    _chars.clear();
    _set.clear();
  }

  bool contains(int ch) => _set.contains(ch);

  bool containsAll(String chars) => chars.codeUnits.every(_set.contains);

  void addChar(int ch) {
    if (ch == 0) return;
    if (_set.add(ch)) _chars.add(ch);
  }

  void add(String chars) {
    for (final c in chars.codeUnits) {
      addChar(c);
    }
  }

  /// Adds the characters of a pattern placeholder. False for an unknown
  /// placeholder.
  bool addCharSet(int id) {
    switch (String.fromCharCode(id)) {
      case 'a':
        add(lowerCase + digits);
      case 'A':
        add(lowerCase + upperCase + digits);
      case 'U':
        add(upperCase + digits);
      case 'c':
        add(lowerConsonants);
      case 'C':
        add(lowerConsonants + upperConsonants);
      case 'z':
        add(upperConsonants);
      case 'd':
        add(digits);
      case 'h':
        add(lowerHex);
      case 'H':
        add(upperHex);
      case 'l':
        add(lowerCase);
      case 'L':
        add(lowerCase + upperCase);
      case 'u':
        add(upperCase);
      case 'p':
        add(punctuation);
      case 'b':
        add(brackets);
      case 's':
        add(printableAsciiSpecial);
      case 'S':
        add(upperCase + lowerCase + digits + printableAsciiSpecial);
      case 'v':
        add(lowerVowels);
      case 'V':
        add(lowerVowels + upperVowels);
      case 'Z':
        add(upperVowels);
      case 'x':
        add(latin1S);
      default:
        return false;
    }
    return true;
  }

  bool removeChar(int ch) {
    if (!_set.remove(ch)) return false;
    _chars.remove(ch);
    return true;
  }

  /// Removes the characters. False when one of them was not in the set.
  bool remove(String chars) {
    var all = true;
    for (final c in chars.codeUnits) {
      if (!removeChar(c)) all = false;
    }
    return all;
  }

  bool removeIfAllExist(String chars) {
    if (!containsAll(chars)) return false;
    return remove(chars);
  }

  @override
  String toString() => String.fromCharCodes(_chars);

  /// The character groups as the ten flag characters of the KeePass
  /// configuration file. The groups are removed from this set; the rest is
  /// the text of "also include the following characters".
  String packAndRemoveCharRanges() {
    final sb = StringBuffer();
    sb.write(removeIfAllExist(upperCase) ? 'U' : '_');
    sb.write(removeIfAllExist(lowerCase) ? 'L' : '_');
    sb.write(removeIfAllExist(digits) ? 'D' : '_');
    sb.write(removeIfAllExist(special) ? 'S' : '_');
    sb.write(removeIfAllExist(punctuation) ? 'P' : '_');
    sb.write(removeIfAllExist('-') ? 'm' : '_');
    sb.write(removeIfAllExist('_') ? 'u' : '_');
    sb.write(removeIfAllExist(' ') ? 's' : '_');
    sb.write(removeIfAllExist(brackets) ? 'B' : '_');
    sb.write(removeIfAllExist(latin1S) ? 'H' : '_');
    return sb.toString();
  }

  void unpackCharRanges(String ranges) {
    if (ranges.length < 10) return;
    if (ranges[0] != '_') add(upperCase);
    if (ranges[1] != '_') add(lowerCase);
    if (ranges[2] != '_') add(digits);
    if (ranges[3] != '_') add(special);
    if (ranges[4] != '_') add(punctuation);
    if (ranges[5] != '_') add('-');
    if (ranges[6] != '_') add('_');
    if (ranges[7] != '_') add(' ');
    if (ranges[8] != '_') add(brackets);
    if (ranges[9] != '_') add(latin1S);
  }
}

enum PwGeneratorType { charSet, pattern, custom }

/// The settings of the generator (KeePass PwProfile).
class PwProfile {
  PwProfile();

  /// The longest password of the character set generator (the limit of the
  /// KeePass dialog). The pattern generator of this app has the same limit.
  static const maxLength = 30000;

  String name = '';
  PwGeneratorType type = PwGeneratorType.charSet;
  bool collectUserEntropy = false;
  int length = 20;
  PwCharSet charSet = PwCharSet(PwCharSet.upperCase + PwCharSet.lowerCase + PwCharSet.digits);
  String pattern = '';
  bool patternPermutePassword = false;
  bool excludeLookAlike = false;
  bool noRepeatingCharacters = false;
  String excludeCharacters = '';

  PwProfile clone() => PwProfile()
    ..name = name
    ..type = type
    ..collectUserEntropy = collectUserEntropy
    ..length = length
    ..charSet = PwCharSet(charSet.toString())
    ..pattern = pattern
    ..patternPermutePassword = patternPermutePassword
    ..excludeLookAlike = excludeLookAlike
    ..noRepeatingCharacters = noRepeatingCharacters
    ..excludeCharacters = excludeCharacters;

  /// These options make generated passwords weaker.
  bool get hasSecurityReducingOption =>
      excludeLookAlike || noRepeatingCharacters || excludeCharacters.isNotEmpty;

  /// The field names of the KeePass configuration file.
  Map<String, Object?> toJson() {
    final pcs = PwCharSet(charSet.toString());
    final ranges = pcs.packAndRemoveCharRanges();
    return {
      'Name': name,
      'GeneratorType': switch (type) {
        PwGeneratorType.charSet => 'CharSet',
        PwGeneratorType.pattern => 'Pattern',
        PwGeneratorType.custom => 'Custom',
      },
      'CollectUserEntropy': collectUserEntropy,
      'Length': length,
      'CharSetRanges': ranges,
      'CharSetAdditional': pcs.toString(),
      'Pattern': pattern,
      'PatternPermutePassword': patternPermutePassword,
      'ExcludeLookAlike': excludeLookAlike,
      'NoRepeatingCharacters': noRepeatingCharacters,
      'ExcludeCharacters': excludeCharacters,
    };
  }

  factory PwProfile.fromJson(Map<String, Object?> j) {
    final p = PwProfile();
    p.name = j['Name'] as String? ?? '';
    p.type = switch (j['GeneratorType']) {
      'Pattern' => PwGeneratorType.pattern,
      'Custom' => PwGeneratorType.custom,
      _ => PwGeneratorType.charSet,
    };
    p.collectUserEntropy = j['CollectUserEntropy'] as bool? ?? false;
    p.length = ((j['Length'] as num?)?.toInt() ?? 20).clamp(0, maxLength);
    final ranges = j['CharSetRanges'];
    final additional = j['CharSetAdditional'];
    if (ranges is String || additional is String) {
      final pcs = PwCharSet(additional is String ? additional : '');
      if (ranges is String) pcs.unpackCharRanges(ranges);
      p.charSet = pcs;
    }
    p.pattern = j['Pattern'] as String? ?? '';
    p.patternPermutePassword = j['PatternPermutePassword'] as bool? ?? false;
    p.excludeLookAlike = j['ExcludeLookAlike'] as bool? ?? false;
    p.noRepeatingCharacters = j['NoRepeatingCharacters'] as bool? ?? false;
    p.excludeCharacters = j['ExcludeCharacters'] as String? ?? '';
    return p;
  }

  /// A character set profile with the length and the character groups of
  /// [password] (KeePass "Derive from previous password").
  static PwProfile deriveFromPassword(String password) {
    final p = PwProfile();
    p.type = PwGeneratorType.charSet;
    p.length = password.length.clamp(0, maxLength);
    final pcs = p.charSet..clear();
    for (final ch in password.codeUnits) {
      final s = String.fromCharCode(ch);
      if (ch >= 0x41 && ch <= 0x5A) {
        pcs.add(PwCharSet.upperCase);
      } else if (ch >= 0x61 && ch <= 0x7A) {
        pcs.add(PwCharSet.lowerCase);
      } else if (ch >= 0x30 && ch <= 0x39) {
        pcs.add(PwCharSet.digits);
      } else if (PwCharSet.special.contains(s)) {
        pcs.add(PwCharSet.special);
      } else if (s == ' ' || s == '-' || s == '_') {
        pcs.addChar(ch);
      } else if (PwCharSet.brackets.contains(s)) {
        pcs.add(PwCharSet.brackets);
      } else if (PwCharSet.latin1S.contains(s)) {
        pcs.add(PwCharSet.latin1S);
      } else {
        pcs.addChar(ch);
      }
    }
    return p;
  }
}

enum PwgError {
  success,
  unknown,
  tooFewCharacters,
  unknownAlgorithm,
  invalidCharSet,
  invalidPattern,

  /// Not in KeePass: the pattern gives more than [PwProfile.maxLength]
  /// characters. KeePass has no limit and can stop responding.
  tooLong,
}

/// The text of a generator error, as KeePass shows it.
String pwgErrorText(PwgError e) => switch (e) {
      PwgError.success => '',
      PwgError.tooFewCharacters => 'There are too few characters in the character set.',
      PwgError.unknownAlgorithm => 'The algorithm is unknown.',
      PwgError.invalidCharSet => 'The character set is invalid.',
      PwgError.invalidPattern => 'The pattern is invalid.',
      PwgError.tooLong => 'The pattern gives more than ${PwProfile.maxLength} characters.',
      PwgError.unknown => 'An unknown error occurred.',
    };

/// Source of random numbers for the generator.
abstract class PwRandomSource {
  /// A uniform random number r with 0 <= r < [maxExcl].
  int next(int maxExcl);
}

/// Random stream of one generator call. The key is 128 bytes of the secure
/// random source of the system. The SHA-512 of the additional entropy of
/// the user is mixed into it (XOR), as in KeePass. The stream is
/// HMAC-SHA-512 of a block counter (KeePass uses ChaCha20).
class PwRandom implements PwRandomSource {
  PwRandom([List<int>? userEntropy]) {
    final rnd = Random.secure();
    final key = Uint8List(128);
    for (var i = 0; i < key.length; i++) {
      key[i] = rnd.nextInt(256);
    }
    if (userEntropy != null && userEntropy.isNotEmpty) {
      final h = sha512.convert(userEntropy).bytes;
      for (var i = 0; i < h.length; i++) {
        key[i] ^= h[i];
      }
    }
    _hmac = Hmac(sha512, key);
  }

  late final Hmac _hmac;
  int _counter = 0;
  List<int> _block = const [];
  int _pos = 0;

  int _uint32() {
    if (_pos + 4 > _block.length) {
      final c = ByteData(8)..setUint64(0, _counter++);
      _block = _hmac.convert(c.buffer.asUint8List()).bytes;
      _pos = 0;
    }
    final v = (_block[_pos] << 24) | (_block[_pos + 1] << 16) | (_block[_pos + 2] << 8) | _block[_pos + 3];
    _pos += 4;
    return v;
  }

  @override
  int next(int maxExcl) {
    if (maxExcl <= 0 || maxExcl > _range) throw ArgumentError.value(maxExcl, 'maxExcl');
    // Values of the last, incomplete block of the range are drawn again, so
    // that each result has the same probability.
    final limit = _range - (_range % maxExcl);
    while (true) {
      final v = _uint32();
      if (v < limit) return v % maxExcl;
    }
  }

  static const _range = 0x100000000;
}

class PwResult {
  const PwResult(this.error, this.password);

  final PwgError error;
  final String password;

  bool get ok => error == PwgError.success;
}

/// KeePass PwGenerator.Generate. A custom algorithm (plugin) does not exist
/// in this app.
PwResult pwGenerate(PwProfile profile, {List<int>? userEntropy, PwRandomSource? random}) {
  final rnd = random ?? PwRandom(userEntropy);
  return switch (profile.type) {
    PwGeneratorType.charSet => _generateCharSet(profile, rnd),
    PwGeneratorType.pattern => _generatePattern(profile, rnd),
    PwGeneratorType.custom => const PwResult(PwgError.unknownAlgorithm, ''),
  };
}

/// Checks the set and applies the exclusions of the profile. False for a
/// set with a character that a password cannot hold.
bool _prepareCharSet(PwCharSet pcs, PwProfile profile) {
  for (var i = 0; i < pcs.size; i++) {
    final ch = pcs[i];
    final surrogate = ch >= 0xD800 && ch <= 0xDFFF;
    if (ch == 0 || ch == 0x09 || ch == 0x0D || ch == 0x0A || surrogate) return false;
  }
  if (profile.excludeLookAlike) pcs.remove(PwCharSet.lookAlike);
  if (profile.excludeCharacters.isNotEmpty) pcs.remove(profile.excludeCharacters);
  return true;
}

/// A random character of the set, 0 for an empty set.
int _generateCharacter(PwCharSet pcs, PwRandomSource rnd) {
  if (pcs.size == 0) return 0;
  return pcs[rnd.next(pcs.size)];
}

PwResult _generateCharSet(PwProfile profile, PwRandomSource rnd) {
  if (profile.length <= 0) return const PwResult(PwgError.success, '');
  final pcs = PwCharSet(profile.charSet.toString());
  if (!_prepareCharSet(pcs, profile)) return const PwResult(PwgError.invalidCharSet, '');
  final v = <int>[];
  for (var i = 0; i < profile.length; i++) {
    final ch = _generateCharacter(pcs, rnd);
    if (ch == 0) return const PwResult(PwgError.tooFewCharacters, '');
    v.add(ch);
    if (profile.noRepeatingCharacters) pcs.removeChar(ch);
  }
  return PwResult(PwgError.success, String.fromCharCodes(v));
}

/// Reader of a pattern. 0 marks the end, as in KeePass.
class _CharStream {
  _CharStream(String s) : _units = s.codeUnits;

  final List<int> _units;
  int _pos = 0;

  int read() => _pos < _units.length ? _units[_pos++] : 0;

  int peek() => _pos < _units.length ? _units[_pos] : 0;
}

const _backslash = 0x5C;
const _bracketOpen = 0x5B;
const _bracketClose = 0x5D;
const _braceOpen = 0x7B;
const _braceClose = 0x7D;
const _caret = 0x5E;

PwResult _generatePattern(PwProfile profile, PwRandomSource rnd) {
  const invalid = PwResult(PwgError.invalidPattern, '');
  if (profile.pattern.isEmpty) return const PwResult(PwgError.success, '');
  final cs = _CharStream(profile.pattern);
  final generated = <int>[];
  final pcs = PwCharSet();
  while (true) {
    var ch = cs.read();
    if (ch == 0) break;
    pcs.clear();
    if (ch == _backslash) {
      ch = cs.read();
      if (ch == 0) return invalid;
      pcs.addChar(ch);
    } else if (ch == _bracketOpen) {
      if (!_readCustomCharSet(cs, pcs)) return invalid;
    } else {
      if (!pcs.addCharSet(ch)) return invalid;
    }
    var count = 1;
    if (cs.peek() == _braceOpen) {
      count = _readCount(cs);
      if (count < 0) return invalid;
    }
    if (generated.length + count > PwProfile.maxLength) return const PwResult(PwgError.tooLong, '');
    for (var i = 0; i < count; i++) {
      if (!_prepareCharSet(pcs, profile)) return const PwResult(PwgError.invalidCharSet, '');
      if (profile.noRepeatingCharacters) {
        for (final used in generated) {
          pcs.removeChar(used);
        }
      }
      final gen = _generateCharacter(pcs, rnd);
      if (gen == 0) return const PwResult(PwgError.tooFewCharacters, '');
      generated.add(gen);
    }
  }
  if (generated.isEmpty) return const PwResult(PwgError.success, '');
  if (profile.patternPermutePassword) _shuffle(generated, rnd);
  return PwResult(PwgError.success, String.fromCharCodes(generated));
}

/// Reads "[...]" after the opening bracket: placeholders add their
/// characters; after one "^" they remove them.
bool _readCustomCharSet(_CharStream cs, PwCharSet out) {
  var add = true;
  while (true) {
    var ch = cs.read();
    if (ch == 0) return false;
    if (ch == _bracketClose) break;
    if (ch == _backslash) {
      ch = cs.read();
      if (ch == 0) return false;
      if (add) {
        out.addChar(ch);
      } else {
        out.removeChar(ch);
      }
    } else if (ch == _caret) {
      if (!add) return false; // "^" changes the mode only once
      add = false;
    } else {
      final pcs = PwCharSet();
      if (!pcs.addCharSet(ch)) return false;
      if (add) {
        out.add(pcs.toString());
      } else {
        out.remove(pcs.toString());
      }
    }
  }
  return true;
}

/// Reads "{n}". -1 for a count that is not a number.
int _readCount(_CharStream cs) {
  if (cs.read() != _braceOpen) return -1;
  final first = cs.peek();
  if (first < 0x30 || first > 0x39) return -1;
  var n = 0;
  while (true) {
    final ch = cs.read();
    if (ch == _braceClose) break;
    if (ch < 0x30 || ch > 0x39) return -1;
    n = n * 10 + (ch - 0x30);
    if (n > 0x7FFFFFFF) return -1;
  }
  return n;
}

void _shuffle(List<int> v, PwRandomSource rnd) {
  for (var i = v.length - 1; i >= 1; i--) {
    final j = rnd.next(i + 1);
    final t = v[i];
    v[i] = v[j];
    v[j] = t;
  }
}

// The names of the KeePass placeholders. KeePass replaces such a text when
// the password is used, so the used password would differ from the stored
// one.
final _placeholder = RegExp(
  r'\{(TITLE|USERNAME|URL|PASSWORD|PASSWORD_ENC|NOTES|UUID|GROUP|GROUP_PATH|GROUP_NOTES|GROUP_SEL|'
  r'GROUP_SEL_PATH|GROUP_SEL_NOTES|APPDIR|DOCDIR|DB_PATH|DB_DIR|DB_NAME|DB_BASENAME|DB_EXT|ENV_DIRSEP|'
  r'ENV_PROGRAMFILES_X86|DT_[A-Z_]+|CLIPBOARD|HMACOTP|TIMEOTP|PICKFIELD|INTERNETEXPLORER|FIREFOX|OPERA|'
  r'GOOGLECHROME|SAFARI|EDGE|'
  r'(S|REF|URL|BASE|T-CONV|T-REPLACE-RX|C|CMD|ENV|NEWPASSWORD|PICKCHARS|CLIPBOARD-SET|HMACOTP|TIMEOTP)'
  r':[^{}]*|NEWPASSWORD|PICKCHARS|BASE)\}|%[A-Za-z_][A-Za-z0-9_()]*%',
  caseSensitive: false,
);

/// True when [password] holds a text in the form of a KeePass placeholder
/// or of an environment variable. This is a check of the form against the
/// list of placeholder names; KeePass compiles the text instead.
bool containsPlaceholder(String password) => _placeholder.hasMatch(password);

class PwAcceptable {
  const PwAcceptable(this.result, {this.placeholder = false});

  final PwResult result;

  /// The password holds a placeholder (pattern profiles only).
  final bool placeholder;
}

/// KeePass PwGeneratorUtil.GenerateAcceptable: a password of the character
/// set generator that holds a placeholder is generated again. A password of
/// a pattern is returned with the flag [PwAcceptable.placeholder]; KeePass
/// asks the user in that case.
PwAcceptable pwGenerateAcceptable(PwProfile profile, {List<int>? userEntropy, PwRandomSource? random}) {
  var r = pwGenerate(profile, userEntropy: userEntropy, random: random);
  if (!r.ok) return PwAcceptable(r);
  if (profile.type == PwGeneratorType.charSet) {
    // The limit ends the loop for a set that can only give a placeholder.
    for (var i = 0; i < 100 && r.ok && containsPlaceholder(r.password); i++) {
      r = pwGenerate(profile, userEntropy: userEntropy, random: random);
    }
    return PwAcceptable(r);
  }
  return PwAcceptable(r, placeholder: containsPlaceholder(r.password));
}

const builtInSuffix = ' (built-in)';

PwProfile _patternProfile(String name, String pattern) => PwProfile()
  ..name = name + builtInSuffix
  ..type = PwGeneratorType.pattern
  ..pattern = pattern;

/// The built-in profiles of KeePass.
List<PwProfile> builtInProfiles() => [
      _patternProfile('Hex Key - 40-Bit', 'H{10}'),
      _patternProfile('Hex Key - 128-Bit', 'H{32}'),
      _patternProfile('Hex Key - 256-Bit', 'H{64}'),
      _patternProfile('MAC Address', r'H\2\-HH\-HH\-HH\-HH\-HH'),
    ];

/// True for the name of a built-in profile, with or without the suffix.
bool isBuiltInProfile(String name) {
  final n = name.toLowerCase();
  return builtInProfiles().any((p) {
    final b = p.name.toLowerCase();
    return b == n || b == (n + builtInSuffix).toLowerCase();
  });
}

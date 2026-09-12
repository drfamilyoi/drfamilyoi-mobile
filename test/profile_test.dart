// The pure half of profile_service — the parts that turn a database row into
// something a screen can print. Everything else there is one Supabase call.
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/profile/profile_service.dart';

void main() {
  test('initials use the last two words of a Vietnamese name', () {
    // Family name comes first here, so "Nguyễn" is the wrong letter to show.
    expect(initials('Nguyễn Thị Lan'), 'TL');
    expect(initials('Anh Khoa Đỗ Văn'), 'ĐV');
    expect(initials('Lan'), 'L');
    expect(initials('  '), '?'); // a blank name must not crash the avatar
  });

  test('dates render Vietnamese order, and null renders as a dash', () {
    expect(dmy(DateTime(1957, 5, 12)), '12/05/1957');
    expect(dmy(null), '—');
    expect(isoDate(DateTime(1957, 5, 12)), '1957-05-12');
    // Postgres `date` rejects '', so an unset birthday has to go in as NULL.
    expect(isoDate(null), isNull);
  });

  test('BMI needs both halves and never divides by zero', () {
    expect(bmi(54, 158)!, closeTo(21.6, 0.05));
    expect(bmi(54, null), isNull);
    expect(bmi(null, 158), isNull);
    expect(bmi(54, 0), isNull);
  });

  test('blank strings read as missing, not as empty values', () {
    expect(text('  '), isNull);
    expect(text(null), isNull);
    expect(text('Quận 3'), 'Quận 3');
  });

  group('healthList reads whatever medical_data holds', () {
    test('the shape S10 writes, with and without a severity', () {
      final data = {
        'allergies': [
          {'name': 'Penicillin', 'severity': 'Cao'},
          {'name': 'Tôm cua'},
        ],
      };
      expect(healthList(data, 'allergies'), ['Penicillin · Cao', 'Tôm cua']);
    });

    test('bare strings, from anything that wrote the column before us', () {
      expect(healthList({'chronic': ['Tăng huyết áp']}, 'chronic'),
          ['Tăng huyết áp']);
    });

    test('a missing, null or wrong-typed key is an empty list, not a crash', () {
      expect(healthList(null, 'allergies'), isEmpty);
      expect(healthList({}, 'allergies'), isEmpty);
      expect(healthList({'allergies': 'Penicillin'}, 'allergies'), isEmpty);
      // Nameless entries would render as a stray "· Cao" bullet.
      expect(healthList({'allergies': [{'severity': 'Cao'}, '']}, 'allergies'),
          isEmpty);
    });
  });

  test('profile screens stay offline without a session', () {
    // supabaseReady is false in a test binary, exactly as in a build that
    // forgot --dart-define-from-file. The screens must not call _uid then.
    expect(profileLive, isFalse);
  });
}

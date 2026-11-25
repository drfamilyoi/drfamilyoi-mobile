import 'consultation_models.dart';

class PublicPharmacistReview {
  final int rating;
  final String? feedback;
  final DateTime? ratedAt;
  const PublicPharmacistReview(this.rating, this.feedback, this.ratedAt);
  factory PublicPharmacistReview.fromJson(Map<String, dynamic> j) =>
      PublicPharmacistReview(
        j['rating'] as int,
        j['feedback'] as String?,
        DateTime.tryParse(j['ratedAt'] as String? ?? ''),
      );
}

class PublicPharmacistProfile {
  final String id, name;
  final String? avatarUrl, bio, workplace;
  final String? pharmacyName, pharmacyAddress;
  final ConsultationFee? fee;
  final List<String> specialties, languages;
  final int? yearsExperience, nextOffset;
  final bool onDuty;
  final double rating;
  final int ratingCount;
  final Map<String, int> histogram;
  final List<PublicPharmacistReview> reviews;
  const PublicPharmacistProfile({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.bio,
    this.workplace,
    this.pharmacyName,
    this.pharmacyAddress,
    this.fee,
    required this.specialties,
    required this.languages,
    this.yearsExperience,
    this.nextOffset,
    required this.onDuty,
    required this.rating,
    required this.ratingCount,
    required this.histogram,
    required this.reviews,
  });
  factory PublicPharmacistProfile.fromJson(Map<String, dynamic> j) =>
      PublicPharmacistProfile(
        id: j['id'] as String,
        name: j['name'] as String,
        avatarUrl: j['avatarUrl'] as String?,
        bio: j['bio'] as String?,
        workplace: j['workplace'] as String?,
        pharmacyName: j['pharmacyName'] as String?,
        pharmacyAddress: j['pharmacyAddress'] as String?,
        fee: ConsultationFee.maybe(j['fee']),
        specialties: List<String>.from(j['specialties'] as List? ?? []),
        languages: List<String>.from(j['languages'] as List? ?? []),
        yearsExperience: j['yearsExperience'] as int?,
        nextOffset: j['nextOffset'] as int?,
        onDuty: j['onDuty'] == true,
        rating: (j['rating'] as num).toDouble(),
        ratingCount: j['ratingCount'] as int,
        histogram: {
          for (final e in (j['histogram'] as Map).entries)
            e.key as String: e.value as int,
        },
        reviews: [
          for (final r in j['reviews'] as List)
            PublicPharmacistReview.fromJson(
              Map<String, dynamic>.from(r as Map),
            ),
        ],
      );
}

/// User from login / get-profile API
class UserModel {
  const UserModel({
    required this.id,
    required this.fullName,
    required this.mobileNo,
    this.email,
    this.profilePhoto,
    this.dob,
    this.gender,
    this.state,
    this.city,
    this.userType,
    this.businessName,
    this.listingCount,
    this.totalViews,
    this.savedCount,
    this.planName,
    this.authToken,
  });

  final String id;
  final String fullName;
  final String mobileNo;
  final String? email;
  final String? profilePhoto;
  final String? dob;
  final String? gender;
  final String? state;
  final String? city;
  final String? userType; // business | individual
  final String? businessName;
  final int? listingCount;
  final int? totalViews;
  final int? savedCount;
  final String? planName;

  /// JWT from login/register when API returns `token` in `data`.
  final String? authToken;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    String? str(dynamic v) {
      final s = v?.toString();
      return (s != null && s.isNotEmpty) ? s : null;
    }

    final id = (json['id'] ?? json['user_id'] ?? json['userId'] ?? '')
        .toString();
    return UserModel(
      id: id,
      fullName: (json['full_name'] ?? '').toString(),
      mobileNo: (json['mobile_no'] ?? '').toString(),
      email: str(json['email']),
      profilePhoto: str(json['profile_photo']),
      dob: str(json['dob']),
      gender: str(json['gender']),
      state: str(json['state']),
      city: str(json['city']),
      userType: str(json['user_type'] ?? json['userType']),
      businessName: str(json['business_name'] ?? json['businessName']),
      listingCount: _parseInt(
        _first(json, [
          'listing_count',
          'total_listing',
          'total_listings',
          'listings',
        ]),
      ),
      totalViews: _parseInt(
        _first(json, [
          'total_views',
          'totalViews',
          'listing_views',
          'views',
          'total_view',
        ]),
      ),
      savedCount: _parseInt(
        _first(json, [
          'saved_listing',
          'saved_count',
          'total_saved',
          'saved',
          'save_count',
        ]),
      ),
      planName: str(
        _first(json, [
          'plan_name',
          'subscription_name',
          'subscription_plan',
          'subscription_plan_name',
          'plan',
        ]),
      ),
      authToken: str(json['token']),
    );
  }

  static dynamic _first(Map<String, dynamic> json, List<String> keys) {
    for (final k in keys) {
      final v = json[k];
      if (v != null) return v;
    }
    return null;
  }

  static int? _parseInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    return int.tryParse(v.toString());
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'mobile_no': mobileNo,
      if (email != null) 'email': email,
      if (profilePhoto != null) 'profile_photo': profilePhoto,
      if (dob != null) 'dob': dob,
      if (gender != null) 'gender': gender,
      if (state != null) 'state': state,
      if (city != null) 'city': city,
      if (userType != null) 'user_type': userType,
      if (businessName != null) 'business_name': businessName,
      if (listingCount != null) 'listing_count': listingCount,
      if (totalViews != null) 'total_views': totalViews,
      if (savedCount != null) 'saved_count': savedCount,
      if (planName != null) 'plan_name': planName,
      if (authToken != null) 'token': authToken,
    };
  }

  /// Keeps JWT when profile APIs return user without `token`.
  UserModel copyWith({
    String? id,
    String? fullName,
    String? mobileNo,
    String? email,
    String? profilePhoto,
    String? dob,
    String? gender,
    String? state,
    String? city,
    String? userType,
    String? businessName,
    int? listingCount,
    int? totalViews,
    int? savedCount,
    String? planName,
    String? authToken,
  }) {
    return UserModel(
      id: id ?? this.id,
      fullName: fullName ?? this.fullName,
      mobileNo: mobileNo ?? this.mobileNo,
      email: email ?? this.email,
      profilePhoto: profilePhoto ?? this.profilePhoto,
      dob: dob ?? this.dob,
      gender: gender ?? this.gender,
      state: state ?? this.state,
      city: city ?? this.city,
      userType: userType ?? this.userType,
      businessName: businessName ?? this.businessName,
      listingCount: listingCount ?? this.listingCount,
      totalViews: totalViews ?? this.totalViews,
      savedCount: savedCount ?? this.savedCount,
      planName: planName ?? this.planName,
      authToken: authToken ?? this.authToken,
    );
  }
}

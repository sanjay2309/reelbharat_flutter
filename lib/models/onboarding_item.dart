/// Single onboarding slide from API
class OnboardingItem {
  const OnboardingItem({
    required this.id,
    required this.onboardingImage,
    required this.onboardingTitle,
    required this.onboardingDesc,
  });

  final String id;
  final String onboardingImage;
  final String onboardingTitle;
  final String onboardingDesc;

  factory OnboardingItem.fromJson(Map<String, dynamic> json) {
    return OnboardingItem(
      id: (json['id'] ?? '').toString(),
      onboardingImage: (json['onboarding_image'] ?? '').toString(),
      onboardingTitle: (json['onboarding_title'] ?? '').toString(),
      onboardingDesc: (json['onboarding_desc'] ?? '').toString(),
    );
  }
}

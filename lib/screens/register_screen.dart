import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../core/widgets/searchable_dropdown.dart';
import '../models/state_model.dart';
import '../utils/google_places_geo_utils.dart';
import '../widgets/area_places_autocomplete_field.dart';
import '../providers/states_provider.dart';
import 'intro_screen.dart';
import 'login_screen.dart';
import 'privacy_policy_screen.dart';
import 'terms_conditions_screen.dart';
import 'otp_verification_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen>
    with TickerProviderStateMixin {
  bool _obscurePassword = true;
  String? _focusedField;
  bool _showSuccess = false;
  bool _registerLoading = false;
  String _userType = 'individual'; // business | individual
  /// Must be ticked before an account can be created (App Store Review
  /// Guideline 1.2 expects an in-app agreement gate for a UGC app).
  bool _acceptedTerms = false;
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _businessNameController = TextEditingController();
  final _nameFocusNode = FocusNode();
  final _phoneFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _businessNameFocusNode = FocusNode();

  StateModel? _selectedState;
  bool _statesLoaded = false;

  // Area replaces the city dropdown: free text backed by Google Places,
  // biased to the selected state (same field as Create Reel / Search).
  final _areaController = TextEditingController();
  final _areaFocusNode = FocusNode();
  AreaGeoBias? _areaBias;
  bool _areaGeoLoading = false;

  late AnimationController _enterCtrl;
  late AnimationController _rotCtrl;
  late AnimationController _pulseCtrl;
  late AnimationController _successCtrl; // drives popup backdrop + dialog

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_statesLoaded) {
      _statesLoaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<StatesProvider>().loadStates();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();
    _rotCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _successCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _nameFocusNode.addListener(() => setState(() {}));
    _phoneFocusNode.addListener(() => setState(() {}));
    _passwordFocusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _rotCtrl.dispose();
    _pulseCtrl.dispose();
    _successCtrl.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _businessNameController.dispose();
    _areaController.dispose();
    _areaFocusNode.dispose();
    _nameFocusNode.dispose();
    _phoneFocusNode.dispose();
    _passwordFocusNode.dispose();
    _businessNameFocusNode.dispose();
    super.dispose();
  }

  Future<void> _onRegister() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final password = _passwordController.text;
    final state = _selectedState?.stateName ?? '';
    final city = _areaController.text.trim(); // sent as `city` (API field name)
    final businessName = _businessNameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter your full name'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter a valid 10-digit phone number'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please create a password'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (state.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please select state'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (city.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter your area'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_userType == 'business' && businessName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter business name'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Please accept the Terms & Conditions and Privacy Policy',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    // The account is created only after the OTP is verified, so an unverified
    // number can never end up with a usable login. Pushed (not replacing this
    // screen) so Back returns to the filled-in form to fix a wrong number.
    Get.to(
      () => OTPVerificationScreen(
        phone: phone,
        password: password,
        pendingRegistration: PendingRegistration(
          fullName: name,
          mobileNo: phone,
          password: password,
          userType: _userType,
          state: state,
          city: city,
          businessName: businessName,
        ),
      ),
    );
  }

  /// Terms + Privacy acceptance, carrying the zero-tolerance line Apple looks
  /// for in a user-generated-content app (App Store Review Guideline 1.2).
  Widget _buildTermsGate(BuildContext context) {
    final linkStyle = TextStyle(
      fontSize: 12.sp,
      height: 1.5,
      fontWeight: FontWeight.w700,
      color: AppColors.primary,
      decoration: TextDecoration.underline,
      decorationColor: AppColors.primary,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24.w,
          height: 24.w,
          child: Checkbox(
            value: _acceptedTerms,
            onChanged: (v) => setState(() => _acceptedTerms = v ?? false),
            activeColor: AppColors.primary,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
        SizedBox(width: 10.w),
        Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _acceptedTerms = !_acceptedTerms),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 12.sp,
                  height: 1.5,
                  color: context.themeMutedFg,
                ),
                children: [
                  const TextSpan(text: 'I agree to the '),
                  TextSpan(
                    text: 'Terms & Conditions',
                    style: linkStyle,
                    recognizer: TapGestureRecognizer()
                      ..onTap = () =>
                          Get.to(() => const TermsConditionsScreen()),
                  ),
                  const TextSpan(text: ' and '),
                  TextSpan(
                    text: 'Privacy Policy',
                    style: linkStyle,
                    recognizer: TapGestureRecognizer()
                      ..onTap = () =>
                          Get.to(() => const PrivacyPolicyScreen()),
                  ),
                  const TextSpan(
                    text:
                        ', and I understand that ReelBharat has zero tolerance '
                        'for objectionable content and abusive users.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _onSuccessContinue() {
    _successCtrl.reverse().then((_) {
      if (mounted) setState(() => _showSuccess = false);
      Get.off(() => OTPVerificationScreen(phone: _phoneController.text));
    });
  }

  void _onSuccessDismiss() {
    _successCtrl.reverse().then((_) {
      if (mounted) setState(() => _showSuccess = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: Stack(
              children: [
                SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: 24.w).copyWith(
                    bottom: MediaQuery.of(context).viewInsets.bottom + 32.h,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: 16.h),
                      Align(
                        alignment: Alignment.centerLeft, // start ma set
                        child: SizedBox(
                          width: 45.w, // ahiya fixed width aapo
                          child: FadeTransition(
                            opacity: _enterCtrl,
                            child: SlideTransition(
                              position:
                                  Tween<Offset>(
                                    begin: const Offset(
                                      -0.2,
                                      0,
                                    ), // thodu vadhu left thi ave
                                    end: Offset.zero,
                                  ).animate(
                                    CurvedAnimation(
                                      parent: _enterCtrl,
                                      curve: Curves.easeOut,
                                    ),
                                  ),
                              child: BackButtonApp(
                                onPressed: () =>
                                    Get.offAll(() => const IntroScreen()),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // FadeTransition(
                      //   opacity: _enterCtrl,
                      //   child: SlideTransition(
                      //     position: Tween<Offset>(begin: const Offset(-0.05, 0), end: Offset.zero)
                      //         .animate(CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut)),
                      //     child: BackButtonApp(onPressed: () => Get.offAll(() => const IntroScreen())),
                      //   ),
                      // ),
                      SizedBox(height: 24.h),
                      // Illustration spring scale + rotation + pulsing dot
                      FadeTransition(
                        opacity: CurvedAnimation(
                          parent: _enterCtrl,
                          curve: const Interval(0.05, 1.0),
                        ),
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.6, end: 1.0).animate(
                            CurvedAnimation(
                              parent: _enterCtrl,
                              curve: Curves.elasticOut,
                            ),
                          ),
                          child: Center(
                            child: SizedBox(
                              width: 128.w,
                              height: 128.w,
                              child: Stack(
                                children: [
                                  AnimatedBuilder(
                                    animation: _rotCtrl,
                                    builder: (_, __) => Transform.rotate(
                                      angle:
                                          0.087 *
                                          Tween<double>(begin: -1, end: 1)
                                              .animate(
                                                CurvedAnimation(
                                                  parent: _rotCtrl,
                                                  curve: Curves.easeInOut,
                                                ),
                                              )
                                              .value,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          24.r,
                                        ),
                                        child: Image.asset(
                                          'assets/images/auth-illustration.jpg',
                                          width: 128.w,
                                          height: 128.w,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, __, ___) =>
                                              Container(
                                                width: 128.w,
                                                height: 128.w,
                                                decoration: BoxDecoration(
                                                  color: AppColors.primary
                                                      .withValues(alpha: 0.08),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        24.r,
                                                      ),
                                                ),
                                                child: Icon(
                                                  Icons.person_add_rounded,
                                                  size: 56.sp,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: AnimatedBuilder(
                                      animation: _pulseCtrl,
                                      builder: (_, __) => Transform.scale(
                                        scale:
                                            Tween<double>(begin: 1.0, end: 1.3)
                                                .animate(
                                                  CurvedAnimation(
                                                    parent: _pulseCtrl,
                                                    curve: Curves.easeInOut,
                                                  ),
                                                )
                                                .value,
                                        child: Container(
                                          width: 14.w,
                                          height: 14.w,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: AppColors.primary.withValues(
                                              alpha: 0.3,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: 20.h),
                      FadeTransition(
                        opacity: CurvedAnimation(
                          parent: _enterCtrl,
                          curve: const Interval(0.15, 1.0),
                        ),
                        child: SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(0, 0.08),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: _enterCtrl,
                                  curve: Curves.easeOut,
                                ),
                              ),
                          child: Column(
                            children: [
                              Text(
                                'Create Account',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.outfit(
                                  fontSize: 28.sp,
                                  fontWeight: FontWeight.w800,
                                  color: context.themeFg,
                                ),
                              ),
                              SizedBox(height: 4.h),
                              Text(
                                'Start selling with video reels today',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.spaceGrotesk(
                                  fontSize: 14.sp,
                                  color: context.themeMutedFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: 24.h),
                      FadeTransition(
                        opacity: CurvedAnimation(
                          parent: _enterCtrl,
                          curve: const Interval(0.30, 1.0),
                        ),
                        child: SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(0, 0.08),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: _enterCtrl,
                                  curve: Curves.easeOut,
                                ),
                              ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildLabel('User Type'),
                              SizedBox(height: 6.h),
                              GestureDetector(
                                onTap: () =>
                                    setState(() => _focusedField = 'userType'),
                                behavior: HitTestBehavior.opaque,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 14.w,
                                    vertical: 6.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.themeSurface,
                                    borderRadius: BorderRadius.circular(20.r),
                                    border: Border.all(
                                      color: _focusedField == 'userType'
                                          ? AppColors.primary
                                          : context.themeOutline,
                                      width: 1.5,
                                    ),
                                    boxShadow: _focusedField == 'userType'
                                        ? [
                                            BoxShadow(
                                              color: AppColors.primary
                                                  .withValues(alpha: 0.08),
                                              blurRadius: 8,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      _iconBox(
                                        Icon(
                                          Icons.badge_outlined,
                                          size: 18.sp,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                      SizedBox(width: 10.w),
                                      Expanded(
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            value: _userType,
                                            isExpanded: true,
                                            style: TextStyle(
                                              fontSize: 14.sp,
                                              fontWeight: FontWeight.w600,
                                              color: context.themeFg,
                                            ),
                                            icon: Icon(
                                              Icons.keyboard_arrow_down,
                                              color: context.themeMutedFg,
                                            ),
                                            items: [
                                              DropdownMenuItem(
                                                value: 'individual',
                                                child: Text(
                                                  'Individual',
                                                  style: TextStyle(
                                                    fontSize: 14.sp,
                                                    fontWeight: FontWeight.w600,
                                                    color: context.themeFg,
                                                  ),
                                                ),
                                              ),
                                              DropdownMenuItem(
                                                value: 'business',
                                                child: Text(
                                                  'Business',
                                                  style: TextStyle(
                                                    fontSize: 14.sp,
                                                    fontWeight: FontWeight.w500,
                                                    color: context.themeFg,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            onChanged: (v) {
                                              if (v == null) return;
                                              setState(() {
                                                _userType = v;
                                              });
                                            },
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(height: 14.h),
                              if (_userType == 'business') ...[
                                _buildLabel('Business Name'),
                                SizedBox(height: 6.h),
                                _buildInput(
                                  hint: 'Enter your business name',
                                  prefix: _iconBox(
                                    Icon(
                                      Icons.storefront_outlined,
                                      size: 18.sp,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  isFocused: _focusedField == 'businessName',
                                  focusNode: _businessNameFocusNode,
                                  onTap: () => setState(
                                    () => _focusedField = 'businessName',
                                  ),
                                  controller: _businessNameController,
                                  textStyle: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w500,
                                    color: context.themeFg,
                                  ),
                                  hintStyle: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w500,
                                    color: context.themeMutedFg,
                                    backgroundColor: Colors.transparent,
                                  ),
                                ),
                                SizedBox(height: 14.h),
                              ],
                              _buildLabel('Full Name'),
                              SizedBox(height: 6.h),
                              _buildInput(
                                hint: 'Enter your full name',
                                prefix: _iconBox(
                                  Icon(
                                    Icons.person_outline,
                                    size: 18.sp,
                                    color: AppColors.primary,
                                  ),
                                ),
                                isFocused: _focusedField == 'name',
                                focusNode: _nameFocusNode,
                                onTap: () =>
                                    setState(() => _focusedField = 'name'),
                                controller: _nameController,
                              ),
                              SizedBox(height: 14.h),
                              _buildLabel('Phone Number'),
                              SizedBox(height: 6.h),
                              _buildInput(
                                hint: 'Enter phone number',
                                prefix: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _iconBox(
                                      Icon(
                                        Icons.phone_outlined,
                                        size: 18.sp,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    SizedBox(width: 12.w),
                                    Text(
                                      '+91',
                                      style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w500,
                                        color: context.themeMutedFg,
                                      ),
                                    ),
                                    SizedBox(width: 8.w),
                                    Container(
                                      width: 1,
                                      height: 20,
                                      color: context.themeOutline,
                                    ),
                                    SizedBox(width: 8.w),
                                  ],
                                ),
                                isFocused: _focusedField == 'phone',
                                focusNode: _phoneFocusNode,
                                onTap: () =>
                                    setState(() => _focusedField = 'phone'),
                                controller: _phoneController,
                                maxLength: 10,
                                keyboardType: TextInputType.phone,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                              ),
                              SizedBox(height: 14.h),
                              Consumer<StatesProvider>(
                                builder: (context, sp, _) {
                                  final valueStyle = TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w500,
                                    color: context.themeFg,
                                  );
                                  final hintStyle = TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w500,
                                    color: context.themeMutedFg,
                                  );
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _buildLabel('State'),
                                      SizedBox(height: 6.h),
                                      SearchableDropdown<StateModel>(
                                        hint: sp.loadingStates
                                            ? 'Loading...'
                                            : 'Select State',
                                        items: sp.states,
                                        displayString: (s) => s.stateName,
                                        value: _selectedState,
                                        valueTextStyle: valueStyle,
                                        hintTextStyle: hintStyle,
                                        onChanged: (v) {
                                          setState(() {
                                            _selectedState = v;
                                            _areaController.clear();
                                            _areaBias = null;
                                          });
                                          _refreshAreaGeoBias();
                                        },
                                        enabled: !sp.loadingStates,
                                      ),
                                      SizedBox(height: 14.h),
                                      _buildLabel('Area'),
                                      SizedBox(height: 6.h),
                                      // The shared field has no `enabled`
                                      // flag, so gate input the same way the
                                      // city dropdown used to be disabled.
                                      IgnorePointer(
                                        ignoring: _selectedState == null,
                                        child: Opacity(
                                          opacity: _selectedState == null
                                              ? 0.6
                                              : 1,
                                          child: AreaPlacesAutocompleteField(
                                            controller: _areaController,
                                            focusNode: _areaFocusNode,
                                            decoration: _areaDecoration(
                                              hint: _selectedState == null
                                                  ? 'Select State first'
                                                  : 'Search your area',
                                              hintStyle: hintStyle,
                                              enabled: _selectedState != null,
                                            ),
                                            city: '',
                                            state:
                                                _selectedState?.stateName
                                                    .trim() ??
                                                '',
                                            bias: _areaBias,
                                            minChars: 2,
                                            onRejected: () {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                    'Please choose area from selected state',
                                                  ),
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                ),
                                              );
                                            },
                                            onSelected: (_) => setState(() {}),
                                          ),
                                        ),
                                      ),
                                      if (_areaGeoLoading) ...[
                                        SizedBox(height: 6.h),
                                        SizedBox(
                                          width: 16.w,
                                          height: 16.w,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ],
                                      SizedBox(height: 14.h),
                                    ],
                                  );
                                },
                              ),
                              _buildLabel('Password'),
                              SizedBox(height: 6.h),
                              _buildInput(
                                hint: 'Create a password',
                                obscure: _obscurePassword,
                                prefix: _iconBox(
                                  Icon(
                                    Icons.lock_outline,
                                    size: 18.sp,
                                    color: AppColors.primary,
                                  ),
                                ),
                                focusNode: _passwordFocusNode,
                                isFocused: _focusedField == 'password',
                                onTap: () =>
                                    setState(() => _focusedField = 'password'),
                                suffix: GestureDetector(
                                  onTap: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 8.w),
                                    child: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 20.sp,
                                      color: context.themeMutedFg,
                                    ),
                                  ),
                                ),
                                controller: _passwordController,
                              ),
                            ],
                          ), // close form Column
                        ), // close SlideTransition
                      ), // close FadeTransition (form)
                      SizedBox(height: 24.h),
                      FadeTransition(
                        opacity: CurvedAnimation(
                          parent: _enterCtrl,
                          curve: const Interval(0.55, 1.0),
                        ),
                        child: SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(0, 0.08),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: _enterCtrl,
                                  curve: Curves.easeOut,
                                ),
                              ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildTermsGate(context),
                              SizedBox(height: 14.h),
                              GradientButton(
                                label: _registerLoading
                                    ? 'Creating...'
                                    : 'Create Account',
                                onPressed: _registerLoading
                                    ? () {}
                                    : _onRegister,
                              ),
                              SizedBox(height: 16.h),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'Already have an account? ',
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      color: context.themeMutedFg,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Get.offAll(() => const LoginScreen()),
                                    child: Text(
                                      'Sign In',
                                      style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: 32.h),
                    ],
                  ),
                ),
                if (_showSuccess) _buildSuccessDialog(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.sp,
        fontWeight: FontWeight.w600,
        color: context.themeMutedFg,
        letterSpacing: 0.5,
      ),
    );
  }

  /// Keeps area suggestions inside the selected state.
  Future<void> _refreshAreaGeoBias() async {
    final stateName = _selectedState?.stateName.trim() ?? '';
    if (stateName.isEmpty) {
      if (mounted) {
        setState(() {
          _areaBias = null;
          _areaGeoLoading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _areaGeoLoading = true);
    final bias = await geocodeAreaSearchBias(
      city: '',
      state: stateName,
    );
    if (!mounted) return;
    setState(() {
      _areaBias = bias;
      _areaGeoLoading = false;
    });
  }

  /// Same rounded-surface look as [_buildInput], as an InputDecoration.
  InputDecoration _areaDecoration({
    required String hint,
    TextStyle? hintStyle,
    bool enabled = true,
  }) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(20.r),
      borderSide: BorderSide(color: color, width: 1.5),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: hintStyle,
      enabled: enabled,
      filled: true,
      fillColor: context.themeSurface,
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
      prefixIcon: Padding(
        padding: EdgeInsets.only(left: 14.w, right: 10.w),
        child: _iconBox(
          Icon(
            Icons.location_on_outlined,
            size: 18.sp,
            color: AppColors.primary,
          ),
        ),
      ),
      prefixIconConstraints: BoxConstraints(minWidth: 32.w, minHeight: 32.w),
      border: border(context.themeOutline),
      enabledBorder: border(context.themeOutline),
      focusedBorder: border(AppColors.primary),
      disabledBorder: border(context.themeOutline),
    );
  }

  Widget _iconBox(Widget icon) {
    return Container(
      width: 32.w,
      height: 32.w,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8.r),
      ),
      alignment: Alignment.center,
      child: icon,
    );
  }

  Widget _buildInput({
    required String hint,
    Widget? prefix,
    Widget? suffix,
    bool obscure = false,
    bool isFocused = false,
    FocusNode? focusNode,
    VoidCallback? onTap,
    TextEditingController? controller,
    int? maxLength,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    TextStyle? textStyle,
    TextStyle? hintStyle,
  }) {
    final hasFocus = focusNode?.hasFocus ?? isFocused;
    return TextFieldTapRegion(
      // The whole box counts as the field, so tapping its icons or padding
      // does not close the keyboard; only taps outside it do.
      child: GestureDetector(
      onTap: () {
        onTap?.call();
        focusNode?.requestFocus();
      },
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
        decoration: BoxDecoration(
          color: context.themeSurface,
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(
            color: hasFocus ? AppColors.primary : context.themeOutline,
            width: 1.5,
          ),
          boxShadow: hasFocus
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    blurRadius: 8,
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (prefix != null) ...[prefix, SizedBox(width: 10.w)],
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                obscureText: obscure,
                maxLength: maxLength,
                keyboardType: keyboardType,
                inputFormatters: inputFormatters,
                // The iOS number pad has no Done key to close it.
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                style:
                    textStyle ??
                    TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w500,
                      color: context.themeFg,
                    ),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle:
                      hintStyle ??
                      TextStyle(
                        color: context.themeMutedFg,
                        fontWeight: FontWeight.w400,
                        backgroundColor: Colors.transparent,
                      ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  counterText: '',
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                  isCollapsed: true,
                ),
              ),
            ),
            ?suffix,
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildSuccessDialog() {
    // backdrop: opacity 0→1 (web: bg-foreground/60 backdrop-blur-sm)
    // dialog: scale 0.5→1 opacity 0→1, spring bounce 0.4
    // checkmark: scale 0→1, delay 0.2, spring bounce 0.5
    final dialogScale = Tween<double>(
      begin: 0.5,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _successCtrl, curve: Curves.elasticOut));
    final checkScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _successCtrl,
        curve: const Interval(0.35, 1.0, curve: Curves.elasticOut),
      ),
    );

    return AnimatedBuilder(
      animation: _successCtrl,
      builder: (_, __) => Opacity(
        opacity: _successCtrl.value.clamp(0.0, 1.0),
        child: Material(
          color: context.themeFg.withValues(alpha: 0.6 * _successCtrl.value),
          child: Center(
            child: ScaleTransition(
              scale: dialogScale,
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: 24.w),
                padding: EdgeInsets.all(32.w),
                decoration: BoxDecoration(
                  color: context.themeSurface,
                  borderRadius: BorderRadius.circular(28.r),
                  boxShadow: [
                    BoxShadow(
                      color: context.themeFg.withValues(alpha: 0.18),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Close X at top-right
                    Align(
                      alignment: Alignment.topRight,
                      child: GestureDetector(
                        onTap: _onSuccessDismiss,
                        child: Padding(
                          padding: EdgeInsets.all(4.w),
                          child: Icon(
                            Icons.close,
                            size: 20.sp,
                            color: context.themeMutedFg,
                          ),
                        ),
                      ),
                    ),
                    // Checkmark circle with delayed spring scale
                    ScaleTransition(
                      scale: checkScale,
                      child: Container(
                        width: 80.w,
                        height: 80.w,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [AppColors.primary, AppColors.primary],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 40.sp,
                          color: AppColors.primaryForeground,
                        ),
                      ),
                    ),
                    SizedBox(height: 20.h),
                    Text(
                      'Congratulations! 🎉',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 22.sp,
                        fontWeight: FontWeight.w800,
                        color: context.themeFg,
                      ),
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      "Your account has been created successfully. Let's verify your phone number.",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: context.themeMutedFg,
                      ),
                    ),
                    SizedBox(height: 24.h),
                    GradientButton(
                      label: 'Continue to Verify',
                      onPressed: _onSuccessContinue,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

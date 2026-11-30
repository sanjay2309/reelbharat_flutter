import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../core/api/api_constants.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../core/widgets/searchable_dropdown.dart';
import '../models/state_model.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/states_provider.dart';
import '../utils/date_format_utils.dart';
import '../utils/google_places_geo_utils.dart';
import '../utils/home_navigation.dart';
import '../widgets/area_places_autocomplete_field.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _emailController = TextEditingController();
  final _dobController = TextEditingController();
  final _businessNameController = TextEditingController();

  File? _profileImage;
  String? _profilePhotoUrl;
  String? _gender;
  UserModel? _profile;
  bool _controllersFilled = false;
  String? _fetchedUserId;
  String _userType = 'individual'; // business | individual

  StateModel? _selectedState;

  // Area replaces the city dropdown — free text backed by Google Places,
  // biased to the selected state (same field as registration / create reel).
  final _areaController = TextEditingController();
  final _areaFocusNode = FocusNode();
  AreaGeoBias? _areaBias;
  bool _areaGeoLoading = false;

  final ImagePicker _picker = ImagePicker();
  bool _isLoading = false;

  static const List<String> _genderOptions = ['male', 'female', 'other'];

  @override
  void dispose() {
    _nameController.dispose();
    _mobileController.dispose();
    _emailController.dispose();
    _dobController.dispose();
    _businessNameController.dispose();
    _areaController.dispose();
    _areaFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<AuthProvider>().user?.id;
    if (userId != null && userId.isNotEmpty && _fetchedUserId != userId) {
      _fetchedUserId = userId;
      _controllersFilled = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final id = context.read<AuthProvider>().user?.id;
        if (id == null || id.isEmpty || id != userId) return;
        context.read<ProfileProvider>().loadProfile(id);
        context.read<StatesProvider>().loadStates(id);
      });
    }
  }

  void _fillFromProfile(UserModel p) {
    _nameController.text = p.fullName;
    _mobileController.text = p.mobileNo;
    _emailController.text = p.email ?? '';
    _dobController.text = _formatDobForDisplay(p.dob);
    _gender = (p.gender ?? '').isEmpty ? null : p.gender!.toLowerCase();
    if ((p.gender ?? '').isNotEmpty && !_genderOptions.contains(_gender))
      _gender = 'other';
    final ut = (p.userType ?? '').trim().toLowerCase();
    _userType = (ut == 'business' || ut == 'individual') ? ut : 'individual';
    _businessNameController.text = (p.businessName ?? '').toString();
    _profilePhotoUrl = (p.profilePhoto ?? '').isNotEmpty
        ? ApiConstants.profilePhotoUrl(p.profilePhoto)
        : null;
    _applyProfileStateCity(p);
  }

  String? _validateBusinessName(String? value) {
    if (_userType != 'business') return null;
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Please enter business name';
    return null;
  }

  void _applyProfileStateCity(UserModel? p) {
    if (p == null) return;
    final states = context.read<StatesProvider>().states;
    if (states.isNotEmpty && (p.state ?? '').trim().isNotEmpty) {
      StateModel? match;
      for (final s in states) {
        if (s.stateName == p.state) {
          match = s;
          break;
        }
      }
      if (match != null && _selectedState?.id != match.id) {
        setState(() => _selectedState = match);
        _refreshAreaGeoBias();
      }
    }
    // Whatever is stored (an old city name or a new area) shows in the box.
    final saved = (p.city ?? '').trim();
    if (saved.isNotEmpty && _areaController.text.trim().isEmpty) {
      _areaController.text = saved;
    }
  }

  String _formatDobForDisplay(String? dob) {
    if (dob == null || dob.isEmpty || dob == '0000-00-00') return '';
    return formatAppDate(dob);
  }

  Future<void> _pickDate() async {
    DateTime initial = DateTime.now();
    try {
      final parts = _dobController.text.trim().split('-');
      if (parts.length == 3) {
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null && m != null && d != null) initial = DateTime(y, m, d);
      }
    } catch (_) {}
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) {
      setState(() {
        _dobController.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );
      if (file != null && mounted) {
        setState(() => _profileImage = File(file.path));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not pick image: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showImageSourceSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: context.themeSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Update profile picture',
                style: GoogleFonts.outfit(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeFg,
                ),
              ),
              SizedBox(height: 20.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _sourceOption(Icons.camera_alt_rounded, 'Camera', () {
                    Navigator.pop(ctx);
                    _pickImage(ImageSource.camera);
                  }),
                  SizedBox(width: 24.w),
                  _sourceOption(Icons.photo_library_rounded, 'Gallery', () {
                    Navigator.pop(ctx);
                    _pickImage(ImageSource.gallery);
                  }),
                ],
              ),
              SizedBox(height: 16.h),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sourceOption(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16.r),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
        child: Column(
          children: [
            Container(
              width: 56.w,
              height: 56.w,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16.r),
              ),
              child: Icon(icon, size: 28.sp, color: AppColors.primary),
            ),
            SizedBox(height: 8.h),
            Text(
              label,
              style: GoogleFonts.spaceGrotesk(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: context.themeFg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _validateName(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Please enter your name';
    if (v.length < 2) return 'Name must be at least 2 characters';
    return null;
  }

  String? _validateEmail(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Please enter email';
    final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegex.hasMatch(v)) return 'Enter a valid email address';
    return null;
  }

  String? _validateDob(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Please select date of birth';
    return null;
  }

  String? _validateGender(String? value) {
    if (value == null || value.isEmpty) return 'Please select gender';
    return null;
  }

  String? _validateState(StateModel? value) {
    if (value == null) return 'Please select state';
    return null;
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

  /// Matches the other inputs on this screen (16r radius, outlined surface).
  InputDecoration _areaDecoration(String hint) {
    OutlineInputBorder border(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(16.r),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 14.sp,
        color: context.themeMutedFg,
        backgroundColor: Colors.transparent,
      ),
      filled: true,
      fillColor: context.themeSurface,
      contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
      border: border(context.themeOutline),
      enabledBorder: border(context.themeOutline),
      focusedBorder: border(AppColors.primary, width: 2),
      disabledBorder: border(context.themeOutline),
      errorBorder: border(AppColors.destructive),
    );
  }

  String? _validateArea() {
    if (_areaController.text.trim().isEmpty) return 'Please enter your area';
    return null;
  }

  Future<void> _onSave() async {
    if (_formKey.currentState?.validate() != true) return;
    if (_userType == 'business' && _validateBusinessName(_businessNameController.text) != null) {
      setState(() {});
      return;
    }
    if (_validateState(_selectedState) != null || _validateArea() != null) {
      setState(() {});
      return;
    }
    if (_profile == null) return;
    setState(() => _isLoading = true);
    final result = await context.read<ProfileProvider>().updateProfile(
      userId: _profile!.id,
      fullName: _nameController.text.trim(),
      mobileNo: _mobileController.text.trim(),
      email: _emailController.text.trim(),
      dob: _dobController.text.trim(),
      gender: _gender ?? '',
      state: _selectedState?.stateName ?? '',
      city: _areaController.text.trim(), // sent as `city` (API field name)
      userType: _userType,
      businessName: _businessNameController.text.trim(),
      profilePhoto: _profileImage,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (result.success) {
      if (result.user != null) {
        context.read<AuthProvider>().setUser(result.user);
      }
      Get.back();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.primary,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileProvider = context.watch<ProfileProvider>();
    final statesProvider = context.watch<StatesProvider>();
    if (profileProvider.profile != null && !_controllersFilled) {
      _profile = profileProvider.profile;
      _fillFromProfile(_profile!);
      _controllersFilled = true;
    }
    if (_profile != null &&
        (_profile!.state ?? '').trim().isNotEmpty &&
        statesProvider.states.isNotEmpty &&
        _selectedState == null) {
      StateModel? match;
      for (final s in statesProvider.states) {
        if (s.stateName == _profile!.state) {
          match = s;
          break;
        }
      }
      if (match != null) {
        final stateMatch = match;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() => _selectedState = stateMatch);
            _refreshAreaGeoBias();
          }
        });
      }
    }
    final profileLoading = profileProvider.loading;
    return PopScope(
      // Android's Back goes Home (handler below); the iOS edge swipe
      // pops back to the previous screen like every iPhone app.
      canPop: Platform.isIOS && Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goToHomeDashboard();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: MobileLayout(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 24.w).copyWith(
                bottom: MediaQuery.of(context).viewInsets.bottom + 32.h,
              ),
              child: profileLoading
                  ? Column(
                      children: [
                        SizedBox(height: 16.h),
                        Row(
                          children: [
                            BackButtonApp(onPressed: goToHomeDashboard),
                            SizedBox(width: 12.w),
                            Text(
                              'Edit Profile',
                              style: TextStyle(
                                fontSize: 20.sp,
                                fontWeight: FontWeight.w700,
                                color: context.themeFg,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 80.h),
                        Center(
                          child: SizedBox(
                            width: 40.w,
                            height: 40.w,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: 16.h),
                          Row(
                            children: [
                              BackButtonApp(onPressed: goToHomeDashboard),
                              SizedBox(width: 12.w),
                              Text(
                                'Edit Profile',
                                style: TextStyle(
                                  fontSize: 20.sp,
                                  fontWeight: FontWeight.w700,
                                  color: context.themeFg,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 32.h),
                          // Profile image with upload icon
                          Center(
                            child: GestureDetector(
                              onTap: _showImageSourceSheet,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 120.w,
                                    height: 120.w,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.grey.withValues(
                                        alpha: 0.08,
                                      ),
                                      border: Border.all(
                                        color: context.themeOutline,
                                        width: 3,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: context.themeFg.withValues(
                                            alpha: 0.08,
                                          ),
                                          blurRadius: 16,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: ClipOval(
                                      child: _profileImage != null
                                          ? Image.file(
                                              _profileImage!,
                                              fit: BoxFit.cover,
                                              width: 120.w,
                                              height: 120.w,
                                            )
                                          : (_profilePhotoUrl != null &&
                                                _profilePhotoUrl!.isNotEmpty)
                                          ? CachedNetworkImage(
                                              imageUrl: _profilePhotoUrl!,
                                              fit: BoxFit.cover,
                                              width: 120.w,
                                              height: 120.w,
                                              placeholder: (_, __) => Container(
                                                color: context.themeSurface,
                                                child: Icon(
                                                  Icons.person_rounded,
                                                  size: 56.sp,
                                                  color: context.themeMutedFg,
                                                ),
                                              ),
                                              errorWidget: (_, __, ___) =>
                                                  Container(
                                                    color: context.themeSurface,
                                                    child: Icon(
                                                      Icons.person_rounded,
                                                      size: 56.sp,
                                                      color:
                                                          context.themeMutedFg,
                                                    ),
                                                  ),
                                            )
                                          : Container(
                                              decoration: BoxDecoration(
                                                color: context.themeSurface,
                                              ),
                                              child: Icon(
                                                Icons.person_rounded,
                                                size: 56.sp,
                                                color: context.themeMutedFg,
                                              ),
                                            ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 40.w,
                                      height: 40.w,
                                      decoration: BoxDecoration(
                                        color: AppColors.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: context.themeSurface,
                                          width: 2,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppColors.primary.withValues(
                                              alpha: 0.4,
                                            ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        Icons.camera_alt_rounded,
                                        size: 20.sp,
                                        color: AppColors.primaryForeground,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(height: 8.h),
                          // Text(
                          //   'Tap to change photo',
                          //   textAlign: TextAlign.center,
                          //   style: GoogleFonts.spaceGrotesk(fontSize: 12.sp, color: context.themeMutedFg),
                          // ),
                          SizedBox(height: 32.h),
                          // User type + business name (editable)
                          Text(
                            'User type',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          DropdownButtonFormField<String>(
                            value: _userType,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: context.themeSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(color: context.themeOutline),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(color: context.themeOutline),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(color: AppColors.primary, width: 2),
                              ),
                              contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'individual', child: Text('Individual')),
                              DropdownMenuItem(value: 'business', child: Text('Business')),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _userType = v;
                                if (_userType != 'business') {
                                  _businessNameController.text = '';
                                }
                              });
                            },
                          ),
                          if (_userType == 'business') ...[
                            SizedBox(height: 20.h),
                            Text(
                              'Business name',
                              style: GoogleFonts.outfit(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: context.themeFg,
                              ),
                            ),
                            SizedBox(height: 8.h),
                            TextFormField(
                              controller: _businessNameController,
                              validator: _validateBusinessName,
                              decoration: InputDecoration(
                                hintText: 'Enter business name',
                                hintStyle: TextStyle(
                                  fontSize: 14.sp,
                                  color: context.themeMutedFg,
                                  backgroundColor: Colors.transparent,
                                ),
                                filled: true,
                                fillColor: context.themeSurface,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16.r),
                                  borderSide: BorderSide(color: context.themeOutline),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16.r),
                                  borderSide: BorderSide(color: context.themeOutline),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16.r),
                                  borderSide: BorderSide(color: AppColors.primary, width: 2),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16.r),
                                  borderSide: BorderSide(color: AppColors.destructive),
                                ),
                                contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
                              ),
                              style: TextStyle(fontSize: 14.sp, color: context.themeFg),
                            ),
                          ],
                          SizedBox(height: 20.h),
                          // Name
                          Text(
                            'Name',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          TextFormField(
                            controller: _nameController,
                            validator: _validateName,
                            textCapitalization: TextCapitalization.words,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(50),
                            ],
                            decoration: InputDecoration(
                              hintText: 'Enter your name',
                              hintStyle: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeMutedFg,
                                backgroundColor: Colors.transparent,
                              ),
                              filled: true,
                              fillColor: context.themeSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.primary,
                                  width: 2,
                                ),
                              ),
                              errorBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.destructive,
                                ),
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 16.h,
                              ),
                            ),
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 20.h),
                          // Mobile number
                          Text(
                            'Mobile number',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          TextFormField(
                            controller: _mobileController,
                            enabled: false,
                            decoration: InputDecoration(
                              hintText: '10-digit mobile number',
                              prefixText: '+91 ',
                              prefixStyle: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeFg,
                                fontWeight: FontWeight.w500,
                              ),
                              hintStyle: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeMutedFg,
                                backgroundColor: Colors.transparent,
                              ),
                              filled: true,
                              fillColor: context.themeSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.primary,
                                  width: 2,
                                ),
                              ),
                              errorBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.destructive,
                                ),
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 16.h,
                              ),
                            ),
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          Text(
                            'Mobile number can’t be changed.',
                            style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg, fontWeight: FontWeight.w600),
                          ),
                          SizedBox(height: 20.h),
                          // Email
                          Text(
                            'Email',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          TextFormField(
                            controller: _emailController,
                            validator: _validateEmail,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            decoration: InputDecoration(
                              hintText: 'Enter your email',
                              hintStyle: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeMutedFg,
                                backgroundColor: Colors.transparent,
                              ),
                              filled: true,
                              fillColor: context.themeSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.primary,
                                  width: 2,
                                ),
                              ),
                              errorBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.destructive,
                                ),
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 16.h,
                              ),
                            ),
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 20.h),
                          // Date of birth
                          Text(
                            'Date of birth',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          TextFormField(
                            controller: _dobController,
                            readOnly: true,
                            onTap: _pickDate,
                            validator: _validateDob,
                            decoration: InputDecoration(
                              hintText: 'YYYY-MM-DD (tap to pick)',
                              hintStyle: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeMutedFg,
                                backgroundColor: Colors.transparent,
                              ),
                              suffixIcon: Icon(
                                Icons.calendar_today_rounded,
                                size: 20.sp,
                                color: context.themeMutedFg,
                              ),
                              filled: true,
                              fillColor: context.themeSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.primary,
                                  width: 2,
                                ),
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 16.h,
                              ),
                            ),
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 20.h),
                          // Gender
                          Text(
                            'Gender',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          DropdownButtonFormField<String>(
                            initialValue: _gender,
                            validator: _validateGender,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: context.themeSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: context.themeOutline,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.primary,
                                  width: 2,
                                ),
                              ),
                              errorBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16.r),
                                borderSide: BorderSide(
                                  color: AppColors.destructive,
                                ),
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 12.h,
                              ),
                            ),
                            hint: Text(
                              'Select gender',
                              style: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeMutedFg,
                              ),
                            ),
                            items: _genderOptions
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e,
                                    child: Text(
                                      e.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 14.sp,
                                        color: context.themeFg,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _gender = v),
                          ),
                          SizedBox(height: 20.h),
                          SearchableDropdown<StateModel>(
                            label: 'State',
                            hint: 'Select state',
                            items: statesProvider.states,
                            displayString: (s) => s.stateName,
                            value: _selectedState,
                            onChanged: (v) {
                              setState(() {
                                _selectedState = v;
                                _areaController.clear();
                                _areaBias = null;
                              });
                              _refreshAreaGeoBias();
                            },
                            validator: _validateState,
                            enabled: !statesProvider.loadingStates,
                          ),
                          SizedBox(height: 20.h),
                          Text(
                            'Area',
                            style: GoogleFonts.outfit(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          IgnorePointer(
                            ignoring: _selectedState == null,
                            child: Opacity(
                              opacity: _selectedState == null ? 0.6 : 1,
                              child: AreaPlacesAutocompleteField(
                                controller: _areaController,
                                focusNode: _areaFocusNode,
                                decoration: _areaDecoration(
                                  _selectedState == null
                                      ? 'Select state first'
                                      : 'Search your area',
                                ),
                                city: '',
                                state:
                                    _selectedState?.stateName.trim() ?? '',
                                bias: _areaBias,
                                minChars: 2,
                                onRejected: () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Please choose area from selected state',
                                      ),
                                      behavior: SnackBarBehavior.floating,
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
                          SizedBox(height: 32.h),
                          GradientButton(
                            label: _isLoading ? 'Saving...' : 'Save changes',
                            onPressed: _isLoading ? () {} : _onSave,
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

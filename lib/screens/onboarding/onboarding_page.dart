import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/api_exception.dart';
import '../../services/auth_session.dart';
import '../../services/media_service.dart';
import '../../services/user_service.dart';
import '../../utils/profile_photo_upload.dart';
import '../../widgets/auth_ui.dart';
import '../../widgets/picked_photo.dart';
import '../../widgets/studio/studio.dart';
import '../../widgets/profile_avatar.dart';
import '../../widgets/profile_cover_image.dart';
import '../../widgets/studio_loading.dart';
import '../signup_page.dart';

/// Onboarding after the account is made: what brings you (one or more answers) → photos →
/// complete. The taste step (mediums, styles, themes) was removed (testing fix #14).
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, this.initialStep = 0});

  /// 0 what brings you, 1 photos.
  final int initialStep;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  late int _step = widget.initialStep.clamp(0, 1);
  bool _loading = false;

  /// Every answer to "What brings you" (testing fix #15), in the order of [_roleOptions].
  final Set<String> _roles = {};
  String? _profilePhotoUrl;
  String? _coverPhotoUrl;

  /// The photos picked here, shown from the phone at once and while they upload (testing
  /// fix #9), each slot on its own: the other can be picked meanwhile.
  File? _profileFile;
  File? _coverFile;
  bool _uploadingProfile = false;
  bool _uploadingCover = false;

  bool get _uploadingPhoto => _uploadingProfile || _uploadingCover;

  static const _roleOptions = [
    ('collector', 'Collecting art', 'Available pieces and prices first'),
    ('artist', 'Sharing my work', 'Post pieces and build a following'),
    ('enthusiast', 'Exploring and events', "A bit of everything, plus what's on at The Space"),
  ];

  Future<void> _next() async {
    if (_step == 0) {
      await _saveRoles([
        for (final option in _roleOptions)
          if (_roles.contains(option.$1)) option.$1,
      ]);
      return;
    }

    if (_step == 1) {
      setState(() => _loading = true);
      try {
        if (_profilePhotoUrl == null && SignupExtras.photoPath != null) {
          final url = await MediaService.instance.uploadFile(
            purpose: MediaPurpose.profile,
            file: File(SignupExtras.photoPath!),
          );
          _profilePhotoUrl = url;
          SignupExtras.photoPath = null;
        }
        if (_profilePhotoUrl == null && _coverPhotoUrl == null) {
          await UserService.instance.setOnboardingPhotos(skip: true);
        } else {
          await UserService.instance.setOnboardingPhotos(
            profilePhotoUrl: _profilePhotoUrl,
            coverPhotoUrl: _coverPhotoUrl,
          );
        }
        await UserService.instance.completeOnboarding();
        if (!mounted) return;
        final firstName = AuthSession.instance.user?.name.split(' ').first;
        final navigator = Navigator.of(context);
        navigator.pushReplacementNamed('/');
        final welcome = (firstName == null || firstName.isEmpty)
            ? 'Welcome to Studio 3'
            : 'Welcome to Studio 3, $firstName';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (navigator.context.mounted) {
            showStudioToast(navigator.context, welcome);
          }
        });
      } catch (e) {
        _showError(e);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
  }

  /// Saves the answers and goes on to the photos. None is Skip for now: the server needs a
  /// role to finish sign up, so it gets the neutral one (Exploring and events).
  Future<void> _saveRoles(List<String> roles) async {
    setState(() => _loading = true);
    try {
      await UserService.instance.setRoles(roles);
      if (!mounted) return;
      setState(() => _step = 1);
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Testing fix #9: a second cover (or profile photo) used to come back with the first one's
  /// URL and the cached first photo stayed. The picked file shows at once with a loader over
  /// it; once uploaded its URL is fresh (`?v=`), and the one it replaces leaves the caches.
  /// A failed upload goes back to what showed before.
  Future<void> _uploadPhoto(String purpose) async {
    final profile = purpose == MediaPurpose.profile;
    if (_loading || (profile ? _uploadingProfile : _uploadingCover)) return;
    // The system picker needs no photo access: nothing is asked first (testing fix #2).
    // Cropped first: round for the photo, wide for the cover (testing fix #22).
    final file = await pickCroppedPhoto(context, purpose);
    if (file == null || !mounted) return;
    final before = profile ? _profileFile : _coverFile;
    setState(() {
      if (profile) {
        _profileFile = file;
        _uploadingProfile = true;
      } else {
        _coverFile = file;
        _uploadingCover = true;
      }
    });
    try {
      final url = await uploadPickedPhoto(
        purpose,
        file,
        replacing: profile ? _profilePhotoUrl : _coverPhotoUrl,
      );
      if (!mounted) return;
      setState(() {
        if (profile) {
          _profilePhotoUrl = url;
          // The photo from the sign-up form is replaced, not uploaded on Finish.
          SignupExtras.photoPath = null;
        } else {
          _coverPhotoUrl = url;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => profile ? _profileFile = before : _coverFile = before);
      _showError(e);
    } finally {
      if (mounted) {
        setState(() => profile ? _uploadingProfile = false : _uploadingCover = false);
      }
    }
  }

  void _showError(Object e) {
    final message = e is ApiException ? e.message : e.toString();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return StudioLoadingGate(
      loading: _loading,
      child: SignInStepScaffold(
        progressCurrent: _step == 0 ? 3 : null,
        bottom: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioButton(
              label: _step == 1 ? 'Finish' : 'Continue',
              height: 54,
              // Continue needs an answer; Finish waits for a photo still uploading.
              onPressed: (_step == 0 && _roles.isEmpty) || _uploadingPhoto ? null : _next,
            ),
            if (_step == 0) ...[
              const SizedBox(height: 4),
              AuthGhostButton(
                label: 'Skip for now',
                onPressed: _loading ? null : () => _saveRoles(const []),
              ),
            ],
          ],
        ),
        body: _step == 0 ? _buildRoleStep() : _buildPhotosStep(),
      ),
    );
  }

  Widget _buildRoleStep() {
    final c = context.studio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What brings you to Studio 3?', style: StudioType.title32(color: c.textPrimary)),
        const SizedBox(height: 10),
        Text(
          "We'll use this to get your feed started.",
          style: StudioType.body16(color: c.textSecondary),
        ),
        const SizedBox(height: 28),
        // One or more (testing fix #15): each answer turns on and off on its own.
        for (var i = 0; i < _roleOptions.length; i++)
          StudioSelectRow(
            title: _roleOptions[i].$2,
            subtitle: _roleOptions[i].$3,
            selected: _roles.contains(_roleOptions[i].$1),
            exclusive: false,
            divider: i < _roleOptions.length - 1,
            onTap: () => setState(() {
              final role = _roleOptions[i].$1;
              if (!_roles.remove(role)) _roles.add(role);
            }),
          ),
      ],
    );
  }

  Widget _buildPhotosStep() {
    final c = context.studio;
    final hasProfile = _profileFile != null || _profilePhotoUrl != null || SignupExtras.photoPath != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add a photo', style: StudioType.title32(color: c.textPrimary)),
        const SizedBox(height: 10),
        Text(
          'Add a profile photo and cover image, or tap Finish to skip for now.',
          style: StudioType.body16(color: c.textSecondary),
        ),
        const SizedBox(height: 40),
        GestureDetector(
          onTap: () => _uploadPhoto(MediaPurpose.profile),
          child: Row(
            children: [
              if (_profileFile != null)
                PickedPhoto(
                  key: const ValueKey('picked-profile'),
                  file: _profileFile!,
                  width: 72,
                  height: 72,
                  circle: true,
                  uploading: _uploadingProfile,
                )
              else if (_profilePhotoUrl != null)
                ProfileAvatar(url: _profilePhotoUrl, size: 72)
              else if (SignupExtras.photoPath != null)
                ClipOval(
                  child: Image.file(
                    File(SignupExtras.photoPath!),
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Container(
                  width: 72,
                  height: 72,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                  child: StudioIcon(StudioIcons.post, size: 28, color: c.textTertiary),
                ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasProfile ? 'Profile photo added' : 'Add a photo',
                    style: StudioType.body15(color: c.textPrimary).copyWith(fontWeight: StudioType.medium),
                  ),
                  const SizedBox(height: 2),
                  Text('Optional', style: StudioType.label13(color: c.textTertiary)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        GestureDetector(
          onTap: () => _uploadPhoto(MediaPurpose.cover),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _coverFile != null
                    ? PickedPhoto(
                        key: const ValueKey('picked-cover'),
                        file: _coverFile!,
                        width: double.infinity,
                        height: 120,
                        uploading: _uploadingCover,
                      )
                    : ProfileCoverImage(
                        url: _coverPhotoUrl,
                        width: double.infinity,
                        height: 120,
                      ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _coverFile == null && _coverPhotoUrl == null ? 'Add cover photo' : 'Cover photo added',
                      style: StudioType.body15(color: c.textPrimary).copyWith(fontWeight: StudioType.medium),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

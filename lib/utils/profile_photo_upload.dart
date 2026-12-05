import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image_picker/image_picker.dart';

import '../screens/photo_crop_page.dart';
import '../services/api_exception.dart';
import '../services/media_service.dart';
import '../services/user_service.dart';
import '../widgets/uploading_dialog.dart';

final _picker = ImagePicker();

// Testing fix #9 (cover photo reverts in sign up): the server saved every profile photo and
// cover under one file name per person, so a second upload came back with the same URL and
// every image cache kept showing the first photo. Each upload's URL now gets `?v=<time>`, so
// no cache has seen it, and the URL it replaces is dropped from the caches. The server now
// names each upload anew too (BACKEND_CHANGES B42); the `v` keeps older servers right.

/// The system photo picker (no photo access needed: testing fix #2).
Future<XFile?> pickPhoto() => debugPickPhoto?.call() ?? _picker.pickImage(source: ImageSource.gallery);

/// For tests: the photo the picker returns.
@visibleForTesting
Future<XFile?> Function()? debugPickPhoto;

/// For tests: the crop screen's answer, in place of opening it.
@visibleForTesting
Future<File?> Function(String imagePath, PhotoCropShape shape)? debugCropPhoto;

/// Picks a photo and opens the crop screen for [purpose] (`profile`: square, shown round;
/// `cover`: as wide as the profile shows it). The cropped JPEG, or null when nothing was
/// picked or the crop was cancelled (testing fix #22). Sign up, onboarding, Edit profile and
/// the profile photo sheet all come through here.
Future<File?> pickCroppedPhoto(BuildContext context, String purpose) async {
  final picked = await pickPhoto();
  if (picked == null || !context.mounted) return null;
  final shape = PhotoCropShape.forPurpose(purpose);
  final crop = debugCropPhoto;
  return crop != null ? crop(picked.path, shape) : PhotoCropPage.open(context, picked.path, shape);
}

/// [url] with `v` set to [at] (now): a URL no image cache has seen.
String freshPhotoUrl(String url, {DateTime? at}) {
  final uri = Uri.parse(url);
  final v = (at ?? DateTime.now()).microsecondsSinceEpoch.toString();
  return uri.replace(queryParameters: {...uri.queryParameters, 'v': v}).toString();
}

/// Drops [url] from the image cache in memory and from the photo cache on disk.
void forgetCachedPhoto(String? url) {
  if (url == null || url.isEmpty) return;
  PaintingBinding.instance.imageCache
    ..evict(NetworkImage(url))
    ..evict(CachedNetworkImageProvider(url));
  if (debugSkipDiskCache) return;
  // On disk is housekeeping only (the new URL differs anyway), so nothing waits on it.
  unawaited(CachedNetworkImage.evictFromCache(url).catchError((_) => false));
}

/// Widget tests have no disk cache (its database is a plugin).
@visibleForTesting
bool debugSkipDiskCache = false;

/// Puts the photo just uploaded in the photo cache under its URL, so the profile and every
/// avatar show it at once instead of downloading what's already on the phone. Best effort:
/// on a failure it's downloaded as before.
Future<void> _keepUploadedPhoto(String url, File file) async {
  if (debugSkipDiskCache) return;
  try {
    final ext = file.path.contains('.') ? file.path.split('.').last.toLowerCase() : 'jpg';
    await DefaultCacheManager()
        .putFile(url, await file.readAsBytes(), fileExtension: ext)
        .timeout(const Duration(seconds: 3));
  } catch (_) {}
}

/// Uploads [file] as a profile photo or cover ([purpose]) and returns its fresh URL; the
/// cached copy of [replacing], the URL it takes the place of, is dropped, and the new one is
/// cached from the file, so it shows without a download.
Future<String> uploadPickedPhoto(String purpose, File file, {String? replacing}) async {
  final url = await MediaService.instance.uploadFile(purpose: purpose, file: file);
  forgetCachedPhoto(replacing);
  forgetCachedPhoto(url);
  final fresh = freshPhotoUrl(url);
  await _keepUploadedPhoto(fresh, file);
  return fresh;
}

/// Picks an image, crops it (testing fix #22) and uploads it for [purpose]. Does not persist
/// profile fields.
///
/// With [onPicked], the caller shows the picked file at once while it uploads (and goes back
/// to what it showed before if the upload fails, which returns null); without it, a loading
/// dialog covers the screen.
Future<String?> pickAndUploadPhoto(
  BuildContext context,
  String purpose, {
  String? replacing,
  ValueChanged<File>? onPicked,
}) async {
  final file = await pickCroppedPhoto(context, purpose);
  if (file == null || !context.mounted) return null;
  final preview = onPicked != null;
  if (preview) {
    onPicked(file);
  } else {
    showUploadingDialog(context);
  }
  try {
    return await uploadPickedPhoto(purpose, file, replacing: replacing);
  } catch (e) {
    if (!context.mounted) return null;
    final message = e is ApiException ? e.message : e.toString();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    return null;
  } finally {
    if (!preview && context.mounted) hideUploadingDialog(context);
  }
}

/// Picks a profile photo, uploads it, and persists via [UserService.updateMe].
Future<String?> pickAndUploadProfilePhoto(
  BuildContext context, {
  String? replacing,
  ValueChanged<File>? onPicked,
}) async {
  final url = await pickAndUploadPhoto(context, 'profile', replacing: replacing, onPicked: onPicked);
  if (url == null) return null;
  try {
    await UserService.instance.updateMe(profilePhotoUrl: url);
    return url;
  } catch (e) {
    if (!context.mounted) return null;
    final message = e is ApiException ? e.message : e.toString();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    return null;
  }
}

/// Picks a cover photo and uploads it. Caller saves via updateMe.
Future<String?> pickAndUploadCoverPhoto(BuildContext context, {String? replacing, ValueChanged<File>? onPicked}) {
  return pickAndUploadPhoto(context, 'cover', replacing: replacing, onPicked: onPicked);
}

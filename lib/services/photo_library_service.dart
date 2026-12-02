import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

/// Whether the in-app grid may read the photo library.
enum PhotoAccess {
  /// Full access, or the photos the person chose (iPhone "Selected photos", Android 14
  /// "Select photos"): the grid shows what it can see.
  granted,

  /// Refused: only the phone's Settings can change it now.
  refused,
}

/// Enumerates device photo albums/assets for the custom in-app gallery
/// picker (`PostGalleryPicker`).
///
/// Access goes through photo_manager's own permission calls (testing fix #2, 2 Dec 2026),
/// the same plugin that reads the grid. It used permission_handler before, which on iPhone
/// never reported Photos as granted (the Podfile has no `PERMISSION_PHOTOS` switch) and on
/// Android 12 and older has no photos permission at all, so the grid asked again or never
/// opened. Here: Photos on iPhone, photos and videos in one prompt on Android 13+,
/// "Select photos" on Android 14, storage on Android 12 and older.
///
/// The system pickers (`image_picker`: profile photo, cover, Scene cover) need no access
/// at all and don't ask.
class PhotoLibraryService {
  PhotoLibraryService._();
  static final PhotoLibraryService instance = PhotoLibraryService._();

  PermissionRequestOption _option(bool forVideo) => PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: forVideo ? RequestType.common : RequestType.image,
          mediaLocation: false,
        ),
      );

  /// The current state, without asking.
  Future<PhotoAccess> currentAccess({bool forVideo = false}) async {
    final state = await PhotoManager.getPermissionState(requestOption: _option(forVideo));
    return state.hasAccess ? PhotoAccess.granted : PhotoAccess.refused;
  }

  /// Shows the phone's own prompt only while it can still be shown, and never a popup of
  /// ours. iPhone asks once, while the person hasn't decided; after "Don't allow" only
  /// Settings can change it. Android can't tell "never asked" from "refused once", so it
  /// is asked, and Android itself decides whether its prompt may show again.
  Future<PhotoAccess> ensureAccess({bool forVideo = false}) async {
    final option = _option(forVideo);
    final state = await PhotoManager.getPermissionState(requestOption: option);
    if (state.hasAccess) return PhotoAccess.granted;
    if (defaultTargetPlatform == TargetPlatform.iOS && state != PermissionState.notDetermined) {
      return PhotoAccess.refused;
    }
    final answer = await PhotoManager.requestPermissionExtend(requestOption: option);
    return answer.hasAccess ? PhotoAccess.granted : PhotoAccess.refused;
  }

  /// The app's own page in the phone's Settings.
  Future<void> openSettings() => PhotoManager.openSetting();

  /// Albums including the aggregate "Recent" (all photos, and videos when
  /// [type] is [RequestType.common]) entry first.
  Future<List<AssetPathEntity>> fetchAlbums({
    RequestType type = RequestType.image,
  }) {
    return PhotoManager.getAssetPathList(
      type: type,
      filterOption: FilterOptionGroup(
        orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)],
      ),
    );
  }

  Future<AssetEntity?> fetchCover(AssetPathEntity album) async {
    final assets = await album.getAssetListRange(start: 0, end: 1);
    return assets.isEmpty ? null : assets.first;
  }

  Future<List<AssetEntity>> fetchAssets(
    AssetPathEntity album, {
    int page = 0,
    int size = 100,
  }) {
    return album.getAssetListPaged(page: page, size: size);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../theme/studio_colors.dart';

/// The app's one icon set: Iconoir (iconoir.com, MIT, `assets/icons/Iconoir-LICENSE.txt`),
/// regular weight at stroke 1.5, the icons the canvases draw (`data-iconoir` on each `<svg>`;
/// testing fix #32, catalog in docs/new-ui/ICONS.md). Solid only for an active state: the
/// saved bookmark, the liked heart, a play mark, a selected check.
///
/// Each name says what it is for; several share one Iconoir glyph where the canvases do (Post,
/// Add a photo, New folder and Attach are all `plus`). Sizes are 2 px over the canvases'
/// (20 → 22, 22 → 24, …).
abstract final class StudioIcons {
  static const String _dir = 'assets/icons';

  // Navigation and moving through the app.
  static const String back = '$_dir/nav-arrow-left.svg';
  static const String backBold = back;
  static const String chevronRight = '$_dir/nav-arrow-right.svg';
  static const String chevronDown = '$_dir/nav-arrow-down.svg';
  static const String arrowRight = '$_dir/arrow-right.svg';

  /// The tab bar: Home, Explore, Post, Events (`home-simple`, `compass`, `plus`, `calendar`).
  /// The active tab stays the outline on its pill, as the canvases draw it.
  static const String home = '$_dir/home-simple.svg';
  static const String explore = '$_dir/compass.svg';
  static const String post = '$_dir/plus.svg';
  static const String events = '$_dir/calendar.svg';
  static const String profile = '$_dir/user.svg';

  // Adding, closing, confirming.
  static const String plus = '$_dir/plus.svg';
  static const String addBold = plus;

  /// Add a photo, New folder, New message (`plus`, as `PostCover`, `SavedSheet`, `NotifMessages`).
  static const String newFolder = plus;

  /// `Conversation`: attach a photo or video is the canvas's `plus`.
  static const String attach = plus;
  static const String close = '$_dir/xmark.svg';

  /// Unlink a piece from a Scene: the canvas's small `xmark`.
  static const String unlink = close;
  static const String check = '$_dir/check.svg';

  /// A selected card, and the published mark (solid: an active state).
  static const String checkCircleSolid = '$_dir/check-circle-solid.svg';

  // A piece and what you do with it.
  static const String save = '$_dir/bookmark.svg';
  static const String saved = '$_dir/bookmark-solid.svg';

  /// Not on any canvas: the piece page keeps its like (plan rule 4). Liked is the solid heart
  /// in Ink, not red.
  static const String like = '$_dir/heart.svg';
  static const String liked = '$_dir/heart-solid.svg';
  static const String share = '$_dir/share-ios.svg';
  static const String shareBold = share;
  static const String more = '$_dir/more-horiz.svg';

  /// Conversation and Folder options.
  static const String folderOptions = more;
  static const String chat = '$_dir/chat-bubble.svg';

  /// `Conversation` Send: the canvas's `arrow-up`.
  static const String send = '$_dir/arrow-up.svg';
  static const String edit = '$_dir/edit-pencil.svg';
  static const String renameFolder = edit;
  static const String deleteFolder = '$_dir/trash.svg';
  static const String delete = deleteFolder;
  static const String folder = '$_dir/folder.svg';
  static const String link = '$_dir/link.svg';

  /// `Main` series cards: the piece count's `album`.
  static const String layers = '$_dir/album.svg';

  /// `PostCreate`: Piece (`hashtag`) and Scene (`media-video`), as the canvas.
  static const String pieceGrid = '$_dir/hashtag.svg';
  static const String video = '$_dir/media-video.svg';
  static const String scene = video;
  static const String videoOff = '$_dir/video-camera-off.svg';
  static const String image = '$_dir/media-image.svg';

  /// A profile's empty Collection: a stack of pictures.
  static const String collection = '$_dir/media-image-list.svg';

  /// A picture that didn't load.
  static const String imageOff = '$_dir/media-image-xmark.svg';

  /// `BehindTheWork` video Scene cards and players: the solid play triangle.
  static const String play = '$_dir/play-solid.svg';

  /// `SceneViewer` top bar: sound on and off.
  static const String soundOn = '$_dir/sound-high.svg';
  static const String soundOff = '$_dir/sound-off.svg';

  /// Publish a draft.
  static const String publish = '$_dir/upload.svg';

  // Finding things.
  static const String search = '$_dir/search.svg';

  /// `Main` feed switcher: the small `nav-arrow-down` after "For you".
  static const String filter = chevronDown;

  /// `EvTab` filters.
  static const String sliders = '$_dir/filter-list.svg';

  /// `Main` Inbox, unread items (`bell`).
  static const String inbox = '$_dir/bell.svg';
  static const String bellOff = '$_dir/bell-off.svg';
  static const String mail = '$_dir/mail.svg';
  static const String mailUnread = '$_dir/mail-in.svg';

  // Events.
  static const String qrCode = '$_dir/qr-code.svg';

  /// `EvTab` Your events and Manage event (the canvas's `qr-code`; Iconoir has no ticket).
  static const String ticket = qrCode;

  /// Scan tickets at the door.
  static const String scan = qrCode;
  static const String camera = '$_dir/camera.svg';
  static const String location = '$_dir/map-pin.svg';

  /// "On the block": pieces at auction (`hammer`).
  static const String auction = '$_dir/hammer.svg';

  /// `SellerIntro`: "Set up payouts" (`wallet`). Add to Apple Wallet is Apple's own button.
  static const String wallet = '$_dir/wallet.svg';

  // Selling, collecting, account.
  static const String card = '$_dir/credit-card.svg';
  static const String lock = '$_dir/lock.svg';
  static const String eye = '$_dir/eye.svg';
  static const String eyeOff = '$_dir/eye-closed.svg';
  static const String settings = '$_dir/settings.svg';

  /// `ProfileOwn` cover, sellers only: Insights (`stats-report`).
  static const String insights = '$_dir/stats-report.svg';

  /// `PieceCollectedOwner` tracker: packed and shipped.
  static const String package = '$_dir/package.svg';
  static const String truck = '$_dir/truck.svg';

  // Safety and help.
  static const String block = '$_dir/prohibition.svg';
  static const String report = '$_dir/triangle-flag.svg';
  static const String info = '$_dir/info-circle.svg';

  /// An error, with its words beside it (testing fix #23: a wrong sign-in code).
  static const String alert = '$_dir/warning-circle.svg';

  // The photo editor (Scene photos): its Size, Crop and Adjust tools (Adjust is [sliders]),
  // then rotate, flip and the three adjustments.
  static const String resize = '$_dir/scale-frame-enlarge.svg';
  static const String crop = '$_dir/crop.svg';
  static const String cropRotate = '$_dir/crop-rotate-tl.svg';
  static const String flip = '$_dir/flip.svg';
  static const String brightness = '$_dir/sun-light.svg';
  static const String contrast = '$_dir/droplet-half.svg';
  static const String exposure = '$_dir/brightness.svg';
}

/// An icon from [StudioIcons] in one colour (defaults to the current text colour). 26 unless
/// sized: the canvases' 24, 2 px larger (testing fix #32).
class StudioIcon extends StatelessWidget {
  const StudioIcon(this.asset, {super.key, this.size = 26, this.color, this.semanticLabel});

  final String asset;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DefaultTextStyle.of(context).style.color ?? context.studio.textPrimary;
    return SvgPicture.asset(
      asset,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
      semanticsLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
    );
  }
}

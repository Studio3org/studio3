# Icons

Every icon in the app is an [Iconoir](https://iconoir.com) icon (MIT, `assets/icons/Iconoir-LICENSE.txt`), the set the design canvases draw (testing fix #32). One set only: the old board-extracted SVGs, `assets/nav`, `assets/piece`, `assets/post` icons and Material `Icons` are gone.

## Rules

- **Through `StudioIcon` only.** `StudioIcon(StudioIcons.x, size: …, color: …)`. No `Icon(Icons.…)`, no `SvgPicture` for an icon. `SvgPicture` is left only in `StudioIcon`, the brand marks (`studio_logo.dart`, the ticket's logo) and Google's Add to Google Wallet badge. `studio_components_test.dart` (group "icons") checks this in the source.
- **Regular, stroke 1.5.** The files are Iconoir's own `icons/regular/<name>.svg`, unchanged (24 grid, `stroke="currentColor"`, so `StudioIcon` colours them).
- **Solid only for an active state:** saved (`bookmark-solid`), liked (`heart-solid`), selected (`check-circle-solid`), and the play glyph on media (`play-solid`). The selected tab stays an outline on its white pill, as the canvas draws it (Iconoir has no solid `home-simple` or `calendar`).
- **2 px larger than the canvas.** The canvases draw most icons at 24 (nav and top bars 22, row chevrons 18 or 16); the app draws each 2 px larger: `StudioIcon` defaults to 26, the floating nav to 26 (Post "+" 28), top-bar icons 24, row chevrons 20 or 18. Icons sized from their container (the avatar's person glyph) stay proportional.
- **Tap areas stay 44 × 44.** A bigger glyph never shrinks a target: small icons sit in a 44 box or inside `StudioTapArea` (around the `GestureDetector`, not inside it).
- **Adding one:** copy `icons/regular/<name>.svg` from the Iconoir repository into `assets/icons/`, add a constant to `StudioIcons` and a row here. The test fails on a file no constant uses, or a constant with no file.

## From the canvases

Sizes are the canvas's → the app's. Boards are the canvas boards that draw the icon.

| Icon | Iconoir | `StudioIcons` | Size | Boards |
|---|---|---|---|---|
| ![nav-arrow-left](../../assets/icons/nav-arrow-left.svg) | `nav-arrow-left` | `back`, `backBold` | 22 → 24, 20 → 22 | ArtistAuctionEnd, ArtistAuctionLive, ArtistAuctionPayment, ArtistAuctionUnsold, ArtistPieceRequest, BehindTheWork, BidLeading, BidOutbid, BuyAddress, BuyPiece, BuyPieceFull, BuyPieceScrolled, BuyShipping, CollectedBadge, Conversation, Drafts, EvCancelled, EvCheckout, EvDetail, EvMyTickets, EvPast, EvSavedEvents, EvSoldOut, EvTicket, EventPage, HostAge, HostArtMode, HostCancel, HostConflict, HostDate, HostDetails, HostEditTicket, HostGuestList, HostLineup, HostManage, HostPieceQR, HostReschedule, HostReview, HostTagPieces, HostTickets, Insights, ListOwnerPiece, ListPricing, LoginPassword, LoginReset, MessagePiece, NotifActivity, NotifEmptyActivity, NotifEmptyMessages, NotifMessages, NotifSettings, PieceCollected, PieceCollectedArtist, PieceCollectedOwner, PieceMadeWith, PieceNotForSale, PostAvailAuction, PostAvailFixed, PostCover, PostDetailsForSale, PostDetailsProgress, PostMaterials, PostMaterialsSearch, PostNFSAvail, PostNFSDetails, PostNFSReview, PostRelatedScenes, PostReview, ProfileCollector, ProfileOwn, ProfileOwnSeries, ProfilePrivate, ProfileRequested, ProfileSeller, SavedAvailable, SavedCollection, SavedEmpty, SavedFolder, SavedFolderMenu, SavedHoldMenu, SceneCover, SceneDetails, ScenePhotoDetails, ScenePhotoEdit, ScenePhotoEditSize, ScenePiecesSheet, SceneTrim, SceneViewer, SceneViewerPhoto, SellerPrompt, SellerStripe, SellerStudio, SeriesPage, Settings, SettingsAccount, SettingsDelete, SettingsFollowRequests, SettingsPayment, SettingsPrivacy, SettingsPurchases, SettingsSales, SettingsSelling, SignIn1Sheet, SignIn2Code, SignIn3Profile, SignIn4Intention, SignIn5Done |
| ![nav-arrow-right](../../assets/icons/nav-arrow-right.svg) | `nav-arrow-right` | `chevronRight` | 18 → 20, 16 → 18, 20 → 22, 14 → 16 | BidCheckout, BidLeading, BidOutbid, BidVerify, BuyCheckoutEmpty, BuyCheckoutReady, BuyPiece, BuyPieceFull, BuyPieceScrolled, Drafts, EditProfile, EvCheckout, EvMyTickets, EvSavedEvents, HostArtMode, HostDate, HostDetails, HostManage, Insights, ListOwnerPiece, NotifActivity, PieceCollected, PieceCollectedArtist, PieceCollectedOwner, PieceNotForSale, PostCreate, PostDetailsForSale, PostDetailsProgress, PostListLater, PostNFSDetails, ProfileSignedOut, SceneDetails, ScenePhotoDetails, ScenePhotoPosted, ScenePiecesSheet, ScenePosted, SceneViewer, SceneViewerPhoto, Settings, SettingsAccount, SettingsDelete, SettingsPayment, SettingsPrivacy, SettingsPurchases, SettingsSales, SettingsSelling, SignIn1Sheet, SignIn5Done |
| ![nav-arrow-down](../../assets/icons/nav-arrow-down.svg) | `nav-arrow-down` | `chevronDown`, `filter` | 18 → 20, 14 → 16 | EvCancelled, EvDetail, EvTab, Main, MainGallery |
| ![arrow-right](../../assets/icons/arrow-right.svg) | `arrow-right` | `arrowRight` | 16 → 18, 14 → 16 | EvTab, Main, MainGallery, NotifEmptyActivity, NotifEmptyMessages, SavedEmpty |
| ![home-simple](../../assets/icons/home-simple.svg) | `home-simple` | `home` | 24 → 26 | BehindTheWork, CollectedBadge, Explore, Main, MainGallery, ProfileCollector, ProfileOwn, ProfileOwnSeries, ProfileSeller, ProfileSignedOut |
| ![compass](../../assets/icons/compass.svg) | `compass` | `explore` | 24 → 26 | BehindTheWork, CollectedBadge, Explore, Main, MainGallery, ProfileCollector, ProfileOwn, ProfileOwnSeries, ProfileSeller, ProfileSignedOut |
| ![plus](../../assets/icons/plus.svg) | `plus` | `post`, `plus`, `addBold`, `newFolder`, `attach` | 26 → 28, 24 → 26, 20 → 22, 14 → 16, 18 → 20, 22 → 24 | BehindTheWork, CollectedBadge, Conversation, EvTab, Explore, ListDone, Main, MainGallery, NotifEmptyMessages, NotifMessages, PostCover, PostMaterials, PostMaterialsSearch, PostNFSDone, PostSuccess, ProfileCollector, ProfileOwn, ProfileOwnSeries, ProfileSeller, ProfileSignedOut, SavedCollection, SavedSheet, SceneDetails, ScenePhotoDetails, SignIn3Profile |
| ![calendar](../../assets/icons/calendar.svg) | `calendar` | `events` | 24 → 26, 18 → 20 | BehindTheWork, CollectedBadge, EventPage, Explore, Main, MainGallery, ProfileCollector, ProfileOwn, ProfileOwnSeries, ProfileSeller, ProfileSignedOut |
| ![user](../../assets/icons/user.svg) | `user` | `profile` | 22 → 24, 24 → 26 | ConvMenu, ProfileSignedOut |
| ![xmark](../../assets/icons/xmark.svg) | `xmark` | `close`, `unlink` | 22 → 24, 16 → 18, 11 → 13, 12 → 14 | BidCheckout, BidCollected, BidLost, BidReserveNotMet, BidSecondChance, BidWon, BuyCheckoutEmpty, BuyCheckoutReady, CollectConfirm, EvConfirmed, EvRSVPDone, HostLive, HostScanner, ListDone, MessagePiece, PostError, PostMaterials, PostNFSDone, PostPicker, PostSuccess, SceneDetails, ScenePhotoDetails, ScenePhotoPosted, ScenePosted, SellerDone, SellerIntro |
| ![check](../../assets/icons/check.svg) | `check` | `check` | 11 → 13, 16 → 18, 13 → 15, 18 → 20, 12 → 14, 26 → 28, 14 → 16 | BuyAddress, HostScanner, PieceCollectedArtist, PieceCollectedOwner, SellerDone, SellerStudio, SignIn3Profile, SignIn5Done |
| ![bookmark](../../assets/icons/bookmark.svg) | `bookmark` | `save` | 18 → 20, 20 → 22, 22 → 24, 26 → 28, 24 → 26 | BidLeading, BidOutbid, BuyPiece, BuyPieceFull, BuyPieceScrolled, EvCancelled, EvDetail, EvTab, Main, MainGallery, PieceCollected, PieceMadeWith, PieceNotForSale, SavedHoldMenu, ScenePiecesSheet, SceneViewer, SceneViewerPhoto, SignIn1Sheet, SignIn5Done |
| ![share-ios](../../assets/icons/share-ios.svg) | `share-ios` | `share`, `shareBold` | 22 → 24, 20 → 22, 18 → 20, 26 → 28 | ArtistAuctionEnd, ArtistAuctionLive, ArtistAuctionPayment, ArtistAuctionUnsold, BidLeading, BidOutbid, BuyPiece, BuyPieceFull, BuyPieceScrolled, EvCancelled, EvDetail, EventPage, HostManage, ListDone, ListOwnerPiece, PieceCollected, PieceCollectedArtist, PieceCollectedOwner, PieceNotForSale, PostNFSDone, PostSuccess, SavedHoldMenu, ScenePhotoPosted, ScenePiecesSheet, ScenePosted, SceneViewer, SceneViewerPhoto, SeriesPage |
| ![more-horiz](../../assets/icons/more-horiz.svg) | `more-horiz` | `more`, `folderOptions` | 22 → 24, 20 → 22, 24 → 26 | ArtistAuctionEnd, ArtistAuctionLive, ArtistAuctionPayment, ArtistAuctionUnsold, BidLeading, BidOutbid, BuyPiece, BuyPieceFull, BuyPieceScrolled, EvCancelled, EvDetail, ListOwnerPiece, PieceCollected, PieceCollectedArtist, PieceCollectedOwner, PieceNotForSale, ScenePiecesSheet, SceneViewer, SceneViewerPhoto |
| ![chat-bubble](../../assets/icons/chat-bubble.svg) | `chat-bubble` | `chat` | 22 → 24, 26 → 28 | BidLeading, BidOutbid, BuyPiece, BuyPieceFull, BuyPieceScrolled, PieceCollected, ScenePiecesSheet, SceneViewer, SceneViewerPhoto |
| ![arrow-up](../../assets/icons/arrow-up.svg) | `arrow-up` | `send` | 18 → 20 | Conversation, MessagePiece |
| ![edit-pencil](../../assets/icons/edit-pencil.svg) | `edit-pencil` | `edit`, `renameFolder` | 14 → 16, 20 → 22, 22 → 24 | EditProfile, HostAge, HostArtMode, HostDate, HostDetails, ListOwnerPiece, SavedFolderMenu |
| ![trash](../../assets/icons/trash.svg) | `trash` | `deleteFolder`, `delete` | 22 → 24 | SavedFolderMenu |
| ![folder](../../assets/icons/folder.svg) | `folder` | `folder` | 20 → 22 | SavedHoldMenu |
| ![album](../../assets/icons/album.svg) | `album` | `layers` | 14 → 16 | Main, MainGallery |
| ![hashtag](../../assets/icons/hashtag.svg) | `hashtag` | `pieceGrid` | 20 → 22 | PostCreate |
| ![media-video](../../assets/icons/media-video.svg) | `media-video` | `video`, `scene` | 20 → 22 | PostCreate |
| ![sound-high](../../assets/icons/sound-high.svg) | `sound-high` | `soundOn` | 22 → 24 | SceneViewer |
| ![search](../../assets/icons/search.svg) | `search` | `search` | 18 → 20, 22 → 24, 20 → 22 | BehindTheWork, BuyAddress, EvTab, Explore, HostGuestList, HostTagPieces, NewMessage, NotifMessages, PostLocation, PostMaterials, PostMaterialsSearch, PostMedium |
| ![filter-list](../../assets/icons/filter-list.svg) | `filter-list` | `sliders` | 20 → 22 | EvTab |
| ![bell](../../assets/icons/bell.svg) | `bell` | `inbox` | 22 → 24 | Main, MainGallery |
| ![bell-off](../../assets/icons/bell-off.svg) | `bell-off` | `bellOff` | 22 → 24, 16 → 18 | ConvMenu, NotifMessages |
| ![qr-code](../../assets/icons/qr-code.svg) | `qr-code` | `qrCode`, `ticket`, `scan` | 16 → 18, 22 → 24 | EvTab, HostLineup, HostPieceQR |
| ![map-pin](../../assets/icons/map-pin.svg) | `map-pin` | `location` | 18 → 20, 11 → 13 | EventPage, PieceCollectedArtist, PieceCollectedOwner, PostLocation, SellerIntro |
| ![wallet](../../assets/icons/wallet.svg) | `wallet` | `wallet` | 18 → 20 | SellerIntro |
| ![lock](../../assets/icons/lock.svg) | `lock` | `lock` | 28 → 30, 18 → 20 | ProfilePrivate, ProfileRequested, SellerStripe |
| ![eye](../../assets/icons/eye.svg) | `eye` | `eye` | 20 → 22 | LoginPassword, LoginReset, SignIn3Profile |
| ![settings](../../assets/icons/settings.svg) | `settings` | `settings` | 22 → 24 | ProfileOwn, ProfileOwnSeries, ProfileSignedOut |
| ![stats-report](../../assets/icons/stats-report.svg) | `stats-report` | `insights` | 22 → 24 | ProfileOwn, ProfileOwnSeries |
| ![truck](../../assets/icons/truck.svg) | `truck` | `truck` | 11 → 13 | PieceCollectedArtist, PieceCollectedOwner |
| ![prohibition](../../assets/icons/prohibition.svg) | `prohibition` | `block` | 22 → 24 | ConvMenu |
| ![triangle-flag](../../assets/icons/triangle-flag.svg) | `triangle-flag` | `report` | 22 → 24 | ConvMenu |
| ![info-circle](../../assets/icons/info-circle.svg) | `info-circle` | `info` | 16 → 18 | BidSheet, BuyShipping, PostAvailAuction, PostDetailsForSale, PostListLater, PostNFSDetails, SceneDetails, ScenePhotoDetails, SettingsPayment, SettingsSelling |
| ![warning-circle](../../assets/icons/warning-circle.svg) | `warning-circle` | `alert` | 18 → 20 | ArtistPieceRequest |

## For app features no canvas draws

Chosen from Iconoir in the same style.

| Icon | Iconoir | `StudioIcons` | Used for |
|---|---|---|---|
| ![check-circle-solid](../../assets/icons/check-circle-solid.svg) | `check-circle-solid` | `checkCircleSolid` | The card picked for a bid, a placed bid, and the published mark |
| ![bookmark-solid](../../assets/icons/bookmark-solid.svg) | `bookmark-solid` | `saved` | Saved (active state of `save`) |
| ![heart](../../assets/icons/heart.svg) | `heart` | `like` | Like on the piece page (kept, rule 4) |
| ![heart-solid](../../assets/icons/heart-solid.svg) | `heart-solid` | `liked` | Liked (active state of `like`) |
| ![link](../../assets/icons/link.svg) | `link` | `link` | Copy link (event page, reels) |
| ![video-camera-off](../../assets/icons/video-camera-off.svg) | `video-camera-off` | `videoOff` | A video that could not be read (Scene video edit) |
| ![media-image](../../assets/icons/media-image.svg) | `media-image` | `image` | The saved-to-collection toast with no image |
| ![media-image-xmark](../../assets/icons/media-image-xmark.svg) | `media-image-xmark` | `imageOff` | An image that failed to load |
| ![media-image-list](../../assets/icons/media-image-list.svg) | `media-image-list` | `collection` | A profile's empty Collection (Pieces uses `image`, Scenes `scene`) |
| ![play-solid](../../assets/icons/play-solid.svg) | `play-solid` | `play` | Play on a video tile or player (on media, solid like the platform players) |
| ![sound-off](../../assets/icons/sound-off.svg) | `sound-off` | `soundOff` | Video muted |
| ![upload](../../assets/icons/upload.svg) | `upload` | `publish` | A draft still publishing (profile grid) |
| ![mail](../../assets/icons/mail.svg) | `mail` | `mail` | Inbox with no conversations |
| ![mail-in](../../assets/icons/mail-in.svg) | `mail-in` | `mailUnread` | A conversation request |
| ![camera](../../assets/icons/camera.svg) | `camera` | `camera` | Camera permission on the scanners |
| ![hammer](../../assets/icons/hammer.svg) | `hammer` | `auction` | Auction (Iconoir has no gavel) |
| ![credit-card](../../assets/icons/credit-card.svg) | `credit-card` | `card` | A saved card (placing a bid) |
| ![eye-closed](../../assets/icons/eye-closed.svg) | `eye-closed` | `eyeOff` | Hide from collection; hide a password |
| ![package](../../assets/icons/package.svg) | `package` | `package` | Packed, on a collected piece: its progress bar |
| ![scale-frame-enlarge](../../assets/icons/scale-frame-enlarge.svg) | `scale-frame-enlarge` | `resize` | Photo editor: Size |
| ![crop](../../assets/icons/crop.svg) | `crop` | `crop` | Photo editor: Crop |
| ![crop-rotate-tl](../../assets/icons/crop-rotate-tl.svg) | `crop-rotate-tl` | `cropRotate` | Photo editor: rotate 90° |
| ![flip](../../assets/icons/flip.svg) | `flip` | `flip` | Photo editor: flip |
| ![sun-light](../../assets/icons/sun-light.svg) | `sun-light` | `brightness` | Photo editor: Brightness |
| ![droplet-half](../../assets/icons/droplet-half.svg) | `droplet-half` | `contrast` | Photo editor: Contrast |
| ![brightness](../../assets/icons/brightness.svg) | `brightness` | `exposure` | Photo editor: Exposure |

## Where the app differs from the canvas

- **Your events, tickets and the scanner** use `qr-code`, as the canvas does: Iconoir has no ticket.
- **Folder and Conversation options** use `more-horiz`; the canvas draws its own three filled dots there.
- **Auction** uses `hammer`: Iconoir has no gavel.
- **Add to Apple Wallet** is Apple's own button (`PKAddPassButton`) and Add to Google Wallet is Google's badge, so the canvas's `apple-wallet` glyph is not in the set.
- **The photo editor** (no canvas icon): Size `scale-frame-enlarge`, Crop `crop`, Adjust `filter-list` (`sliders`), Brightness `sun-light`, Contrast `droplet-half`, Exposure `brightness`.

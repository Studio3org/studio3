# Store listing graphics

The images to upload when publishing Studio 3. Every screen is the real app, showing original artwork generated for these images, so no other artist's work appears.

## App Store Connect (`app_store/`)

| Folder / file | Size | Upload to |
|---|---|---|
| `iphone_6.9in_1320x2868/` (6 images) | 1320 × 2868 | iPhone, 6.9" display. App Store Connect scales these down for smaller iPhones |
| `iphone_6.5in_1284x2778/` (6 images) | 1284 × 2778 | iPhone, 6.5" display |
| `ipad_13in_2064x2752/` (5 images) | 2064 × 2752 | iPad, 13" display (required: the app runs on iPad) |
| `app_icon_1024x1024.png` | 1024 × 1024 | Not uploaded separately: the icon comes from the build. Kept here for reference and marketing use |

Apple's rules: JPEG or PNG, no transparency, 1–10 images per size.

## Google Play Console (`play_store/`)

| Folder / file | Size | Upload to |
|---|---|---|
| `app_icon_512x512.png` | 512 × 512 | App icon (32-bit PNG, under 1 MB) |
| `feature_graphic_1024x500.png` | 1024 × 500 | Feature graphic (the cover). Required to publish |
| `phone_1080x1920/` (6 images) | 1080 × 1920 | Phone screenshots (9:16; at least 4 at 1080 px or more makes the app eligible for recommendations) |
| `tablet_7in_1440x2560/` (5 images) | 1440 × 2560 | 7-inch tablet screenshots |
| `tablet_10in_1440x2560/` (5 images) | 1440 × 2560 | 10-inch tablet screenshots (same images as 7-inch) |
| `app_icon_1024x1024.png` | 1024 × 1024 | Same master icon as the App Store copy |

Google's rules: JPEG or 24-bit PNG with no transparency, 2–8 images per device type, each side 320–3840 px.

## Making them again

After a screen changes, rebuild everything from the real app:

```bash
python tool/store_graphics/make_artwork.py        # the artwork (only if the art changes)
STORE_SHOTS=1 flutter test --no-pub test/store_graphics/store_screens_test.dart
python tool/store_graphics/compose.py             # rewrites this folder
```

- The headlines are in `SHOTS` in `tool/store_graphics/compose.py`.
- The names, pieces, event and messages on the screens are in `test/store_graphics/store_screens_test.dart`.

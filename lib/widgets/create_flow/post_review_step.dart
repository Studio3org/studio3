import 'package:flutter/material.dart';

import '../../data/post_material_options.dart';
import '../../models/listing_details.dart';
import '../../theme/studio_colors.dart';
import '../studio/studio_button.dart';
import 'listing_details_form.dart' show kShippingItemTypes, kShippingMaterials, kShippingPacking;
import 'post_flow_widgets.dart';

/// "Look it over" (`PostReview`, `PostNFSReview`): step 3 of 3 of posting a piece.
///
/// The piece card, the heading, an Availability card (Selling, and for a sale the price and
/// what the artist receives), a Details card and, for a sale, a Shipping card, each with Edit
/// back to its step; Publish. Details and Shipping show everything filled in on the details
/// step ([PostReviewRows]); the board draws only Size to Series (testing fix #4, plan 0.3).
class PostReviewStep extends StatelessWidget {
  const PostReviewStep({
    super.key,
    required this.cover,
    required this.title,
    required this.photoCount,
    required this.forSale,
    this.auction = false,
    required this.availabilityRows,
    required this.detailRows,
    this.shippingRows = const [],
    required this.onBack,
    required this.onEditPhotos,
    required this.onEditAvailability,
    required this.onEditDetails,
    required this.onPublish,
    this.publishing = false,
    this.actionLabel = 'Publish',
    this.subtitle,
  });

  /// "Save changes" when editing a piece (testing fix #17).
  final String actionLabel;

  /// Replaces the line under "Look it over".
  final String? subtitle;

  final Widget cover;
  final String title;
  final int photoCount;
  final bool forSale;
  final bool auction;
  final List<PostReviewRow> availabilityRows;
  final List<PostReviewRow> detailRows;

  /// Packed size, packing, item type and materials for the courier; no card when empty.
  final List<PostReviewRow> shippingRows;
  final VoidCallback onBack;
  final VoidCallback onEditPhotos;
  final VoidCallback? onEditAvailability;
  final VoidCallback onEditDetails;
  final VoidCallback onPublish;
  final bool publishing;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PostStepHeader(onBack: onBack, current: 3),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PostPieceCard(
                      cover: cover,
                      title: title,
                      photoCount: photoCount,
                      onEdit: onEditPhotos,
                    ),
                    const SizedBox(height: 20),
                    PostHeading(
                      title: 'Look it over',
                      subtitle: subtitle ?? (auction
                          ? "You can edit anything after it's live, except a running auction."
                          : forSale
                          ? "You can edit anything after it's live."
                          : 'You can list it for sale anytime from the piece page.'),
                    ),
                    const SizedBox(height: 20),
                    PostReviewCard(
                      title: 'Availability',
                      onEdit: onEditAvailability,
                      rows: availabilityRows,
                    ),
                    const SizedBox(height: 20),
                    PostReviewCard(title: 'Details', onEdit: onEditDetails, rows: detailRows),
                    if (shippingRows.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      PostReviewCard(title: 'Shipping', onEdit: onEditDetails, rows: shippingRows),
                    ],
                  ],
                ),
              ),
            ),
            PostBottomAction(
              button: StudioButton(
                label: actionLabel,
                height: 54,
                loading: publishing,
                onPressed: publishing ? null : onPublish,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The review's Details and Shipping rows: every field filled in on the details step, and
/// nothing for one left empty (no "Not set" rows). The board's rows come first in its order
/// (Size, Weight, Framing, Location, Medium, Series), then the rest in the form's order.
abstract final class PostReviewRows {
  static List<PostReviewRow> details({
    required ListingDetails? details,
    required bool forSale,
    String? description,
    String? location,
    String? medium,
    String? style,
    List<PostMaterialOption> materials = const [],
    String? series,
    int relatedScenes = 0,
    bool madeWithAi = false,
  }) {
    final d = details;
    final weight = d?.weight;
    final year = d?.yearCreated;
    final text = description?.trim() ?? '';
    return [
      if (d?.dimensionsLabel != null) PostReviewRow('Size', d!.dimensionsLabel!, mono: true),
      if (forSale && weight != null)
        PostReviewRow('Weight', '${ListingDetails.formatNumber(weight)} ${d!.weightUnit}', mono: true),
      if (forSale && _filled(d?.framingMounting)) PostReviewRow('Framing', d!.framingMounting!),
      if (_filled(location)) PostReviewRow('Location', location!),
      if (_filled(medium)) PostReviewRow('Medium', medium!),
      if (_filled(series)) PostReviewRow('Series', series!),
      if (_filled(style)) PostReviewRow('Style', style!),
      if (materials.isNotEmpty)
        PostReviewRow('Materials and tools', materials.map((m) => m.name).join('\n'), block: true),
      if (relatedScenes > 0)
        PostReviewRow('Related Scenes', relatedScenes == 1 ? '1 Scene' : '$relatedScenes Scenes'),
      if (text.isNotEmpty) PostReviewRow('Description', text, block: true),
      if (year != null) PostReviewRow('Year created', '$year', mono: true),
      if (_filled(d?.edition)) PostReviewRow('Edition', d!.edition!, mono: true),
      if (d?.signed != null) PostReviewRow('Signed', d!.signed! ? 'Yes' : 'No'),
      if (_filled(d?.handlingNotes)) PostReviewRow('Handling notes', d!.handlingNotes!.trim(), block: true),
      if (_filled(d?.provenance)) PostReviewRow('Provenance', d!.provenance!.trim(), block: true),
      if (madeWithAi) const PostReviewRow('Made with AI tools', 'Yes'),
    ];
  }

  /// For a sale: what the courier prices and packs on. Packing reads "The courier packs it"
  /// until another is picked, as on the details step.
  static List<PostReviewRow> shipping(ListingDetails? details, {required bool forSale}) {
    final d = details;
    if (!forSale || d == null) return const [];
    final sides = [d.packageLength, d.packageWidth, d.packageHeight];
    final materials = [for (final id in d.shippingMaterials) kShippingMaterials[id] ?? id];
    return [
      if (sides.every((v) => v != null))
        PostReviewRow(
          'Packed size',
          '${sides.map((v) => ListingDetails.formatNumber(v!)).join(' × ')} ${d.packageUnit}',
          mono: true,
        ),
      PostReviewRow('Packing', kShippingPacking[d.shippingPacking ?? 'not_packed']!),
      if (kShippingItemTypes[d.shippingItemType] != null)
        PostReviewRow('Item type', kShippingItemTypes[d.shippingItemType]!),
      if (materials.isNotEmpty) PostReviewRow('Materials or framing', materials.join(', '), block: true),
    ];
  }

  static bool _filled(String? value) => value != null && value.trim().isNotEmpty;
}

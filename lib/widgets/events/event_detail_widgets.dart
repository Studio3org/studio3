import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/studio_event.dart';
import '../../utils/money_format.dart' show formatMoney;
import '../studio/studio.dart';

/// Directions in the phone's maps app (Apple Maps on iOS, else Google Maps), to the pin when
/// there is one, else the address (`EvDetail` map, `EvTicket` Directions).
Future<void> openEventDirections(BuildContext context, StudioEvent event) async {
  final target = event.hasLocation ? '${event.latitude},${event.longitude}' : (event.address ?? event.venue);
  if (target.trim().isEmpty) return;
  final q = Uri.encodeComponent(target);
  final apple = !kIsWeb && Platform.isIOS;
  final uri = Uri.parse(
    apple ? 'https://maps.apple.com/?daddr=$q' : 'https://www.google.com/maps/dir/?api=1&destination=$q',
  );
  final opened = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!opened && context.mounted) showStudioToast(context, 'Could not open maps.', icon: null);
}

/// `Sat, Nov 21`: the When value in the bottom bar (`EvDetail`).
String eventDayLabel(StudioEvent e) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = e.localStart; // the event's own clock (B50)
  return '${weekdays[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
}

/// The line under a piece at the event (`EvDetail`): `$3,500` for sale, `Bid $1,300` (the
/// live high bid, else the starting bid) for an auction, `Sold` once it has gone; nothing for
/// work that is only on show.
String? eventPiecePriceLine(EventLineupItem item) {
  if (item.isAuction) {
    final live = item.auction;
    if (live != null && live.isClosed) {
      return live.winningBidCents != null ? 'Sold' : 'Auction ended';
    }
    final cents = item.currentCents;
    return cents == null ? 'Auction' : 'Bid ${formatMoney(cents)}';
  }
  if (item.mode == 'sale') {
    if (item.pieceStatus == 'sold') return 'Sold';
    final cents = item.priceCents;
    return cents == null ? null : formatMoney(cents);
  }
  return null;
}

/// How a piece sold at the event reaches its buyer, as the host set it (`NoteEvDetail`):
/// "Pickup at the event" or "Ships after the event". Nothing for work only on show, or once it
/// has sold.
String? eventPieceDeliveryLine(EventLineupItem item) {
  if (item.mode != 'sale' && !item.isAuction) return null;
  if (item.pieceStatus == 'sold' || (item.auction?.isClosed ?? false)) return null;
  return switch (item.deliveryMode) {
    'pickup' => 'Pickup at the event',
    'ship' => 'Ships after the event',
    _ => null,
  };
}

/// The bar's Tickets value (`EvDetail`): "Free", "$25", "Free to $25" or "$10 to $25".
/// Types the server says aren't on sale right now are left out (B22), unless that is all of them.
String eventTicketRange(List<EventTicketType> options) {
  if (options.isEmpty) return 'Free';
  final onSale = options.where((t) => t.onSale != false).toList();
  final prices = (onSale.isEmpty ? options : onSale).map((t) => t.priceCents).toList()..sort();
  String money(int cents) => cents == 0 ? 'Free' : formatMoney(cents);
  return prices.first == prices.last ? money(prices.first) : '${money(prices.first)} to ${money(prices.last)}';
}

/// An event flyer or piece image: the photo, or a plain Surface fill while it loads or when
/// there is none.
class EventCover extends StatelessWidget {
  const EventCover({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(color: context.studio.surface);
    if (url.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

/// [EventHero]'s space while an event opened from its id alone loads (or failed): the flyer's
/// plain Surface fill under the same top shade, with back. Nothing jumps when it arrives.
class EventHeroPlaceholder extends StatelessWidget {
  const EventHeroPlaceholder({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AspectRatio(
      aspectRatio: 390 / 470,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const EventCover(url: ''),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.25],
                colors: [Color(0x59111111), Color(0x00111111)],
              ),
            ),
          ),
          Positioned(
            top: top + 6,
            left: 6,
            child: StudioTopIcon(icon: StudioIcons.back, size: 24, onTap: onBack, semanticLabel: 'Back'),
          ),
        ],
      ),
    );
  }
}

/// The flyer at the top (`EvDetail`): full width at 390 × 470 with Ink 35 % → 0 over the
/// top quarter and 0 → 70 % over the bottom half; back, save, share and more as white 22 px
/// icons in 44 targets 6 from the edges; category Mono 11, name 28/500, venue 14 and the
/// Mono 12 schedule, 20 from the sides and 18 from the bottom.
class EventHero extends StatelessWidget {
  const EventHero({
    super.key,
    required this.event,
    required this.saved,
    required this.onBack,
    required this.onSave,
    required this.onShare,
    required this.onMore,
  });

  final StudioEvent event;
  final bool saved;
  final VoidCallback onBack;
  final VoidCallback onSave;
  final VoidCallback onShare;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    const white = StudioColors.galleryWhite;
    final top = MediaQuery.paddingOf(context).top;
    return AspectRatio(
      aspectRatio: 390 / 470,
      child: Stack(
        fit: StackFit.expand,
        children: [
          EventCover(url: event.imageUrl),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.25, 0.5, 1],
                colors: [Color(0x59111111), Color(0x00111111), Color(0x00111111), Color(0xB3111111)],
              ),
            ),
          ),
          Positioned(
            top: top + 6,
            left: 6,
            right: 6,
            child: Row(
              children: [
                StudioTopIcon(icon: StudioIcons.back, size: 24, onTap: onBack, semanticLabel: 'Back'),
                const Spacer(),
                StudioTopIcon(
                  icon: saved ? StudioIcons.saved : StudioIcons.save,
                  size: 24,
                  onTap: onSave,
                  semanticLabel: saved ? 'Saved' : 'Save',
                ),
                StudioTopIcon(icon: StudioIcons.share, size: 24, onTap: onShare, semanticLabel: 'Share'),
                StudioTopIcon(icon: StudioIcons.more, size: 24, onTap: onMore, semanticLabel: 'More'),
              ],
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // `EvCancelled`: CANCELLED in red beside the category.
                Text.rich(
                  TextSpan(
                    text: event.kicker,
                    children: [
                      if (event.isCancelled) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(text: 'CANCELLED', style: TextStyle(color: context.studio.alert)),
                      ],
                    ],
                  ),
                  key: const ValueKey('event-kicker'),
                  style: StudioType.mono(11, color: white).copyWith(letterSpacing: 0.5),
                ),
                const SizedBox(height: 4),
                Text(
                  event.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: StudioType.sans(
                    28,
                    weight: StudioType.medium,
                    letterSpacing: -0.5,
                    height: 1.25,
                    color: white,
                  ),
                ),
                if (event.venue.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(event.venue, style: StudioType.sans(14, color: white)),
                ],
                const SizedBox(height: 4),
                // A cancelled event's date is crossed out, in grey.
                Text(
                  event.scheduleLine,
                  key: const ValueKey('event-schedule'),
                  style: event.isCancelled
                      ? StudioType.mono(12, color: const Color(0xFF8E8E8E)).copyWith(
                          decoration: TextDecoration.lineThrough,
                          decorationColor: const Color(0xFF8E8E8E),
                        )
                      : StudioType.mono(12, color: white),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Hosted by (`EvDetail`): 36 avatar, "Hosted by **Name**" 14, the small Follow; 16 above and
/// below with a Line under it. The host sees "Your event" in place of Follow.
class EventHostRow extends StatelessWidget {
  const EventHostRow({
    super.key,
    required this.event,
    required this.followLabel,
    required this.followFilled,
    required this.onFollow,
    required this.onHost,
    this.followBusy = false,
    this.followIcon,
  });

  final StudioEvent event;
  final String followLabel;
  final bool followFilled;

  /// The check before Following.
  final String? followIcon;
  final bool followBusy;
  final VoidCallback onFollow;
  final VoidCallback onHost;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final name = event.hostName?.isNotEmpty == true ? event.hostName! : (event.hostUsername ?? '');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: StudioTapArea(
              child: GestureDetector(
              onTap: onHost,
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  StudioAvatar(url: event.hostAvatarUrl, size: 36, semanticLabel: name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: 'Hosted by ',
                        children: [
                          TextSpan(
                            text: name,
                            style: const TextStyle(fontWeight: StudioType.medium),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StudioType.body14(color: c.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
          const SizedBox(width: 12),
          if (event.isHost)
            Text('Your event', style: StudioType.label13(color: c.textSecondary))
          else
            StudioButton(
              label: followLabel,
              icon: followIcon,
              variant: StudioButtonVariant.small,
              filled: followFilled,
              loading: followBusy,
              onPressed: followBusy ? null : onFollow,
            ),
        ],
      ),
    );
  }
}

/// A section heading on the event page: 13 Graphite, regular.
class EventDetailHeading extends StatelessWidget {
  const EventDetailHeading(this.text, {super.key, this.top = 28, this.bottom = 12});

  final String text;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: Text(text, style: StudioType.label13(color: context.studio.textSecondary)),
    );
  }
}

/// Details (`EvDetail`): 15 at 1.55, cut after 4 lines with an underlined "Show more" 14
/// Graphite 6 below; "Show less" once open. No link when it fits.
class EventDetailsText extends StatefulWidget {
  const EventDetailsText(this.text, {super.key});

  final String text;

  @override
  State<EventDetailsText> createState() => _EventDetailsTextState();
}

class _EventDetailsTextState extends State<EventDetailsText> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final style = StudioType.sans(15, height: 1.55, color: c.textPrimary);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 4,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final long = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              maxLines: _open ? null : 4,
              overflow: _open ? null : TextOverflow.ellipsis,
              style: style,
            ),
            if (long)
              GestureDetector(
                onTap: () => setState(() => _open = !_open),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _open ? 'Show less' : 'Show more',
                    style: StudioType.body14(
                      color: c.textSecondary,
                    ).copyWith(decoration: TextDecoration.underline, decorationColor: c.textSecondary),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Featured artists (`EvDetail`): 68 avatars in 76 wide columns, 8 apart, name 12 under
/// them 6 below. Each opens the artist's profile.
class EventArtistsRow extends StatelessWidget {
  const EventArtistsRow({super.key, required this.artists, required this.onArtist});

  final List<EventPerson> artists;
  final void Function(EventPerson artist) onArtist;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < artists.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            GestureDetector(
              onTap: () => onArtist(artists[i]),
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: 76,
                child: Column(
                  children: [
                    StudioAvatar(url: artists[i].avatarUrl, size: 68, semanticLabel: artists[i].displayName),
                    const SizedBox(height: 6),
                    Text(
                      // First names under the photos; the host row keeps the full name.
                      artists[i].displayName.split(' ').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: StudioType.caption12(color: c.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pieces at this event (`EvDetail`): 150 × 200 images at radius 10, 12 apart, running to the
/// screen edge; title 14/500 8 below, then the price line 13 ([eventPiecePriceLine]).
class EventPiecesRow extends StatelessWidget {
  const EventPiecesRow({super.key, required this.items, required this.onPiece});

  final List<EventLineupItem> items;
  final void Function(EventLineupItem item) onPiece;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Semantics(
              button: true,
              child: GestureDetector(
                onTap: () => onPiece(items[i]),
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: 150,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(StudioRadius.card),
                        child: SizedBox(
                          width: 150,
                          height: 200,
                          child: EventCover(url: items[i].mediaUrl ?? ''),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        items[i].title?.isNotEmpty == true ? items[i].title! : 'Untitled',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: StudioType.body14(weight: StudioType.medium, color: c.textPrimary),
                      ),
                      if (eventPiecePriceLine(items[i]) case final line?) ...[
                        const SizedBox(height: 4),
                        Text(line, style: StudioType.label13(color: c.textPrimary)),
                      ],
                      if (eventPieceDeliveryLine(items[i]) case final delivery?) ...[
                        const SizedBox(height: 2),
                        Text(delivery, style: StudioType.caption12(color: c.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One host FAQ (`EvDetail`): question 15 with a chevron that turns, 14 above and below;
/// the answer 14 at 1.5 in Body under it when open; a Line under each.
class EventFaqRow extends StatefulWidget {
  const EventFaqRow({super.key, required this.question, required this.answer});

  final String question;
  final String answer;

  @override
  State<EventFaqRow> createState() => _EventFaqRowState();
}

class _EventFaqRowState extends State<EventFaqRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: GestureDetector(
              onTap: () => setState(() => _open = !_open),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(widget.question, style: StudioType.body15(color: c.textPrimary)),
                    ),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: StudioMotion.quick,
                      child: StudioIcon(StudioIcons.chevronDown, size: 20, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(widget.answer, style: StudioType.sans(14, height: 1.5, color: c.textBody)),
            ),
        ],
      ),
    );
  }
}

/// The bar when every ticket is gone (`EvSoldOut`): a Surface card 68 tall at radius 18, 16
/// from the sides; "Sold out" 16/500 over "Save it to hear if tickets open up" 12 Graphite,
/// and an outline Save (44, radius 12, 14/500) on the right. No waitlist at launch.
class EventSoldOutBar extends StatelessWidget {
  const EventSoldOutBar({super.key, required this.saved, required this.onSave});

  final bool saved;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, safe > 28 ? safe : 28),
      child: Container(
        height: 68,
        padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sold out', style: StudioType.sans(16, weight: StudioType.medium, color: c.textPrimary)),
                  const SizedBox(height: 2),
                  Text(
                    'Save it to hear if tickets open up',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: StudioType.caption12(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            StudioButton(
              label: saved ? 'Saved' : 'Save',
              variant: StudioButtonVariant.outline,
              expand: false,
              onPressed: onSave,
            ),
          ],
        ),
      ),
    );
  }
}

/// After the event (`EvPast`): a Surface box at radius 14, 14 16 padding, 14 at 1.5.
/// "Rescheduled. <the host's message>" (Phase 4.4), for the event page and the ticket.
String rescheduledNote(StudioEvent e) {
  final message = e.rescheduleMessage?.trim() ?? '';
  return message.isEmpty ? 'Rescheduled.' : 'Rescheduled. $message';
}

class EventEndedNote extends StatelessWidget {
  const EventEndedNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(StudioRadius.panel)),
      child: Text(text, style: StudioType.sans(14, height: 1.5, color: c.textPrimary)),
    );
  }
}

/// Work from the show (`EvPast`): "Work from the show" 17/500, then the pieces tagged at the
/// event as 110 × 147 images at radius 10, 12 apart, each opening the piece.
class EventShowWorkRow extends StatelessWidget {
  const EventShowWorkRow({super.key, required this.items, required this.onPiece});

  final List<EventLineupItem> items;
  final void Function(EventLineupItem item) onPiece;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 14),
          child: Text('Work from the show', style: StudioType.header17(weight: StudioType.medium, color: c.textPrimary)),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Semantics(
                  button: true,
                  label: items[i].title ?? 'Piece',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => onPiece(items[i]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(StudioRadius.card),
                      child: SizedBox(width: 110, height: 147, child: EventCover(url: items[i].mediaUrl ?? '')),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// What the bottom bar becomes on a cancelled event (`EvCancelled`): a red notice, the "!" in
/// a 22 circle (1.5 alert) beside "This event was cancelled" 15/500 alert and, for someone who
/// held tickets, the refund on its way (13 Graphite, 1.45), "Your spot was cancelled." for a
/// free event; then Browse events, outlined, 52 tall. On the page background with a Line on
/// top, 16 20 30 padding.
class EventCancelledBar extends StatelessWidget {
  const EventCancelledBar({super.key, required this.event, required this.onBrowse});

  final StudioEvent event;
  final VoidCallback onBrowse;

  /// The line under the title, or null for someone who held nothing.
  static String? detailFor(StudioEvent event) {
    final c = event.viewerCancellation;
    if (c == null) return null;
    if (c.free) return 'Your spot was cancelled.';
    if (c.refundCents <= 0) return null;
    return 'Your ${formatMoney(c.refundCents)} refund is on its way. It can take 5 to 10 days.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final detail = detailFor(event);
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      key: const ValueKey('event-cancelled-bar'),
      padding: EdgeInsets.fromLTRB(20, 16, 20, safe > 0 ? safe : 30),
      decoration: BoxDecoration(
        color: c.background,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: c.alert, width: 1.5),
                  ),
                  child: ExcludeSemantics(
                    child: Text('!', style: StudioType.sans(12, weight: FontWeight.w600, color: c.alert)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'This event was cancelled',
                        style: StudioType.sans(15, weight: StudioType.medium, color: c.alert),
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 3),
                        Text(detail, style: StudioType.sans(13, height: 1.45, color: c.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          StudioButton(
            label: 'Browse events',
            variant: StudioButtonVariant.outline,
            height: 52,
            onPressed: onBrowse,
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/event_check_in.dart';
import '../../models/studio_event.dart';
import '../../services/api_exception.dart';
import '../../services/event_service.dart';
import '../../services/offline_check_in.dart';
import '../../utils/profile_navigation.dart';
import '../../widgets/post_picker_search_field.dart';
import '../../widgets/studio/studio.dart';

/// Which guests the list shows (`HostGuestList` chips).
enum GuestListFilter { all, notHere, checkedIn }

/// One person on the guest list: every ticket they hold that still admits someone.
@visibleForTesting
class GuestListEntry {
  GuestListEntry(this.tickets);

  final List<CheckInTicket> tickets;

  CheckInTicket get first => tickets.first;
  String get name => first.displayName;
  String? get username => first.holderUsername;
  int get here => tickets.where((t) => t.isCheckedIn).length;
  bool get allHere => here == tickets.length;
  List<CheckInTicket> get waiting => [for (final t in tickets) if (!t.isCheckedIn) t];

  /// The latest check-in, for the time on a row where everyone is in.
  DateTime? get lastIn {
    DateTime? last;
    for (final t in tickets) {
      final at = t.checkedInAt;
      if (at != null && (last == null || at.isAfter(last))) last = at;
    }
    return last;
  }

  /// "VIP", "VIP · 2 tickets", "VIP · 1 of 2 here".
  String get line {
    final types = <String>[];
    for (final t in tickets) {
      final type = t.ticketTypeName?.trim() ?? '';
      if (type.isNotEmpty && !types.contains(type)) types.add(type);
    }
    final count = tickets.length;
    final extra = count == 1
        ? null
        : here > 0 && !allHere
        ? '$here of $count here'
        : '$count tickets';
    return [if (types.isNotEmpty) types.join(', '), ?extra].join(' · ');
  }

  /// A guest's tickets in the order the server listed them, grouped by holder (username,
  /// then name; a ticket with neither stands alone).
  static List<GuestListEntry> group(List<CheckInTicket> tickets) {
    final byHolder = <String, List<CheckInTicket>>{};
    for (final t in tickets) {
      final user = t.holderUsername?.trim() ?? '';
      final name = t.holderName?.trim() ?? '';
      final key = user.isNotEmpty ? 'u:${user.toLowerCase()}' : (name.isNotEmpty ? 'n:$name' : 't:${t.id}');
      (byHolder[key] ??= []).add(t);
    }
    return [for (final list in byHolder.values) GuestListEntry(list)];
  }
}

/// Guest list (`HostGuestList`, hosts and co-hosts): one row per guest, searched on the server
/// by name, username or ticket number. "All N" / "Not here" / "Checked in" chips, the Mono
/// count, then rows with an 8 px dot (green when everyone is in), the name 15, the type and
/// ticket count 12, and the time they came in or a small Check in. Check in admits every
/// ticket a guest holds, or asks which when they hold several; it works offline like the scanner.
class HostGuestListPage extends StatefulWidget {
  const HostGuestListPage({super.key, required this.event, this.debugGuests});

  final StudioEvent event;

  @visibleForTesting
  final EventGuestList? debugGuests;

  static Future<void> open(BuildContext context, StudioEvent event) {
    return Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => HostGuestListPage(event: event)));
  }

  @override
  State<HostGuestListPage> createState() => _HostGuestListPageState();
}

class _HostGuestListPageState extends State<HostGuestListPage> {
  static const _limit = 500;

  final _search = TextEditingController();
  Timer? _debounce;
  EventGuestList? _list;
  bool _failed = false;
  String? _error;
  final _busy = <String>{};
  int _request = 0;
  GuestListFilter _filter = GuestListFilter.all;

  @override
  void initState() {
    super.initState();
    _list = widget.debugGuests;
    if (_list == null) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final list = await EventService.instance.guests(widget.event.id, q: _search.text, limit: _limit);
      if (!mounted || request != _request) return;
      setState(() {
        _list = list;
        _failed = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _error = e.statusCode == null ? null : e.message;
      });
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  void _onSearch(String _) {
    setState(() {});
    if (widget.debugGuests != null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  /// Check in: one ticket left goes straight in; several ask which have arrived.
  Future<void> _checkInGuest(GuestListEntry guest) async {
    var tickets = guest.waiting;
    if (tickets.isEmpty) return;
    if (tickets.length > 1) {
      final chosen = await showStudioSheet<List<CheckInTicket>>(
        context: context,
        builder: (_) => _WhoIsHereSheet(name: guest.name, tickets: tickets),
      );
      if (chosen == null || chosen.isEmpty || !mounted) return;
      tickets = chosen;
    }
    setState(() => _busy.addAll(tickets.map((t) => t.id)));
    CheckInResult? last;
    var admitted = 0;
    for (final ticket in tickets) {
      final (result, stop) = await _checkInTicket(ticket);
      if (result != null) {
        last = result;
        if (!result.isInvalid) admitted++;
      }
      if (stop || !mounted) break;
    }
    if (!mounted) return;
    setState(() => _busy.removeAll(tickets.map((t) => t.id)));
    if (last == null) return;
    final message = tickets.length == 1 || admitted == 0
        ? last.message
        : 'Checked in: ${guest.name}, $admitted ${admitted == 1 ? 'ticket' : 'tickets'}.';
    showStudioToast(context, message, icon: null);
  }

  /// Checks one ticket in on the server, or in the downloaded list when there is no
  /// connection, and puts the answer into the list. `stop` is true when the server refused.
  Future<(CheckInResult?, bool)> _checkInTicket(CheckInTicket ticket) async {
    CheckInResult? result;
    try {
      result = await EventService.instance.checkIn(widget.event.id, ticket.id);
      final scanned = result.ticket;
      if (scanned != null && !result.isInvalid) await OfflineCheckIn.instance.noteCheckedIn(widget.event.id, scanned);
    } on ApiException catch (e) {
      if (e.statusCode == null) {
        result = await OfflineCheckIn.instance.scan(widget.event.id, ticket.id);
      } else {
        if (mounted) showStudioToast(context, e.message, icon: null);
        return (null, true);
      }
    } catch (_) {
      result = await OfflineCheckIn.instance.scan(widget.event.id, ticket.id);
    }
    if (!mounted) return (result, true);
    final list = _list;
    if (list != null) {
      final updated =
          result.ticket ??
          (result.isInvalid ? null : ticket.copyWith(status: 'checked_in', checkedInAt: DateTime.now()));
      setState(() {
        _list = EventGuestList(
          guests: [for (final g in list.guests) g.id == ticket.id && updated != null ? updated : g],
          checkedIn: result!.checkedIn ?? (result.isCheckedIn ? list.checkedIn + 1 : list.checkedIn),
          total: result.total ?? list.total,
          ageLimit: list.ageLimit,
        );
      });
    }
    return (result, false);
  }

  static String? _age(String? age) => switch (age) {
    '18' => '18+ event: check ID at the door.',
    '21' => '21+ event: check ID at the door.',
    _ => null,
  };

  bool _matches(GuestListEntry g, String q) {
    // The server searches; tests (and the moment between typing and its answer) filter here.
    if (widget.debugGuests == null || q.isEmpty) return true;
    return g.tickets.any(
      (t) =>
          t.displayName.toLowerCase().contains(q) ||
          (t.holderUsername?.toLowerCase().contains(q) ?? false) ||
          (t.number?.toLowerCase().contains(q) ?? false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final list = _list;
    final q = _search.text.trim().toLowerCase();
    final age = _age(list?.ageLimit ?? widget.event.ageLimit);
    Widget body;
    if (list == null) {
      body = Center(
        child: _failed
            ? StudioEmptyState(
                title: "The guest list didn't load",
                message: _error,
                actionLabel: 'Try again',
                onAction: _load,
              )
            : SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: c.textSecondary)),
      );
    } else if (list.guests.isEmpty && q.isEmpty) {
      body = const Center(
        child: StudioEmptyState(title: 'No one yet', message: 'People with tickets show up here.'),
      );
    } else {
      final guests = GuestListEntry.group(list.guests).where((g) => _matches(g, q)).toList();
      final shown = [
        for (final g in guests)
          if (switch (_filter) {
            GuestListFilter.all => true,
            GuestListFilter.notHere => !g.allHere,
            GuestListFilter.checkedIn => g.here > 0,
          })
            g,
      ];
      body = ListView(
        padding: const EdgeInsets.fromLTRB(StudioSpace.marginPage, 6, StudioSpace.marginPage, 40),
        children: [
          PostPickerSearchField(controller: _search, hintText: 'Search by name', height: 44, onChanged: _onSearch),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (filter, label) in [
                  (GuestListFilter.all, 'All ${list.total}'),
                  (GuestListFilter.notHere, 'Not here'),
                  (GuestListFilter.checkedIn, 'Checked in'),
                ]) ...[
                  StudioChip(
                    key: ValueKey('guest-filter-${filter.name}'),
                    label: label,
                    selected: _filter == filter,
                    onTap: () => setState(() => _filter = filter),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '${list.checkedIn} OF ${list.total} CHECKED IN',
            style: StudioType.mono(12, color: c.textSecondary),
          ),
          if (age != null) ...[const SizedBox(height: 2), Text(age, style: StudioType.label13(color: c.textSecondary))],
          const SizedBox(height: 4),
          for (final g in shown)
            _GuestRow(
              guest: g,
              busy: g.tickets.any((t) => _busy.contains(t.id)),
              onCheckIn: () => _checkInGuest(g),
              onOpen: g.username?.isNotEmpty == true ? () => openUserProfile(context, g.username) : null,
            ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(
                q.isNotEmpty
                    ? 'No guests match "${_search.text.trim()}".'
                    : _filter == GuestListFilter.checkedIn
                    ? 'No one is checked in yet.'
                    : 'Everyone is here.',
                textAlign: TextAlign.center,
                style: StudioType.body14(color: c.textSecondary),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      backgroundColor: c.background,
      appBar: StudioTopBar(context: context, title: 'Guest list'),
      body: body,
    );
  }
}

class _GuestRow extends StatelessWidget {
  const _GuestRow({required this.guest, required this.busy, required this.onCheckIn, required this.onOpen});

  final GuestListEntry guest;
  final bool busy;
  final VoidCallback onCheckIn;
  final VoidCallback? onOpen;

  static String _time(DateTime d) {
    final local = d.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return '$hour:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final waiting = guest.waiting;
    final lastIn = guest.lastIn;
    return Container(
      key: ValueKey('guest-${guest.first.id}'),
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Semantics(
            label: guest.allHere ? 'Checked in' : 'Not here',
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: guest.allHere ? c.available : null,
                border: guest.allHere ? null : Border.all(color: c.lineStrong, width: 1.5),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Semantics(
              button: onOpen != null,
              child: GestureDetector(
                onTap: onOpen,
                behavior: HitTestBehavior.opaque,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      guest.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StudioType.sans(15, color: c.textPrimary),
                    ),
                    if (guest.line.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(guest.line, style: StudioType.caption12(color: c.textSecondary)),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (waiting.isEmpty)
            Text(lastIn == null ? 'Checked in' : _time(lastIn), style: StudioType.mono(12, color: c.textSecondary))
          else
            StudioButton(
              key: ValueKey('check-in-${waiting.first.id}'),
              label: 'Check in',
              variant: StudioButtonVariant.small,
              filled: true,
              semanticLabel: 'Check in ${guest.name}',
              onPressed: busy ? null : onCheckIn,
            ),
        ],
      ),
    );
  }
}

/// Several tickets still out: which of them are here (all ticked to start).
class _WhoIsHereSheet extends StatefulWidget {
  const _WhoIsHereSheet({required this.name, required this.tickets});

  final String name;
  final List<CheckInTicket> tickets;

  @override
  State<_WhoIsHereSheet> createState() => _WhoIsHereSheetState();
}

class _WhoIsHereSheetState extends State<_WhoIsHereSheet> {
  late final Set<String> _chosen = {for (final t in widget.tickets) t.id};

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final count = _chosen.length;
    return StudioSheet(
      horizontalPadding: StudioSpace.marginForm,
      gap: 10,
      scrollable: true,
      children: [
        Text('Who is here?', style: StudioType.title22(color: c.textPrimary)),
        Text(
          '${widget.name} has ${widget.tickets.length} tickets left. Check in the ones that came.',
          style: StudioType.body14(color: c.textSecondary),
        ),
        for (final (i, t) in widget.tickets.indexed)
          StudioCheckbox(
            key: ValueKey('who-${t.id}'),
            value: _chosen.contains(t.id),
            label: [t.ticketTypeName?.trim().isNotEmpty == true ? t.ticketTypeName! : 'Ticket ${i + 1}', ?t.number].join(' · '),
            onChanged: (on) => setState(() => on ? _chosen.add(t.id) : _chosen.remove(t.id)),
          ),
        const SizedBox(height: 6),
        StudioButton(
          label: count == 0 ? 'Check in' : 'Check in $count',
          onPressed: count == 0
              ? null
              : () => Navigator.of(context).pop([for (final t in widget.tickets) if (_chosen.contains(t.id)) t]),
        ),
      ],
    );
  }
}

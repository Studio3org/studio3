import 'package:flutter_stripe/flutter_stripe.dart' show PlatformPayShippingContact;

import '../models/address.dart';
import '../models/collect_shipping_address.dart';

/// "TX", "tx", "Texas" or "texas" → "TX"; null for anything that isn't a US state.
String? usStateCode(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  final upper = value.toUpperCase();
  if (kUsStateNames.containsKey(upper)) return upper;
  for (final entry in kUsStateNames.entries) {
    if (entry.value.toLowerCase() == value.toLowerCase()) return entry.key;
  }
  return null;
}

/// The address Apple Pay or Google Pay handed over once the buyer paid, ready to save
/// (`POST /api/user/me/addresses`). The street's first line is line 1 and the rest line 2; the
/// phone keeps its digits (and a leading +). A missing name falls back on [fallbackName] (the
/// account's), split at the first space.
Address walletContactAddress(PlatformPayShippingContact contact, {String? fallbackName}) {
  final postal = contact.postalAddress;
  final street = (postal.street ?? '')
      .split(RegExp(r'[\r\n]+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  var first = contact.name.givenName?.trim() ?? '';
  var last = contact.name.familyName?.trim() ?? '';
  if (first.isEmpty && last.isEmpty && fallbackName != null) {
    final parts = fallbackName.trim().split(RegExp(r'\s+'));
    first = parts.first;
    last = parts.length > 1 ? parts.sublist(1).join(' ') : '';
  }
  final rawPhone = contact.phoneNumber?.trim() ?? '';
  final phone = (rawPhone.startsWith('+') ? '+' : '') + rawPhone.replaceAll(RegExp(r'\D'), '');
  return Address(
    id: '',
    firstName: first,
    lastName: last,
    phone: phone,
    line1: street.isEmpty ? '' : street.first,
    line2: street.length > 1 ? street.sublist(1).join(', ') : null,
    city: postal.city?.trim() ?? '',
    state: usStateCode(postal.state) ?? (postal.state?.trim() ?? ''),
    zip: postal.postalCode?.trim() ?? '',
    country: (postal.isoCountryCode ?? 'US').trim().toUpperCase(),
  );
}

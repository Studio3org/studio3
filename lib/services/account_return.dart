import 'package:flutter/foundation.dart';

import '../models/piece_summary.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Leaving and coming back (Account deactivation and deletion plan, 18 Dec 2026).
///
/// * Deactivate hides the account until the next login; logging in restores it.
/// * Delete hides it now and deletes it for good after 30 days. Logging in before then does
///   not sign in: the server answers with [AccountPendingDeletion], and the Keep account
///   screen restores it.
/// * A seller who comes back is asked "Keep selling?" and whether to put the pieces that were
///   for sale back on sale ([SellerReturn]).

/// Login refused because the account is waiting to be deleted.
class AccountPendingDeletion implements Exception {
  const AccountPendingDeletion({required this.message, required this.restoreToken, this.deletionDate});

  final String message;
  final String restoreToken;
  final DateTime? deletionDate;

  /// The 403 the server answers a login with, or null for any other error.
  static AccountPendingDeletion? from(ApiException e) {
    final data = e.data;
    final token = data?['restoreToken'];
    if (e.statusCode != 403 || token is! String || token.isEmpty) return null;
    return AccountPendingDeletion(
      message: e.message,
      restoreToken: token,
      deletionDate: DateTime.tryParse(data?['deletionScheduledFor'] as String? ?? '')?.toLocal(),
    );
  }

  @override
  String toString() => message;
}

/// What a returning seller left on sale: fixed-price pieces that can go back on sale, and
/// auctions, which can't (their end time passed).
class SellerReturn {
  const SellerReturn({this.pieces = 0, this.auctions = 0});

  final int pieces;
  final int auctions;

  static SellerReturn? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return SellerReturn(
      pieces: (json['pieces'] as num?)?.toInt() ?? 0,
      auctions: (json['auctions'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Why someone is leaving (optional; the server's codes).
const leaveReasons = <String, String>{
  'not_using': 'Not using it',
  'privacy': 'Privacy',
  'too_many_notifications': 'Too many notifications',
  'other': 'Other',
};

class AccountReturn {
  AccountReturn._();
  static final AccountReturn instance = AccountReturn._();

  ApiClient get _api => ApiClient.instance;

  /// Set by the last sign-in: "deactivated" or "deletion_scheduled" when it brought the
  /// account back. Read (once) by the home screen for "Welcome back".
  String? restoredFrom;

  /// Set by the last sign-in while "Keep selling?" is still to be asked.
  SellerReturn? sellerReturn;

  /// From a sign-in response's `data`.
  void noteSignIn(Map<String, dynamic> data) {
    final restored = data['accountRestored'];
    restoredFrom = restored is String && restored.isNotEmpty ? restored : null;
    final user = data['user'];
    sellerReturn = user is Map<String, dynamic> ? SellerReturn.fromJson(user['sellerReturn']) : null;
  }

  /// Hands over (and forgets) what the home screen should say after a sign-in.
  ({String? restoredFrom, SellerReturn? sellerReturn}) take() {
    final out = (restoredFrom: restoredFrom, sellerReturn: sellerReturn);
    restoredFrom = null;
    sellerReturn = null;
    return out;
  }

  @visibleForTesting
  void reset() {
    restoredFrom = null;
    sellerReturn = null;
  }

  /// `POST /api/user/me/deactivate` or `/delete`. Throws [ApiException] (a wrong password,
  /// something in progress, once a week).
  Future<void> leave({required bool delete, required String password, String? reason}) async {
    await _api.post(
      delete ? '/api/user/me/delete' : '/api/user/me/deactivate',
      body: {'password': password, 'reason': ?reason},
      auth: true,
    );
  }

  /// The fixed-price pieces that were for sale when they left.
  Future<List<PieceSummary>> sellerReturnPieces() async {
    final json = await _api.get('/api/user/me/seller-return', auth: true);
    final data = _api.extractData(json);
    final pieces = data is Map<String, dynamic> ? data['pieces'] : null;
    return pieces is List
        ? pieces.whereType<Map<String, dynamic>>().map(PieceSummary.fromJson).toList()
        : const <PieceSummary>[];
  }

  /// "Keep selling?" and "Put your pieces back on sale?". Returns how many went back on sale.
  Future<int> answerSellerReturn({required bool keepSelling, bool relist = false}) async {
    final json = await _api.post(
      '/api/user/me/seller-return',
      body: {'keepSelling': keepSelling, 'relist': relist},
      auth: true,
    );
    final data = _api.extractData(json);
    return data is Map<String, dynamic> ? (data['relisted'] as num?)?.toInt() ?? 0 : 0;
  }
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "18 January 2027".
String accountDate(DateTime at) => '${at.day} ${_months[at.month - 1]} ${at.year}';

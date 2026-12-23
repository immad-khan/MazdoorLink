# MazdoorLink Application Code Snippets

This document contains source code excerpts for the 29 functional requirements modeled in Chapter 4 of the MazdoorLink FYP report, **regenerated against the current codebase** (inspection-visit workflow + hybrid Groq/local voice navigation). Excerpts are verbatim from the cited files but trimmed for length; elisions are marked with `// …`. Source links are relative repository paths.

Key differences from the pre-pivot design this document originally described: new bookings are **inspection visits only** (fixed Rs. 500 fee, Cash or Safepay, `visit_requests` collection, workers filtered by trade/approval/online status within 10 km — no skill catalogs, no repair-job offers, no 25 km radius). Legacy repair `jobs` remain readable/completable but new job creation is denied by Firestore rules.

---

## 4.3.1 Snippet 1: Customer Sign Up and Login

**Description:** The customer creates an account with email and password (the chosen OTP method is recorded on the profile together with location), then signs in. Status: Implemented (FR-C01).

**Source File:** [`lib/screens/auth_screen.dart`](lib/screens/auth_screen.dart)

```dart
final userCredential = await FirebaseAuth.instance
    .createUserWithEmailAndPassword(
      email: _emailController.text.trim(),
      password: _password.text,
    );

final userData = <String, dynamic>{
  'name': _fullNameController.text.trim(),
  'email': _emailController.text.trim(),
  'phone': _phone.text.trim(),
  'cnic': _cnicController.text.trim(),
  'role': 'customer',
  'roles': ['customer'],
  'otpVerifiedVia': _selectedOtpMethod,
  'createdAt': FieldValue.serverTimestamp(),
  // … latitude/longitude/city/area from LocationService …
};

await FirebaseFirestore.instance
    .collection('users')
    .doc(userCredential.user!.uid)
    .set(userData);
```

---

## 4.3.2 Snippet 2: Customer Selects Trade Category and Payment Method

**Description:** The customer chooses one of the two supported trades (plumber or electrician) and, when requesting a visit, pays the fixed Rs. 500 fee by Cash or Safepay. Status: Implemented (FR-C02, re-scoped from the earlier category/issue + Easypaisa/JazzCash design).

**Source Files:** [`lib/data/mock_data.dart`](lib/data/mock_data.dart), [`lib/screens/request_visit_screen.dart`](lib/screens/request_visit_screen.dart)

```dart
// The only trades the visit workflow supports (lib/data/mock_data.dart):
const List<ServiceCategory> categories = [
  ServiceCategory(key: 'electrician', en: 'Electrician', /* … */),
  ServiceCategory(key: 'plumber', en: 'Plumber', /* … */),
];
```

```dart
// Payment-method selection for the visit fee (request_visit_screen.dart):
ChoiceChip(
  selected: _paymentMethod == 'Cash',
  onSelected: (_) => setState(() => _paymentMethod = 'Cash'),
  label: Text(bilingual(context, 'Cash (Rs. 500)', 'نقد (500 روپے)')),
),
// …
ChoiceChip(
  selected: _paymentMethod == 'Safepay',
  onSelected: (_) => setState(() => _paymentMethod = 'Safepay'),
  label: Text(bilingual(context, 'Safepay (Rs. 500)', 'سیف پے (500 روپے)')),
),
```

---

## 4.3.3 Snippet 3: Worker Discovery Filtering

**Description:** Approved workers who are online and accepting visits are listed for the selected trade; when the customer location is known, workers beyond the 10 km radius are excluded and distances are shown. Status: Implemented (FR-C03, re-scoped — filtering is by trade/approval/online/accepting/distance, not skills, ratings, or price).

**Source Files:** [`lib/services/workers_service.dart`](lib/services/workers_service.dart), [`lib/data/mock_data.dart`](lib/data/mock_data.dart)

```dart
Stream<List<WorkerModel>> streamApprovedWorkers({
  String? categoryKey,
  bool onlineOnly = true,
  double? customerLatitude,
  double? customerLongitude,
  double maxDistanceKm = kMaxWorkerDistanceKm, // 10.0 km
}) {
  // …
  return FirebaseFirestore.instance
      .collection('users')
      .where(Filter.or(
        Filter('workerStatus', isEqualTo: 'approved'),
        Filter('status', isEqualTo: 'approved'),
      ))
      .snapshots()
      .map((snapshot) => directoryWorkers(/* … */));
}
```

```dart
// directoryWorkers() in lib/data/mock_data.dart (core checks):
if (!worker.isApproved || worker.id == viewerId) continue;
if (normalizedCategory != null &&
    normalizedCategory.isNotEmpty &&
    worker.categoryKey != normalizedCategory) {
  continue;
}
if (onlineOnly && (!worker.isOnline || !worker.acceptsVisits)) continue;
// …
final dist = calculateDistanceKm(
  customerLatitude, customerLongitude, wLat, wLng,
);
if (dist > maxDistanceKm) continue;
```

---

## 4.3.4 Snippet 4: Customer Requests an Inspection Visit

**Description:** The customer reviews a worker profile and submits a visit request (address, preferred date/time, optional note/photos, Cash or Safepay) addressed to that one worker. The record is created transactionally in `visit_requests` with status `requested` and the fixed Rs. 500 fee. Status: Implemented (FR-C04, re-scoped from the former repair-job offer).

**Source File:** [`lib/services/visit_repository.dart`](lib/services/visit_repository.dart)

```dart
Future<void> requestVisit({
  required String workerId,
  required VisitDraft draft,
}) async {
  final customerId = FirebaseAuth.instance.currentUser?.uid;
  if (customerId == null) throw const VisitException(VisitFailure.signIn);
  // …
  await _db.runTransaction((transaction) async {
    final customer = (await transaction.get(users.doc(customerId))).data();
    final worker = (await transaction.get(users.doc(workerId))).data();
    if (customer == null || isBlockedAccount(customer)) {
      throw const VisitException(VisitFailure.signIn);
    }
    if (worker == null || !canReceiveVisits(worker)) {
      throw const VisitException(VisitFailure.workerUnavailable);
    }
    // …
    transaction.set(visitRef, {
      'customerId': customerId,
      'workerId': workerId,
      'status': VisitStatus.requested.name,
      'address': draft.address,
      'preferredAt': Timestamp.fromDate(draft.preferredAt),
      'note': draft.note,
      'visitFee': kVisitFeePkr, // fixed Rs. 500
      'paymentMethod': draft.paymentMethod, // 'Cash' | 'Safepay'
      'paymentStatus': 'pending',
      // … coordinates, photos, timestamps …
    });
  });
}
```

---

## 4.3.5 Snippet 5: Chat between Customer and Worker

**Description:** The customer and worker exchange real-time messages; each message is auto-translated for the other participant (English↔Urdu) and unread counts are tracked. Status: Implemented (FR-C05, FR-W16).

**Source File:** [`lib/services/workers_service.dart`](lib/services/workers_service.dart)

```dart
Future<void> sendMessage(String conversationId, String text) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;
  final sourceLang = detectLanguage(text);
  final otherLang = sourceLang == 'en' ? 'ur' : 'en';
  final translated = await TranslationService().translate(
    text: text,
    sourceLang: sourceLang,
    targetLang: otherLang,
  );
  final textEn = sourceLang == 'en' ? text : translated;
  final textUr = sourceLang == 'ur' ? text : translated;
  final convRef = FirebaseFirestore.instance
      .collection('conversations').doc(conversationId);
  // … transaction writes the message (text/textEn/textUr, readBy) and
  // updates lastMessage*, lastTimestamp and unreadCounts …
}
```

---

## 4.3.6 Snippet 6: Customer Views Booking History (Legacy Repairs)

**Description:** Past and ongoing bookings are shown from live Firestore streams, split into Ongoing/Scheduled/Completed/Cancelled tabs. New visits appear under **Visits** (`visit_requests`); this history screen serves the legacy repair `jobs`. Status: Implemented (FR-C18).

**Source File:** [`lib/screens/booking_history_screen.dart`](lib/screens/booking_history_screen.dart)

```dart
Stream<QuerySnapshot> _buildStream() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return const Stream.empty();
  final role = AppScope.of(context).role;
  final uidField = role == UserRole.worker ? 'workerId' : 'customerId';
  return FirebaseFirestore.instance
      .collection('jobs')
      .where(uidField, isEqualTo: user.uid)
      .snapshots();
}
```

---

## 4.3.7 Snippet 7: Real-Time Tracking (Legacy Repair Jobs)

**Description:** For accepted legacy repair jobs, both participants follow live status changes (arrival pending/working/completed/payment states, cancellation) and the customer's location on the tracking screen. Status: Implemented (FR-C10).

**Source File:** [`lib/screens/worker_tracking_screen.dart`](lib/screens/worker_tracking_screen.dart)

```dart
void _listenToJob() {
  _jobSub = streamJobById(widget.jobId).listen((snapshot) async {
    if (!mounted) return;
    final data = snapshot.data() as Map<String, dynamic>?;
    if (data == null) return;
    // … resolve customer phone, status → step mapping, markers …
    setState(() {
      final jobStatus = data['status']?.toString() ?? 'accepted';
      if (jobStatus == 'cancelled' || jobStatus == 'canceled') {
        _status = 8;
        _cancelReason = data['cancelReason']?.toString() ?? '';
        // …
      } else if (jobStatus == 'arrival_pending') {
        _status = 4;
      } else if (jobStatus == 'working') {
        _status = 1;
      } else if (jobStatus == 'worker_completed' || jobStatus == 'completed') {
        _status = 3;
      }
      // …
    });
  });
}
```

---

## 4.3.8 Snippet 8: Customer Cancels a Job

**Description:** Before the worker arrives, the customer cancels with a categorized reason (worker issue, schedule change, price/payment, personal, other) that is recorded on the job. Status: Implemented (FR-C08 legacy equivalent; visits are cancelled/declined via visit status transitions).

**Source File:** [`lib/screens/cancel_job_screen.dart`](lib/screens/cancel_job_screen.dart)

```dart
static const Map<String, String> _categories = {
  'worker_issue':     'Worker Issue',
  'schedule_change':  'Schedule Change',
  'price_issue':      'Price / Payment Issue',
  'personal_reason':  'Personal Reason',
  'other':            'Other',
};
// … _categoriesUr mirror, and _reasons: per-category specific reasons …
```

---

## 4.3.9 Snippet 9: Customer Complaint and Admin Review

**Description:** The customer files a complaint (optionally against a specific past booking, with a claimed amount) into the `complaints` collection; administrators review and resolve complaints in the admin panel. Status: Implemented (FR-C17, FR-A04/FR-A12).

**Source File:** [`lib/screens/customer_support_screen.dart`](lib/screens/customer_support_screen.dart)

```dart
await FirebaseFirestore.instance.collection('complaints').add({
  'jobId': jobId,
  'jobTitle': jobTitle,
  'customerId': user.uid,
  'customerName': customerName,
  'customerEmail': user.email ?? '',
  'workerId': workerId,
  'workerName': workerName,
  'type': isGeneral ? 'General Support' : 'Service Complaint',
  'issue': issue,
  'amount': claimAmount,
  'claimAmount': claimAmount,
  'priority': claimAmount > 0 ? 'High' : 'Medium',
  'status': 'pending',
  'resolved': false,
  'createdAt': FieldValue.serverTimestamp(),
  // …
});
```

---

## 4.3.10 Snippet 10: Worker Sign Up, Verification Documents, and Approval (Pending State)

**Description:** The worker registers with CNIC front/back images, profile picture, certificates/police clearance and a payment receipt for the Rs. 500 worker application fee; the account starts as `pending` until an administrator approves it. Status: Implemented (FR-W01, FR-W02 re-scoped).

**Source File:** [`lib/screens/worker_verification_screen.dart`](lib/screens/worker_verification_screen.dart)

```dart
Future<void> _submitVerification() async {
  final cnic = _cnicController.text.trim();
  setState(() {
    _cnicError = !RegExp(r'^\d{13}$').hasMatch(cnic)
        ? bilingual(context, 'Enter a valid 13-digit CNIC', '…')
        : null;
  });
  if (_cnicError != null) { /* … toast + return … */ }
  if (!_hasImage('idFront')) { /* … */ }
  if (!_hasImage('idBack')) { /* … */ }
  if (!_hasImage('profilePic')) { /* … */ }
  if (!_hasImage('paymentReceipt')) { /* … */ }
  // … uploads, then writes the verification fields with status pending …
}
```

---

## 4.3.11 Snippet 11: Worker Toggles Online/Offline Presence

**Description:** Going online publishes `isOnline`, `lastSeenAt`, and the worker's current location, then sends 30-second heartbeats; leaving the app marks the worker offline. Status: Implemented (FR-W06, FR-W12).

**Source File:** [`lib/services/workers_service.dart`](lib/services/workers_service.dart)

```dart
Future<void> setOnline(bool value) async {
  isOnline = value;
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;
  try {
    final loc = LocationService.instance.currentLocation;
    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
      'isOnline': value,
      'lastSeenAt': FieldValue.serverTimestamp(),
      if (value) ...{
        'latitude': loc.latitude,
        'longitude': loc.longitude,
        'city': loc.city,
        'area': loc.area,
        'locationAddress': loc.fullAddress,
      },
    });
    await setPresence(online: value);
  } catch (_) {}

  if (value) {
    startHeartbeat(); // Timer.periodic(30s): refreshes lastSeenAt/presence
  } else {
    stopHeartbeat();
  }
}
```

---

## 4.3.12 Snippet 12: Worker Trade and Visit Availability

**Description:** The former per-skill/per-rate service setup was replaced by the visit model: a worker has one trade category (chosen at registration) and can pause/resume receiving new visit requests without affecting existing ones (`acceptsVisits`, defaulting to true). Status: Implemented (re-scoped; per-skill pricing removed).

**Source File:** [`lib/widgets/worker_visit_panel.dart`](lib/widgets/worker_visit_panel.dart)

```dart
Future<void> _setAvailable(bool acceptsVisits) async {
  final user = _user;
  if (_saving || user == null) return;
  setState(() => _saving = true);
  try {
    await user.update({'acceptsVisits': acceptsVisits});
  } catch (_) {
    // … localized "Could not update visit availability." …
  } finally {
    if (mounted) setState(() => _saving = false);
  }
}
```

---

## 4.3.13 Snippet 13: Worker Receives Visit Requests

**Description:** The worker's visit list streams their `visit_requests` in real time (legacy job offers use the analogous `streamWorkerJobs`). Status: Implemented (FR-W08, re-scoped to visits).

**Source File:** [`lib/services/visit_repository.dart`](lib/services/visit_repository.dart)

```dart
Stream<List<VisitRequest>> watchMyVisits({required bool asWorker}) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return Stream.value(const []);
  return _visits
      .where(asWorker ? 'workerId' : 'customerId', isEqualTo: uid)
      .snapshots()
      .map((snapshot) {
        // … map docs to VisitRequest (status, preferredAt, fee, payment…) …
        list.sort((a, b) => b.preferredAt.compareTo(a.preferredAt));
        return list;
      });
}
```

---

## 4.3.14 Snippet 14: Worker Accepts or Declines a Visit Request

**Description:** Status changes are validated transactionally: only the customer/worker may move a visit to an allowed next status, acceptance must occur inside the response window for a future preferred time, and completion records payment and deducts the 2% platform commission. Status: Implemented (FR-W09, re-scoped to visits).

**Source File:** [`lib/services/visit_repository.dart`](lib/services/visit_repository.dart)

```dart
Future<void> changeStatus(VisitRequest visit, VisitStatus next) async {
  // …
  await _db.runTransaction((transaction) async {
    final data = (await transaction.get(ref)).data();
    final asWorker = data?['workerId'] == uid;
    final asCustomer = data?['customerId'] == uid;
    if ((!asWorker && !asCustomer) ||
        data?['status'] != visit.status.name ||
        !visit.status.nextStatuses(asWorker: asWorker).contains(next)) {
      throw const VisitException(VisitFailure.statusChanged);
    }
    if (next == VisitStatus.accepted) {
      // … enforce workerResponseWindow + preferredAt in the future …
    }
    // …
    if (next == VisitStatus.completed) {
      updates['completedAt'] = FieldValue.serverTimestamp();
      if (data?['paymentStatus'] != 'paid') {
        updates['paymentStatus'] = 'paid';
        updates['paidAt'] = FieldValue.serverTimestamp();
      }
    }
    transaction.update(ref, updates);
  });

  if (next == VisitStatus.completed) {
    await deductVisitCommission(
      visitId: visit.id,
      amount: visitFee,
      paymentMethod: paymentMethod,
    );
  }
}
```

---

## 4.3.15 Snippet 15: Worker Views Earnings and Tops Up Balance

**Description:** The worker's earnings dashboard shows visit/job earnings and a wallet (`topupBalance`) that can be topped up by Safepay (card) or Cash; the platform deducts a fixed 2% commission from completed amounts. Status: Implemented (FR-W17, FR-W09 re-scoped).

**Source Files:** [`lib/screens/earnings_dashboard_screen.dart`](lib/screens/earnings_dashboard_screen.dart), [`lib/services/workers_service.dart`](lib/services/workers_service.dart)

```dart
// Safepay top-up completion (earnings_dashboard_screen.dart):
await FirebaseFirestore.instance
    .collection('users').doc(user.uid)
    .set({'topupBalance': FieldValue.increment(amount)}, SetOptions(merge: true));

await FirebaseFirestore.instance.collection('topup_transactions').add({
  'workerId': user.uid,
  'amount': amount.toDouble(),
  'method': 'Safepay',
  'status': 'Completed',
  'timestamp': FieldValue.serverTimestamp(),
});
```

```dart
// Platform commission (workers_service.dart):
const commissionRate = 0.02; // 2% fixed platform fee
final commissionAmount =
    double.parse((totalPaid * commissionRate).toStringAsFixed(2));
```

---

## 4.3.16 Snippet 16: Worker Voice Navigation (Accessibility)

**Description:** The worker navigates hands-free with spoken Urdu/English commands: platform speech recognition produces partial/final transcripts that are parsed and executed. Status: Implemented (FR-W05).

**Source File:** [`lib/screens/voice_navigation_screen.dart`](lib/screens/voice_navigation_screen.dart)

```dart
final localeId = await _voiceService.preferredLocaleId(
  _speechLanguageCode ?? 'en',
);
await _voiceService.startListening(
  locale: localeId,
  onResult: (text) {
    if (mounted) setState(() => _recognizedCommand = text);
  },
  onDone: () {
    if (!mounted || _restartingForLanguage) return;
    final phrase = _recognizedCommand.trim();
    setState(() => _listening = false);
    if (phrase.isEmpty) {
      setState(() {
        _error = _voiceService.noSpeechHelp(_speechLanguageCode ?? 'en');
      });
    } else {
      _processCommand(phrase);
    }
  },
);
```

---

## 4.3.17 Snippet 17: Customer and Worker Change App Language

**Description:** The user selects English or Urdu and the chosen locale is applied (and persisted). Status: Implemented (FR-G03).

**Source File:** [`lib/screens/language_selection.dart`](lib/screens/language_selection.dart)

```dart
class LanguageSelection extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).t('language_selection'))),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            ListTile(
              title: Text(AppLocalizations.of(context).t('language_urdu')),
              onTap: () => Navigator.pop(context, Locale('ur')),
            ),
            ListTile(
              title: Text(AppLocalizations.of(context).t('language_english')),
              onTap: () => Navigator.pop(context, Locale('en')),
            ),
          ],
        ),
      ),
    );
  }
}
```

---

## 4.3.18 Snippet 18: Admin Worker Approval Workflow

**Description:** The administrator reviews a pending worker's documents and approves them (status → `approved`, worker role granted, notification-preference aware) or rejects them with a reason; both outcomes email the worker. Status: Implemented (FR-A02, FR-A03).

**Source File:** [`lib/screens/admin_worker_registrations_tab.dart`](lib/screens/admin_worker_registrations_tab.dart)

```dart
// Rejection:
await FirebaseFirestore.instance.collection('users').doc(docId).update({
  'status': 'rejected',
  'workerStatus': 'rejected',
  'rejectReason': reason,
});
final emailSent = await SmtpService.sendWorkerRejectionEmail(
  email: workerEmail,
  workerName: workerName,
  reason: reason,
);
```

```dart
// Approval (head of _approveWorker): refreshes the user doc first, then…
final emailSent = await SmtpService.sendWorkerApprovalEmail(
  email: email,
  workerName: name,
);
// …status/workerStatus are set to 'approved' with the worker role granted…
```

---

## 4.3.19 Snippet 19: Admin Views Jobs/Visits and Applies a Penalty

**Description:** The administrator inspects jobs/visits and can enter a penalty amount (5% / 10% presets or a custom PKR value) for adjustment. Status: Partially Implemented (FR-A02 admin equivalent) — the penalty dialog and amount entry exist, but the Apply button currently only confirms via snackbar and does not persist a deduction.

**Source File:** [`lib/screens/admin_jobs_screen.dart`](lib/screens/admin_jobs_screen.dart)

```dart
OutlinedButton(
  onPressed: () => penaltyController.text =
      (price * 0.05).toStringAsFixed(0),
  child: const Text('5%'),
),
// … 10% preset and custom-amount TextField …
FilledButton(
  onPressed: () {
    Navigator.pop(ctx);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
          'Penalty of Rs. ${penaltyController.text} applied to $worker'),
    ));
  },
  child: const Text('Apply Penalty'),
),
```

---

## 4.3.20 Snippet 20: Admin Views Platform Stats

**Description:** The administrator views live platform statistics — total revenue, active/completed jobs, total users and new-user/category breakdowns — for a selected period. Status: Implemented (FR-A08).

**Source File:** [`lib/screens/admin_dashboard_sheets.dart`](lib/screens/admin_dashboard_sheets.dart)

```dart
_StatsCard(
  label: 'Total Revenue',
  value: _formatCurrency(totalRevenue),
  icon: Icons.paid_outlined,
  color: const Color(0xFF10B981),
),
const SizedBox(width: 12),
_StatsCard(
  label: 'Active Jobs',
  value: '$activeJobs',
  icon: Icons.work_outline,
  color: const Color(0xFF6366F1),
),
const SizedBox(height: 12),
_StatsCard(
  label: 'Completed Jobs',
  value: '$completedJobs',
  icon: Icons.check_circle_outline,
  color: const Color(0xFF0D9488),
),
```

---

## 4.3.21 Snippet 21: Admin Manages Damage Claims and Security Deposits

**Description:** The administrator can deduct compensation from a worker's security-deposit/top-up balance, recording the deduction (and a negative balance state if needed) in `security_deposits`. Status: Implemented (FR-A04–FR-A06).

**Source File:** [`lib/screens/admin_user_management_tab.dart`](lib/screens/admin_user_management_tab.dart)

```dart
final newBalance = currentBalance - amount;
if (depositSnap.docs.isNotEmpty) {
  final docId = depositSnap.docs.first.id;
  await FirebaseFirestore.instance
      .collection('security_deposits').doc(docId).update({
    'currentBalance': newBalance,
    'status': newBalance < 0 ? 'Negative' : 'Active',
    'lastDeductionAt': FieldValue.serverTimestamp(),
  });
} else {
  await FirebaseFirestore.instance.collection('security_deposits').add({
    'workerId': workerId,
    'workerName': workerName,
    'totalDeposited': 0.0,
    'currentBalance': newBalance,
    'status': newBalance < 0 ? 'Negative' : 'Active',
    'lastDeductionAt': FieldValue.serverTimestamp(),
    'method': 'Admin Deduction',
    // …
  });
}
```

---

## 4.3.22 Snippet 22: Customer Adds Favourite Worker

**Description:** The customer saves a preferred worker for quicker access in future searches. Status: Implemented (FR-C09).

**Source File:** [`lib/services/workers_service.dart`](lib/services/workers_service.dart)

```dart
Future<void> addFavouriteWorker(String workerId) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;
  await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
    'favouriteWorkerIds': FieldValue.arrayUnion([workerId]),
  });
}

Future<void> removeFavouriteWorker(String workerId) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;
  await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
    'favouriteWorkerIds': FieldValue.arrayRemove([workerId]),
  });
}

Stream<List<String>> streamFavouriteWorkerIds() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return const Stream.empty();
  return FirebaseFirestore.instance
      .collection('users').doc(user.uid).snapshots()
      .map((doc) {
        final ids = doc.data()?['favouriteWorkerIds'] as List<dynamic>?;
        return ids?.map((e) => e.toString()).toList() ?? [];
      });
}
```

---

## 4.3.23 Snippet 23: Customer Views Past and Active Bookings

**Description:** The bookings view switches between Ongoing, Scheduled, Completed, and Cancelled records from the live `jobs` stream (visits are listed separately under **Visits**). Status: Implemented (FR-C18).

**Source File:** [`lib/screens/booking_history_screen.dart`](lib/screens/booking_history_screen.dart)

```dart
ChoiceChip(
  label: Text(bilingual(context, 'Ongoing', 'جاری')),
  selected: _tab == 0,
  onSelected: (_) => setState(() => _tab = 0),
),
ChoiceChip(
  label: Text(bilingual(context, 'Scheduled', 'شیڈول')),
  selected: _tab == 1,
  onSelected: (_) => setState(() => _tab = 1),
),
ChoiceChip(
  label: Text(bilingual(context, 'Completed', 'مکمل')),
  selected: _tab == 2,
  onSelected: (_) => setState(() => _tab = 2),
),
ChoiceChip(
  label: Text(bilingual(context, 'Cancelled', 'منسوخ')),
  selected: _tab == 3,
  onSelected: (_) => setState(() => _tab = 3),
),
```

---

## 4.3.24 Snippet 24: Customer Rates Worker

**Description:** After a legacy repair job completes, the customer submits a 1–5 star rating and optional review. Status: Implemented (FR-C16).

**Source Files:** [`lib/screens/rating_review_screen.dart`](lib/screens/rating_review_screen.dart), [`lib/services/workers_service.dart`](lib/services/workers_service.dart)

```dart
await submitWorkerRating(
  workerId: workerId ?? '',
  jobId: jobId,
  rating: rating,
  reviewText:
      review.text.trim().isNotEmpty ? review.text.trim() : null,
);
```

```dart
Future<void> submitWorkerRating({
  required String workerId,
  required String jobId,
  required int rating,
  String? reviewText,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    throw StateError('User must be logged in to submit a rating');
  }
  if (rating < 1 || rating > 5) {
    throw ArgumentError('Rating must be between 1 and 5');
  }
  // … resolves the worker from the job, then persists rating + review …
}
```

---

## 4.3.25 Snippet 25: Customer Pays for a Visit

**Description:** The fixed Rs. 500 visit fee is paid either in cash or through Safepay checkout; payment is recorded on the visit (`paymentStatus: paid`, method, Safepay tracker). Status: Implemented (FR-C15, re-scoped from JazzCash/Easypaisa/card job payments).

**Source Files:** [`lib/services/visit_repository.dart`](lib/services/visit_repository.dart), [`lib/services/safepay_service.dart`](lib/services/safepay_service.dart)

```dart
Future<void> markVisitPaid({
  required String visitId,
  required String paymentMethod,
  String? safepayTracker,
}) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) throw const VisitException(VisitFailure.signIn);
  // … transaction: only the visit's customer, only for accepted/completed …
  transaction.update(ref, {
    'paymentStatus': 'paid',
    'paymentMethod': paymentMethod,
    'paidAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
    if (safepayTracker != null && safepayTracker.isNotEmpty)
      'safepayTracker': safepayTracker,
  });
}
```

```dart
// Safepay checkout session (safepay_service.dart):
Future<SafepaySession> createCheckoutSession({/* … */}) async {
  // … creates passport token + checkout session …
  final checkoutUrl =
      '$baseUrl/components?beacon=$trackerToken&tbt=$tbt&environment=$env&source=mobile';
  return SafepaySession(
    trackerToken: trackerToken,
    tbt: tbt,
    checkoutUrl: checkoutUrl,
  );
}
```

---

## 4.3.26 Snippet 26: Worker Tops Up Account Balance

**Description:** The worker adds funds to their wallet balance via Safepay (online card) or Cash; the balance is incremented and a `topup_transactions` record is written. This is the same top-up flow as Snippet 15, shown from the payment-completion side. Status: Implemented (FR-W09 equivalent).

**Source File:** [`lib/screens/earnings_dashboard_screen.dart`](lib/screens/earnings_dashboard_screen.dart)

```dart
await FirebaseFirestore.instance
    .collection('users').doc(user.uid)
    .set(
      {
        'topupBalance': FieldValue.increment(amount),
      },
      SetOptions(merge: true),
    );

await FirebaseFirestore.instance.collection('topup_transactions').add({
  'workerId': user.uid,
  'workerName': workerName,
  'amount': amount.toDouble(),
  'method': 'Safepay', // or 'Cash' in the cash top-up path
  'accountNumber': 'Online Card',
  'status': 'Completed',
  'timestamp': FieldValue.serverTimestamp(),
});
```

---

## 4.3.27 Snippet 27: Users Control App Functions Using Voice Commands

**Description:** Spoken commands from any role are interpreted and executed app-wide. Interpretation is hybrid: an allowlist-validated Groq LLM call when `GROQ_API_KEY` is configured, otherwise — and on any failure/timeout — the local rule-based parser. Sensitive text (passwords, CNIC, email/phone terms, `@`, or 10+ digits) is never sent to the model. Status: Implemented (FR-G01).

**Source File:** [`lib/services/voice_assistant_service.dart`](lib/services/voice_assistant_service.dart)

```dart
Future<Map<String, dynamic>> parseIntent(
  String userText, {
  UserRole? role,
}) async {
  final roleName = switch (role) {
    UserRole.customer => 'customer',
    UserRole.worker => 'worker',
    UserRole.admin => 'admin',
    _ => 'unknown',
  };
  final localIntent = VoiceIntentParser.parse(userText, role: roleName);
  final apiKey = _groqApiKey;
  final command = userText.trim();
  if (apiKey.isEmpty ||
      command.isEmpty ||
      command.length > 500 ||
      _containsPotentiallySensitiveInput(command)) {
    return localIntent;
  }

  try {
    final response = await http
        .post(
          Uri.parse(_groqEndpoint),
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'model': _groqModel,
            'max_completion_tokens': 160,
            'response_format': {'type': 'json_object'},
            'messages': [
              {'role': 'system', 'content': _groqIntentSystemPrompt},
              {
                'role': 'user',
                'content': jsonEncode({
                  'active_role': roleName,
                  'utterance': command,
                }),
              },
            ],
          }),
        )
        .timeout(_groqRequestTimeout); // 8 seconds, then local fallback
    // … non-2xx / undecodable / non-allowlisted output → localIntent …
  } catch (_) {
    debugPrint('Groq intent request failed; using local parser.');
    return localIntent;
  }
}
```

---

## 4.3.28 Snippet 28: Customers and Workers Upload Profile Pictures

**Description:** The user picks a profile/document image, validates it (≤ 5 MB), and uploads it via Cloudinary; the returned URL is stored on the user profile. Status: Implemented (FR-G02).

**Source File:** [`lib/screens/profile_management_screen.dart`](lib/screens/profile_management_screen.dart)

```dart
final fileBytes = await image.readAsBytes();
final sizeInMb = fileBytes.length / (1024 * 1024);
if (sizeInMb > 5) {
  _showSnack(
    'Image size must be less than 5MB (current: ${sizeInMb.toStringAsFixed(1)}MB)',
    isError: true,
  );
  return;
}
// …
Future<String?> _uploadSelected(String key, String existingUrl) async {
  final file = _selectedFiles[key];
  if (file == null) return existingUrl.isEmpty ? null : existingUrl;
  return CloudinaryService.uploadImage(file);
}
```

---

## 4.3.29 Snippet 29: Users Change App Language

**Description:** The user switches the interface between English and Urdu; the choice is persisted with SharedPreferences and applied app-wide (including RTL). Status: Implemented (FR-G03).

**Source File:** [`lib/app_state.dart`](lib/app_state.dart)

```dart
void setLocale(Locale value) {
  if (value.languageCode != 'en' && value.languageCode != 'ur') return;
  locale = value;
  notifyListeners();
  _persistLocale(value.languageCode);
}

void toggleLanguage() {
  locale = isUrdu ? const Locale('en') : const Locale('ur');
  notifyListeners();
  _persistLocale(locale.languageCode);
}
```

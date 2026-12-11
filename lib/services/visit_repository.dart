import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../data/mock_data.dart';
import '../data/visit_request.dart';
import 'workers_service.dart' show deductVisitCommission;

enum VisitFailure {
  signIn,
  workerUnavailable,
  invalidDetails,
  statusChanged,
  timePassed,
  responseWindowExpired,
}

class VisitException implements Exception {
  const VisitException(this.reason);

  final VisitFailure reason;
}

abstract interface class VisitRepository {
  Stream<List<VisitRequest>> watchMyVisits({required bool asWorker});

  Future<void> requestVisit({
    required String workerId,
    required VisitDraft draft,
  });

  Future<void> changeStatus(VisitRequest visit, VisitStatus next);

  Future<void> markVisitPaid({
    required String visitId,
    required String paymentMethod,
    String? safepayTracker,
  });
}

class FirestoreVisitRepository implements VisitRepository {
  const FirestoreVisitRepository();

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _visits =>
      _db.collection('visit_requests');

  static VisitStatus _parseStatus(dynamic value) {
    if (value == null) return VisitStatus.requested;
    final str = value.toString().trim().toLowerCase();
    for (final s in VisitStatus.values) {
      if (s.name.toLowerCase() == str) return s;
    }
    return VisitStatus.requested;
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }

  static DateTime? _parseOptionalDateTime(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  @override
  Stream<List<VisitRequest>> watchMyVisits({required bool asWorker}) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(const []);
    return _visits
        .where(asWorker ? 'workerId' : 'customerId', isEqualTo: uid)
        .snapshots()
        .map((snapshot) {
          final list = <VisitRequest>[];
          for (final doc in snapshot.docs) {
            try {
              final data = doc.data();
              list.add(VisitRequest(
                id: doc.id,
                customerId: data['customerId'] as String? ?? '',
                workerId: data['workerId'] as String? ?? '',
                customerName: data['customerName'] as String? ?? '',
                workerName: data['workerName'] as String? ?? '',
                categoryKey: data['categoryKey'] as String? ?? '',
                address: data['address'] as String? ?? '',
                preferredAt: _parseDateTime(data['preferredAt']),
                note: data['note'] as String? ?? '',
                status: _parseStatus(data['status']),
                latitude: (data['latitude'] as num?)?.toDouble(),
                longitude: (data['longitude'] as num?)?.toDouble(),
                imageUrl: data['imageUrl'] as String?,
                imageUrls: (data['imageUrls'] as List?)
                        ?.map((e) => e.toString())
                        .toList() ??
                    (data['imageUrl'] != null ? [data['imageUrl'].toString()] : []),
                visitFee: (data['visitFee'] as num?)?.toDouble() ?? kVisitFeePkr,
                paymentMethod: data['paymentMethod'] as String? ?? 'Cash',
                paymentStatus: data['paymentStatus'] as String? ?? 'pending',
                paidAt: _parseOptionalDateTime(data['paidAt']),
                completedAt: _parseOptionalDateTime(data['completedAt']),
                safepayTracker: data['safepayTracker'] as String?,
                createdAt: _parseOptionalDateTime(data['createdAt']),
              ));
            } catch (_) {}
          }
          // Sort descending by preferredAt in memory to avoid composite index dependencies
          list.sort((a, b) => b.preferredAt.compareTo(a.preferredAt));
          return list;
        });
  }

  @override
  Future<void> requestVisit({
    required String workerId,
    required VisitDraft draft,
  }) async {
    final customerId = FirebaseAuth.instance.currentUser?.uid;
    if (customerId == null) throw const VisitException(VisitFailure.signIn);
    if (workerId.isEmpty || workerId == customerId) {
      throw const VisitException(VisitFailure.workerUnavailable);
    }
    if (!draft.isValidAt(DateTime.now())) {
      throw const VisitException(VisitFailure.invalidDetails);
    }

    final users = _db.collection('users');
    final visitRef = _visits.doc();
    await _db.runTransaction((transaction) async {
      final customer = (await transaction.get(users.doc(customerId))).data();
      final worker = (await transaction.get(users.doc(workerId))).data();
      if (customer == null || isBlockedAccount(customer)) {
        throw const VisitException(VisitFailure.signIn);
      }
      if (worker == null || !canReceiveVisits(worker)) {
        throw const VisitException(VisitFailure.workerUnavailable);
      }

      final trade = serviceCategoryFor(worker['category']) ??
          serviceCategoryFor(worker['categoryKey']) ??
          serviceCategoryFor(worker['categoryNameEn']) ??
          serviceCategoryFor(worker['categoryNameUr']);
      final primaryImage = draft.imageUrl ?? (draft.imageUrls.isNotEmpty ? draft.imageUrls.first : null);
      transaction.set(visitRef, {
        'customerId': customerId,
        'customerName': customer['name'] as String? ?? '',
        'workerId': workerId,
        'workerName': worker['name'] as String? ?? '',
        if (trade != null) 'categoryKey': trade.key,
        'status': VisitStatus.requested.name,
        'address': draft.address,
        'preferredAt': Timestamp.fromDate(draft.preferredAt),
        'note': draft.note,
        'visitFee': kVisitFeePkr,
        'paymentMethod': draft.paymentMethod,
        'paymentStatus': 'pending',
        if (draft.latitude != null) 'latitude': draft.latitude,
        if (draft.longitude != null) 'longitude': draft.longitude,
        if (primaryImage != null) 'imageUrl': primaryImage,
        if (draft.imageUrls.isNotEmpty) 'imageUrls': draft.imageUrls,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> changeStatus(VisitRequest visit, VisitStatus next) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const VisitException(VisitFailure.signIn);

    final ref = _visits.doc(visit.id);
    String paymentMethod = visit.paymentMethod;
    double visitFee = visit.visitFee;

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
        final now = DateTime.now();
        final createdAt = data?['createdAt'];
        if (createdAt is! Timestamp ||
            !now.isBefore(
              createdAt.toDate().add(VisitRequest.workerResponseWindow),
            )) {
          throw const VisitException(VisitFailure.responseWindowExpired);
        }
        if (!(data!['preferredAt'] as Timestamp).toDate().isAfter(now)) {
          throw const VisitException(VisitFailure.timePassed);
        }
      }

      paymentMethod = data?['paymentMethod'] as String? ?? visit.paymentMethod;
      visitFee = (data?['visitFee'] as num?)?.toDouble() ?? kVisitFeePkr;

      final updates = <String, dynamic>{
        'status': next.name,
        'updatedAt': FieldValue.serverTimestamp(),
      };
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

  @override
  Future<void> markVisitPaid({
    required String visitId,
    required String paymentMethod,
    String? safepayTracker,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const VisitException(VisitFailure.signIn);

    final ref = _visits.doc(visitId);
    await _db.runTransaction((transaction) async {
      final data = (await transaction.get(ref)).data();
      if (data == null || data['customerId'] != uid) {
        throw const VisitException(VisitFailure.statusChanged);
      }
      final status = _parseStatus(data['status']);
      if (status != VisitStatus.accepted && status != VisitStatus.completed) {
        throw const VisitException(VisitFailure.statusChanged);
      }
      transaction.update(ref, {
        'paymentStatus': 'paid',
        'paymentMethod': paymentMethod,
        'paidAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        if (safepayTracker != null && safepayTracker.isNotEmpty)
          'safepayTracker': safepayTracker,
      });
    });
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/data/mock_data.dart';
import 'package:service_frontend/data/visit_request.dart';

void main() {
  final now = DateTime.utc(2026, 11, 23, 9);

  test(
    'a visit draft trims text, requires a future time, and enforces Rs. 500 fee & payment method',
    () {
      final draft = VisitDraft(
        address: '  23 Example Street  ',
        note: '  Leaking sink ',
        preferredAt: now.add(const Duration(hours: 1)),
      );
      expect(draft.address, '23 Example Street');
      expect(draft.note, 'Leaking sink');
      expect(draft.visitFee, kVisitFeePkr);
      expect(draft.visitFee, 500.0);
      expect(draft.paymentMethod, 'Cash');
      expect(draft.isValidAt(now), isTrue);
      expect(draft.isValidAt(draft.preferredAt), isFalse);
      expect(VisitDraft.validAddress('  '), isFalse);
      expect(
        VisitDraft.validTime(now.add(const Duration(days: 31)), now),
        isFalse,
      );
      expect(
        VisitDraft(
          address: draft.address,
          preferredAt: draft.preferredAt,
          note: List.filled(501, 'x').join(),
        ).isValidAt(now),
        isFalse,
      );
      expect(
        VisitDraft(
          address: draft.address,
          preferredAt: draft.preferredAt,
          visitFee: 0,
        ).isValidAt(now),
        isFalse,
      );
      expect(
        VisitDraft(
          address: draft.address,
          preferredAt: draft.preferredAt,
          paymentMethod: 'Crypto',
        ).isValidAt(now),
        isFalse,
      );
      expect(
        VisitDraft(
          address: draft.address,
          preferredAt: draft.preferredAt,
          paymentMethod: 'Safepay',
        ).isValidAt(now),
        isTrue,
      );
    },
  );

  test(
    'unanswered requests expire five minutes after creation, not appointment time',
    () {
      final request = VisitRequest(
        id: 'visit',
        customerName: 'Sara',
        workerName: 'Ali',
        address: '23 Example Street',
        preferredAt: now.add(const Duration(days: 1)),
        note: '',
        status: VisitStatus.requested,
        createdAt: now,
      );
      final deadline = now.add(const Duration(minutes: 5));

      expect(VisitRequest.workerResponseWindow, const Duration(minutes: 5));
      expect(request.responseDeadline, deadline);
      expect(
        request.isResponseExpiredAt(
          deadline.subtract(const Duration(microseconds: 1)),
        ),
        isFalse,
      );
      expect(request.isResponseExpiredAt(deadline), isTrue);
      expect(request.statusAt(deadline), VisitStatus.expired);
      expect(
        request.statusAt(now.add(const Duration(minutes: 4))),
        VisitStatus.requested,
      );

      final accepted = VisitRequest(
        id: 'accepted',
        customerName: 'Sara',
        workerName: 'Ali',
        address: '23 Example Street',
        preferredAt: now.add(const Duration(days: 1)),
        note: '',
        status: VisitStatus.accepted,
        createdAt: now.subtract(const Duration(hours: 1)),
      );
      expect(accepted.isResponseExpiredAt(now), isFalse);

      final legacyRequest = VisitRequest(
        id: 'legacy',
        customerName: 'Sara',
        workerName: 'Ali',
        address: '23 Example Street',
        preferredAt: now.add(const Duration(days: 1)),
        note: '',
        status: VisitStatus.requested,
      );
      expect(
        legacyRequest.isResponseExpiredAt(now.add(const Duration(days: 1))),
        isFalse,
      );
    },
  );

  test('only the worker can confirm, decline or complete a visit', () {
    expect(VisitStatus.requested.nextStatuses(asWorker: true), [
      VisitStatus.accepted,
      VisitStatus.declined,
    ]);
    expect(VisitStatus.requested.nextStatuses(asWorker: false), [
      VisitStatus.cancelled,
    ]);
    expect(VisitStatus.accepted.nextStatuses(asWorker: true), [
      VisitStatus.completed,
      VisitStatus.cancelled,
    ]);
    expect(VisitStatus.accepted.nextStatuses(asWorker: false), [
      VisitStatus.cancelled,
    ]);
    for (final status in [
      VisitStatus.declined,
      VisitStatus.cancelled,
      VisitStatus.completed,
      VisitStatus.expired,
    ]) {
      expect(status.nextStatuses(asWorker: true), isEmpty);
      expect(status.nextStatuses(asWorker: false), isEmpty);
    }
  });

  test('serviceCategoryFor normalizes plumber and electrician variants', () {
    expect(serviceCategoryFor('plumber')?.key, 'plumber');
    expect(serviceCategoryFor('Plumbing')?.key, 'plumber');
    expect(serviceCategoryFor('پلمبر')?.key, 'plumber');
    expect(serviceCategoryFor('electrician')?.key, 'electrician');
    expect(serviceCategoryFor('Electrical')?.key, 'electrician');
    expect(serviceCategoryFor('الیکٹریشن')?.key, 'electrician');
    expect(serviceCategoryFor(categories.first)?.key, 'electrician');
    expect(serviceCategoryFor('carpenter'), isNull);
  });

  test(
    'directory lists only online approved workers in the selected category within 10 km',
    () {
      // Customer in F-7 Islamabad
      const f7Lat = 33.7215;
      const f7Lng = 73.0563;

      const workerProfile = {
        'role': 'worker',
        'status': 'approved',
        'category': 'plumber',
        'isOnline': true,
      };
      WorkerModel worker(String id, Map<String, dynamic> fields) =>
          WorkerModel.fromFirestore({
            ...workerProfile,
            'name': id,
            ...fields,
          }, docId: id);

      final results = directoryWorkers(
        [
          worker('paused', {'acceptsVisits': false}),
          worker('pending', {'status': 'pending'}),
          worker('other-trade', {'category': 'electrician', 'latitude': f7Lat, 'longitude': f7Lng}),
          worker('me', {'latitude': f7Lat, 'longitude': f7Lng}),
          worker('offline', {
            'isOnline': false,
            'latitude': f7Lat,
            'longitude': f7Lng,
          }),
          // F-10 Islamabad (~5.2 km from F-7) -> inside 10 km
          worker('nearby-f10', {
            'role': 'customer',
            'roles': ['worker', 'customer'],
            'status': 'active',
            'workerStatus': 'approved',
            'latitude': 33.6934,
            'longitude': 73.0118,
          }),
          // Area fallback only (F-8 ~2.1 km from F-7) -> inside 10 km
          worker('area-f8', {
            'category': null,
            'categoryNameEn': ' Plumber ',
            'area': 'F-8',
          }),
          // Bahria Town (~21 km from F-7) -> outside 10 km
          worker('far-bahria', {
            'latitude': 33.5350,
            'longitude': 73.1100,
          }),
          // No location at all -> excluded when customer location is supplied
          worker('no-location', {}),
          worker('suspended', {
            'workerStatus': 'approved',
            'status': 'suspended',
            'latitude': f7Lat,
            'longitude': f7Lng,
          }),
        ],
        viewerId: 'me',
        categoryKey: 'plumber',
        onlineOnly: true,
        customerLatitude: f7Lat,
        customerLongitude: f7Lng,
      );

      expect(kMaxWorkerDistanceKm, 10.0);
      expect(results.map((worker) => worker.id), ['area-f8', 'nearby-f10']);
      expect(results.first.distanceKm, isNotNull);
      expect(results.first.distanceKm!, lessThanOrEqualTo(10.0));
      expect(results.last.canRequestVisit, isTrue);
      expect(results.last.price, isEmpty);
    },
  );
}

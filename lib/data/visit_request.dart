import 'mock_data.dart' show kVisitFeePkr;

enum VisitStatus {
  requested,
  accepted,
  declined,
  cancelled,
  completed,
  expired;

  /// Keep these transitions in sync with the visit_requests Firestore rules.
  List<VisitStatus> nextStatuses({required bool asWorker}) => switch (this) {
    requested => asWorker ? [accepted, declined] : [cancelled],
    accepted => asWorker ? [completed, cancelled] : [cancelled],
    _ => const [],
  };
}

class VisitDraft {
  static const int maxAddressLength = 300;
  static const int maxNoteLength = 500;
  static const int schedulingDays = 30;
  static const List<String> allowedPaymentMethods = ['Cash', 'Safepay'];

  VisitDraft({
    required String address,
    required this.preferredAt,
    String note = '',
    this.latitude,
    this.longitude,
    this.imageUrl,
    this.imageUrls = const [],
    this.visitFee = kVisitFeePkr,
    this.paymentMethod = 'Cash',
  }) : address = address.trim(),
       note = note.trim();

  final String address;
  final DateTime preferredAt;
  final String note;
  final double? latitude;
  final double? longitude;
  final String? imageUrl;
  final List<String> imageUrls;
  final double visitFee;
  final String paymentMethod;

  static bool validAddress(String address) =>
      address.trim().isNotEmpty && address.trim().length <= maxAddressLength;

  static bool validTime(DateTime preferredAt, DateTime now) =>
      preferredAt.isAfter(now) &&
      preferredAt.isBefore(now.add(const Duration(days: schedulingDays + 1)));

  static bool validPaymentMethod(String method) =>
      allowedPaymentMethods.contains(method);

  bool isValidAt(DateTime now) =>
      validAddress(address) &&
      note.length <= maxNoteLength &&
      validTime(preferredAt, now) &&
      visitFee == kVisitFeePkr &&
      validPaymentMethod(paymentMethod);
}

class VisitRequest {
  static const Duration workerResponseWindow = Duration(minutes: 5);

  const VisitRequest({
    required this.id,
    required this.customerName,
    required this.workerName,
    required this.address,
    required this.preferredAt,
    required this.note,
    required this.status,
    this.customerId = '',
    this.workerId = '',
    this.categoryKey = '',
    this.latitude,
    this.longitude,
    this.imageUrl,
    this.imageUrls = const [],
    this.visitFee = kVisitFeePkr,
    this.paymentMethod = 'Cash',
    this.paymentStatus = 'pending',
    this.paidAt,
    this.completedAt,
    this.safepayTracker,
    this.createdAt,
  });

  final String id;
  final String customerId;
  final String workerId;
  final String customerName;
  final String workerName;
  final String categoryKey;
  final String address;
  final DateTime preferredAt;
  final String note;
  final VisitStatus status;
  final double? latitude;
  final double? longitude;
  final String? imageUrl;
  final List<String> imageUrls;
  final double visitFee;
  final String paymentMethod;
  final String paymentStatus;
  final DateTime? paidAt;
  final DateTime? completedAt;
  final String? safepayTracker;
  final DateTime? createdAt;

  DateTime? get responseDeadline =>
      createdAt?.add(VisitRequest.workerResponseWindow);

  bool isResponseExpiredAt(DateTime now) =>
      status == VisitStatus.requested &&
      responseDeadline != null &&
      !now.isBefore(responseDeadline!);

  VisitStatus statusAt(DateTime now) =>
      isResponseExpiredAt(now) ? VisitStatus.expired : status;

  bool get isPaid => paymentStatus.toLowerCase() == 'paid' || paidAt != null;
}

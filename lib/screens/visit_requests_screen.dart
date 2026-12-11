import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../data/visit_request.dart';
import '../services/safepay_service.dart';
import '../services/visit_repository.dart';
import '../widgets/visit_labels.dart';
import 'mazdoor_flow.dart' show AppRoutes, MzScaffold, bilingual;

class VisitRequestsScreen extends StatefulWidget {
  const VisitRequestsScreen({
    super.key,
    this.repository = const FirestoreVisitRepository(),
  });

  final VisitRepository repository;

  @override
  State<VisitRequestsScreen> createState() => _VisitRequestsScreenState();
}

class _VisitRequestsScreenState extends State<VisitRequestsScreen> {
  bool? _asWorker;
  late Stream<List<VisitRequest>> _visits;
  final _updating = <String>{};
  Timer? _expiryTimer;
  DateTime? _expiryTimerDeadline;

  void _scheduleExpiryRefresh(List<VisitRequest> visits) {
    final now = DateTime.now();
    DateTime? nextDeadline;
    for (final visit in visits) {
      final deadline = visit.responseDeadline;
      if (visit.status != VisitStatus.requested ||
          deadline == null ||
          !deadline.isAfter(now)) {
        continue;
      }
      if (nextDeadline == null || deadline.isBefore(nextDeadline)) {
        nextDeadline = deadline;
      }
    }

    if (nextDeadline == _expiryTimerDeadline) return;
    _expiryTimer?.cancel();
    _expiryTimerDeadline = nextDeadline;
    if (nextDeadline == null) return;

    final delay = nextDeadline.difference(DateTime.now());
    _expiryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      _expiryTimer = null;
      _expiryTimerDeadline = null;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final asWorker = AppScope.of(context).role == UserRole.worker;
    if (_asWorker != asWorker) {
      _asWorker = asWorker;
      _visits = widget.repository.watchMyVisits(asWorker: asWorker);
    }
  }

  Future<void> _changeStatus(VisitRequest visit, VisitStatus next) async {
    if (_updating.contains(visit.id)) return;
    setState(() => _updating.add(visit.id));
    try {
      if (next == VisitStatus.cancelled || next == VisitStatus.completed) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(
              next == VisitStatus.cancelled
                  ? bilingual(
                      context,
                      'Cancel this visit?',
                      'یہ معائنہ منسوخ کریں؟',
                    )
                  : bilingual(
                      context,
                      'Mark visit complete & settle Rs. ${visit.visitFee.toInt()}?',
                      'کیا معائنہ مکمل ہو گیا اور ${visit.visitFee.toInt()} روپے فیس طے ہو گئی؟',
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(bilingual(context, 'Go back', 'واپس جائیں')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(bilingual(context, 'Confirm', 'تصدیق کریں')),
              ),
            ],
          ),
        );
        if (confirm != true || !mounted) return;
      }
      await widget.repository.changeStatus(visit, next);
    } on VisitException catch (error) {
      if (mounted) _showError(visitErrorMessage(context, error));
    } catch (_) {
      if (mounted) {
        _showError(
          bilingual(
            context,
            'Could not update this visit. Please try again.',
            'معائنے کی حیثیت تبدیل نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updating.remove(visit.id));
    }
  }

  Future<void> _payViaSafepay(VisitRequest visit) async {
    if (_updating.contains(visit.id)) return;
    setState(() => _updating.add(visit.id));
    try {
      await SafepayService.instance.startPaymentFlow(
        context: context,
        amount: visit.visitFee,
        orderId: 'VISIT-${visit.id}-${DateTime.now().millisecondsSinceEpoch}',
        title: bilingual(
          context,
          'Inspection Visit Fee',
          'معائنے کی فیس',
        ),
        onPaymentSuccess: () async {
          await widget.repository.markVisitPaid(
            visitId: visit.id,
            paymentMethod: 'Safepay',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  bilingual(
                    context,
                    'Rs. ${visit.visitFee.toInt()} visit fee paid via Safepay!',
                    '${visit.visitFee.toInt()} روپے معائنہ فیس سیف پے سے ادا ہو گئی!',
                  ),
                ),
                backgroundColor: const Color(0xFF0D9488),
              ),
            );
          }
        },
      );
    } on VisitException catch (error) {
      if (mounted) _showError(visitErrorMessage(context, error));
    } catch (_) {
      if (mounted) {
        _showError(
          bilingual(
            context,
            'Could not complete Safepay payment.',
            'سیف پے ادائیگی مکمل نہیں ہو سکی۔',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updating.remove(visit.id));
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final asWorker = _asWorker!;
    return MzScaffold(
      showBack: asWorker,
      showBottomNav: !asWorker,
      enableExitPopScope: !asWorker,
      title: asWorker
          ? bilingual(context, 'Visit Requests', 'معائنے کی درخواستیں')
          : bilingual(context, 'My Visits', 'میرے معائنے'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!asWorker)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.sharedHistory),
                icon: const Icon(Icons.history),
                label: Text(
                  bilingual(
                    context,
                    'Booking History',
                    'بکنگ ہسٹری',
                  ),
                ),
              ),
            ),
          Expanded(
            child: StreamBuilder<List<VisitRequest>>(
              stream: _visits,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  debugPrint('VisitRequestsScreen stream error: ${snapshot.error}');
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          bilingual(
                            context,
                            'Could not load your visits.',
                            'معائنے کی فہرست لوڈ نہیں ہو سکی۔',
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _visits = widget.repository.watchMyVisits(
                              asWorker: asWorker,
                            );
                          }),
                          child: Text(
                            bilingual(context, 'Retry', 'دوبارہ کوشش کریں'),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final allVisits = snapshot.data!;
                _scheduleExpiryRefresh(allVisits);
                final now = DateTime.now();
                final visits = asWorker
                    ? allVisits
                          .where((visit) => visit.statusAt(now) != VisitStatus.expired)
                          .toList()
                    : allVisits;
                if (visits.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        asWorker
                            ? bilingual(
                                context,
                                'No visit requests yet. New requests from customers will appear here.',
                                'ابھی کوئی درخواست نہیں ہے۔ گاہکوں کی نئی درخواستیں یہاں دکھائی دیں گی۔',
                              )
                            : bilingual(
                                context,
                                'No visits yet. Choose a category on Home to request a visit.',
                                'ابھی کوئی معائنہ نہیں ہے۔ درخواست کے لیے ہوم پر زمرہ منتخب کریں۔',
                              ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                bool active(VisitRequest visit) {
                  final status = visit.statusAt(DateTime.now());
                  return status == VisitStatus.requested ||
                      status == VisitStatus.accepted;
                }
                final ordered = [
                  ...visits.where(active),
                  ...visits.where((visit) => !active(visit)),
                ];
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: ordered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final visit = ordered[index];
                    return _VisitCard(
                      visit: visit,
                      asWorker: asWorker,
                      updating: _updating.contains(visit.id),
                      onChange: (next) => _changeStatus(visit, next),
                      onPaySafepay: () => _payViaSafepay(visit),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({
    required this.visit,
    required this.asWorker,
    required this.updating,
    required this.onChange,
    this.onPaySafepay,
  });

  final VisitRequest visit;
  final bool asWorker;
  final bool updating;
  final ValueChanged<VisitStatus> onChange;
  final VoidCallback? onPaySafepay;

  @override
  Widget build(BuildContext context) {
    final name = asWorker ? visit.customerName : visit.workerName;
    final now = DateTime.now();
    final currentStatus = visit.statusAt(now);
    final timePassed = !visit.preferredAt.isAfter(now);
    final actions = currentStatus
        .nextStatuses(asWorker: asWorker)
        .where((status) => !timePassed || status != VisitStatus.accepted);
    final statusLabel = switch (currentStatus) {
      VisitStatus.requested =>
        asWorker
            ? bilingual(context, 'Requested', 'درخواست موصول ہوئی')
            : bilingual(context, 'Awaiting confirmation', 'تصدیق کا انتظار ہے'),
      VisitStatus.accepted => bilingual(context, 'Confirmed', 'تصدیق ہو گئی'),
      VisitStatus.declined => bilingual(context, 'Declined', 'مسترد'),
      VisitStatus.cancelled => bilingual(context, 'Cancelled', 'منسوخ'),
      VisitStatus.completed => bilingual(context, 'Completed', 'مکمل'),
      VisitStatus.expired => bilingual(context, 'Expired', 'مدت ختم ہو گئی'),
    };
    final timeLabel = switch (currentStatus) {
      VisitStatus.accepted || VisitStatus.completed => bilingual(
        context,
        'Visit time',
        'معائنے کا وقت',
      ),
      _ => bilingual(context, 'Preferred time', 'مطلوبہ وقت'),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name.isNotEmpty
                  ? name
                  : asWorker
                  ? bilingual(context, 'Customer', 'گاہک')
                  : bilingual(context, 'Worker', 'ورکر'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Chip(label: Text(statusLabel)),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: visit.isPaid
                    ? const Color(0xFFDCFCE7)
                    : const Color(0xFFF0FDFA),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: visit.isPaid
                      ? const Color(0xFF86EFAC)
                      : const Color(0xFF99F6E4),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    visit.isPaid ? Icons.check_circle_outline : Icons.payments_outlined,
                    size: 16,
                    color: visit.isPaid ? const Color(0xFF15803D) : const Color(0xFF0F766E),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      bilingual(
                        context,
                        'Visit Fee: Rs. ${visit.visitFee.toInt()} · ${visit.paymentMethod}${visit.isPaid ? ' (Paid)' : ''}',
                        'معائنہ فیس: ${visit.visitFee.toInt()} روپے · ${visit.paymentMethod == 'Safepay' ? 'سیف پے' : 'نقد'}${visit.isPaid ? ' (ادا شدہ)' : ''}',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: visit.isPaid ? const Color(0xFF166534) : const Color(0xFF0F766E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text('$timeLabel: ${formatVisitTime(context, visit.preferredAt)}'),
            const SizedBox(height: 6),
            Text('${bilingual(context, 'Address', 'پتہ')}: ${visit.address}'),
            if (visit.latitude != null && visit.longitude != null) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap: () => _openMaps(context, visit.latitude!, visit.longitude!),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.directions, color: Color(0xFF0D9488), size: 18),
                      const SizedBox(width: 6),
                      Text(
                        bilingual(context, 'Open in Google Maps', 'گوگل میپس میں دیکھیں'),
                        style: const TextStyle(
                          color: Color(0xFF0D9488),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.open_in_new, color: Color(0xFF0D9488), size: 14),
                    ],
                  ),
                ),
              ),
            ],
            if (visit.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('${bilingual(context, 'Note', 'نوٹ')}: ${visit.note}'),
            ],
            if (visit.imageUrls.isNotEmpty || (visit.imageUrl != null && visit.imageUrl!.isNotEmpty)) ...[
              const SizedBox(height: 8),
              Text(
                bilingual(context, 'Attached Photos:', 'منسلک تصاویر:'),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 64,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final img in (visit.imageUrls.isNotEmpty
                        ? visit.imageUrls
                        : [visit.imageUrl!]))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => _showImageDialog(context, img),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              children: [
                                Image.network(
                                  img,
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    width: 64,
                                    height: 64,
                                    color: Colors.grey.shade200,
                                    child: const Icon(Icons.image_not_supported, size: 24, color: Colors.grey),
                                  ),
                                ),
                                Positioned(
                                  bottom: 2,
                                  right: 2,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Icon(Icons.zoom_in, color: Colors.white, size: 14),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (currentStatus == VisitStatus.expired ||
                (currentStatus == VisitStatus.requested && timePassed)) ...[
              const SizedBox(height: 6),
              Text(
                currentStatus == VisitStatus.expired
                    ? bilingual(
                        context,
                        'This request expired after five minutes without a response.',
                        'جواب نہ ملنے پر یہ درخواست پانچ منٹ بعد ختم ہو گئی۔',
                      )
                    : bilingual(
                        context,
                        'The requested time has passed.',
                        'درخواست میں دیا گیا وقت گزر چکا ہے۔',
                      ),
              ),
            ],
            if ((!asWorker &&
                    currentStatus == VisitStatus.accepted &&
                    visit.paymentMethod == 'Safepay' &&
                    !visit.isPaid &&
                    onPaySafepay != null) ||
                actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (!asWorker &&
                      currentStatus == VisitStatus.accepted &&
                      visit.paymentMethod == 'Safepay' &&
                      !visit.isPaid &&
                      onPaySafepay != null)
                    FilledButton.icon(
                      onPressed: updating ? null : onPaySafepay,
                      icon: const Icon(Icons.credit_card, size: 18),
                      label: Text(
                        bilingual(
                          context,
                          'Pay Rs. ${visit.visitFee.toInt()} (Safepay)',
                          '${visit.visitFee.toInt()} روپے سیف پے سے ادا کریں',
                        ),
                      ),
                    ),
                  for (final action in actions)
                    if (action == VisitStatus.accepted ||
                        action == VisitStatus.completed)
                      FilledButton(
                        onPressed: updating ? null : () => onChange(action),
                        child: Text(_actionLabel(context, action)),
                      )
                    else
                      OutlinedButton(
                        onPressed: updating ? null : () => onChange(action),
                        child: Text(_actionLabel(context, action)),
                      ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openMaps(BuildContext context, double lat, double lng) async {
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '$lat,$lng',
      'travelmode': 'driving',
    });
    try {
      final canLaunch = await canLaunchUrl(uri);
      if (canLaunch) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        final searchUri = Uri.parse('https://maps.google.com/?q=$lat,$lng');
        await launchUrl(searchUri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bilingual(
                context,
                'Could not open Google Maps.',
                'گوگل میپس نہیں کھل سکا۔',
              ),
            ),
          ),
        );
      }
    }
  }

  void _showImageDialog(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topRight,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: InteractiveViewer(
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return Container(
                      height: 250,
                      color: Colors.black38,
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(color: Colors.white),
                    );
                  },
                  errorBuilder: (_, __, ___) => Container(
                    height: 200,
                    color: Colors.white,
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image, size: 48, color: Colors.grey),
                  ),
                ),
              ),
            ),
            Positioned(
              top: -12,
              right: -12,
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Colors.black87,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 18),
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _actionLabel(BuildContext context, VisitStatus action) =>
      switch (action) {
        VisitStatus.accepted => bilingual(
          context,
          'Accept visit',
          'معائنہ قبول کریں',
        ),
        VisitStatus.declined => bilingual(context, 'Decline', 'رد کریں'),
        VisitStatus.cancelled => bilingual(
          context,
          'Cancel visit',
          'معائنہ منسوخ کریں',
        ),
        VisitStatus.completed => bilingual(
          context,
          'Mark visit complete',
          'معائنہ مکمل کریں',
        ),
        VisitStatus.requested || VisitStatus.expired =>
          throw ArgumentError.value(action),
      };
}

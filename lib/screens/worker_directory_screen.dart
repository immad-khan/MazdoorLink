import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/mock_data.dart';
import '../services/location_service.dart';
import '../services/workers_service.dart';
import 'mazdoor_flow.dart' show AppRoutes, MzScaffold, bilingual;

class WorkerDirectoryScreen extends StatefulWidget {
  const WorkerDirectoryScreen({
    super.key,
    required this.category,
    this.workers,
  });

  final ServiceCategory category;
  final Stream<List<WorkerModel>>? workers;

  @override
  State<WorkerDirectoryScreen> createState() => _WorkerDirectoryScreenState();
}

class _WorkerDirectoryScreenState extends State<WorkerDirectoryScreen> {
  late Stream<List<WorkerModel>> _workers;
  late AppLocation _lastLocation;

  @override
  void initState() {
    super.initState();
    _lastLocation = LocationService.instance.currentLocation;
    _workers = _loadWorkers();
    LocationService.instance.currentLocationNotifier.addListener(_onLocationChanged);
  }

  @override
  void didUpdateWidget(covariant WorkerDirectoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category.key != widget.category.key ||
        oldWidget.workers != widget.workers) {
      setState(() => _workers = _loadWorkers());
    }
  }

  @override
  void dispose() {
    LocationService.instance.currentLocationNotifier.removeListener(_onLocationChanged);
    super.dispose();
  }

  void _onLocationChanged() {
    if (widget.workers != null || !mounted) return;
    final next = LocationService.instance.currentLocation;
    if (next.latitude == _lastLocation.latitude &&
        next.longitude == _lastLocation.longitude) {
      return;
    }
    setState(() {
      _lastLocation = next;
      _workers = _loadWorkers();
    });
  }

  Stream<List<WorkerModel>> _loadWorkers() {
    if (widget.workers != null) return widget.workers!;
    return streamApprovedWorkers(
      categoryKey: widget.category.key,
      onlineOnly: true,
      customerLatitude: _lastLocation.latitude,
      customerLongitude: _lastLocation.longitude,
      maxDistanceKm: kMaxWorkerDistanceKm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final category = widget.category;
    final isUrdu = AppScope.of(context).isUrdu;
    return MzScaffold(
      showBack: true,
      showBottomNav: false,
      title: bilingual(context, category.en, category.ur),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bilingual(
                    context,
                    'Online ${category.en.toLowerCase()}s within ${kMaxWorkerDistanceKm.toInt()} km · Rs. ${kVisitFeePkr.toInt()} visit fee',
                    '${kMaxWorkerDistanceKm.toInt()} کلومیٹر کے اندر آن لائن ${category.ur} · معائنہ فیس ${kVisitFeePkr.toInt()} روپے',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 6),
                ValueListenableBuilder<AppLocation>(
                  valueListenable: LocationService.instance.currentLocationNotifier,
                  builder: (context, loc, _) => InkWell(
                    onTap: () => LocationService.instance.showAreaPickerDialog(context),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDFA),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.my_location, size: 14, color: Color(0xFF0D9488)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${loc.shortDisplayNameBilingual(isUrdu)} · ${bilingual(context, 'Change area', 'علاقہ بدلیں')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF0F766E),
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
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
          Expanded(
            child: StreamBuilder<List<WorkerModel>>(
              stream: _workers,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          bilingual(
                            context,
                            'Could not load workers.',
                            'ورکرز کی فہرست لوڈ نہیں ہو سکی۔',
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _workers = _loadWorkers()),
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
                final workers = snapshot.data!;
                if (workers.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.person_search_outlined,
                            size: 48,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            bilingual(
                              context,
                              'No online ${category.en.toLowerCase()}s found within ${kMaxWorkerDistanceKm.toInt()} km.',
                              '${kMaxWorkerDistanceKm.toInt()} کلومیٹر کے اندر کوئی آن لائن ${category.ur} دستیاب نہیں ہے۔',
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => LocationService.instance.showAreaPickerDialog(context),
                            icon: const Icon(Icons.location_on_outlined),
                            label: Text(bilingual(context, 'Change Area', 'علاقہ تبدیل کریں')),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: workers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      Card(child: DirectoryWorkerTile(worker: workers[index])),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String visitAvailabilityLabel(BuildContext context, WorkerModel worker) {
  if (!worker.isOnline) {
    return bilingual(
      context,
      'Offline',
      'آف لائن',
    );
  }
  if (!worker.canRequestVisit) {
    return bilingual(
      context,
      'Online · Not accepting visits',
      'آن لائن · ابھی معائنے کی درخواستیں نہیں لے رہے',
    );
  }
  return bilingual(
    context,
    'Online · Rs. ${kVisitFeePkr.toInt()} visit',
    'آن لائن · معائنہ فیس ${kVisitFeePkr.toInt()} روپے',
  );
}

class DirectoryWorkerTile extends StatelessWidget {
  const DirectoryWorkerTile({super.key, required this.worker});
  final WorkerModel worker;

  @override
  Widget build(BuildContext context) {
    final isUrdu = AppScope.of(context).isUrdu;
    final rating = worker.reviews > 0 && worker.rating > 0
        ? '★ ${worker.rating.toStringAsFixed(1)} (${worker.reviews})'
        : bilingual(context, 'No reviews yet', 'ابھی کوئی جائزہ نہیں');
    final distanceLabel = worker.distanceKm != null
        ? bilingual(
            context,
            '${worker.distanceKm!.toStringAsFixed(1)} km',
            '${worker.distanceKm!.toStringAsFixed(1)} کلومیٹر',
          )
        : '';
    final details = [
      worker.categoryLabel(isUrdu),
      worker.area,
      if (distanceLabel.isNotEmpty) distanceLabel,
      rating,
    ];

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            foregroundImage: worker.image.isNotEmpty
                ? NetworkImage(worker.image)
                : null,
            onForegroundImageError: worker.image.isNotEmpty ? (_, _) {} : null,
            child: Text(worker.name.isEmpty ? '?' : worker.name.characters.first),
          ),
          if (worker.isOnline)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
        ],
      ),
      title: Text(
        worker.name.isNotEmpty
            ? worker.name
            : bilingual(context, 'Worker', 'ورکر'),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        '${details.where((value) => value.isNotEmpty).join(' · ')}\n'
        '${visitAvailabilityLabel(context, worker)}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.workerPublicProfile,
        arguments: worker,
      ),
    );
  }
}

import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Maximum allowed search radius (in km) for matching online workers.
const double kMaxWorkerDistanceKm = 10.0;

/// Fixed inspection visit fee (in PKR) charged for every worker visit.
const double kVisitFeePkr = 500.0;

class ServiceCategory {
  const ServiceCategory({
    required this.key,
    required this.en,
    required this.ur,
    required this.icon,
  });

  final String key;
  final String en;
  final String ur;
  final IconData icon;
}

const List<ServiceCategory> categories = [
  ServiceCategory(
    key: 'electrician',
    en: 'Electrician',
    ur: 'الیکٹریشن',
    icon: Icons.electrical_services,
  ),
  ServiceCategory(
    key: 'plumber',
    en: 'Plumber',
    ur: 'پلمبر',
    icon: Icons.plumbing,
  ),
];

ServiceCategory? serviceCategoryFor(Object? value) {
  if (value is ServiceCategory) return value;
  final key = value?.toString().trim().toLowerCase();
  if (key == null || key.isEmpty) return null;
  if (key == 'plumbing') return categories[1];
  if (key == 'electrical') return categories[0];
  for (final category in categories) {
    if (key == category.key ||
        key == category.en.toLowerCase() ||
        key == category.ur) {
      return category;
    }
  }
  return null;
}

/// Calculates distance in kilometers between two GPS coordinates using Haversine.
double calculateDistanceKm(double lat1, double lon1, double lat2, double lon2) {
  const p = 0.017453292519943295; // pi / 180
  final a = 0.5 -
      math.cos((lat2 - lat1) * p) / 2 +
      math.cos(lat1 * p) *
          math.cos(lat2 * p) *
          (1 - math.cos((lon2 - lon1) * p)) /
          2;
  final clamped = a.clamp(0.0, 1.0);
  return 12742 * math.asin(math.sqrt(clamped));
}

const Map<String, ({double lat, double lng})> _areaFallbackCoordinates = {
  'f-6': (lat: 33.7314, lng: 73.0766),
  'f-7': (lat: 33.7215, lng: 73.0563),
  'f-8': (lat: 33.7118, lng: 73.0371),
  'f-10': (lat: 33.6934, lng: 73.0118),
  'f-11': (lat: 33.6844, lng: 72.9880),
  'blue area': (lat: 33.7100, lng: 73.0600),
  'g-8': (lat: 33.7000, lng: 73.0380),
  'g-9': (lat: 33.6896, lng: 73.0336),
  'g-10': (lat: 33.6780, lng: 73.0120),
  'g-11': (lat: 33.6682, lng: 72.9975),
  'i-8': (lat: 33.6689, lng: 73.0747),
  'i-9': (lat: 33.6550, lng: 73.0500),
  'i-10': (lat: 33.6450, lng: 73.0350),
  'e-11': (lat: 33.7020, lng: 72.9750),
  'bahria town islamabad': (lat: 33.5350, lng: 73.1100),
  'dha phase 2': (lat: 33.5180, lng: 73.1550),
  'saddar': (lat: 33.5950, lng: 73.0540),
  'satellite town': (lat: 33.6380, lng: 73.0680),
  'commercial market': (lat: 33.6360, lng: 73.0700),
  'westridge': (lat: 33.6060, lng: 73.0200),
  'chaklala scheme iii': (lat: 33.5850, lng: 73.0900),
  'raja bazaar': (lat: 33.6150, lng: 73.0550),
  'peshawar road': (lat: 33.6120, lng: 73.0100),
  'bahria town rawalpindi': (lat: 33.5350, lng: 73.1100),
  'shamsabad': (lat: 33.6480, lng: 73.0800),
  'adyala road': (lat: 33.5480, lng: 73.0420),
};

({double lat, double lng})? coordinatesForArea(String area) {
  final key = area.trim().toLowerCase();
  if (key.isEmpty) return null;
  return _areaFallbackCoordinates[key];
}

bool isBlockedAccount(Map<String, dynamic> data) =>
    ['banned', 'suspended'].contains(data['status']);

bool isApprovedWorker(Map<String, dynamic> data) {
  final roles = data['roles'];
  final hasWorkerRole =
      data['role'] == 'worker' || (roles is List && roles.contains('worker'));
  return hasWorkerRole &&
      !isBlockedAccount(data) &&
      (data['workerStatus'] ?? data['status']) == 'approved';
}

// Workers must be approved, online, and accepting visits to appear in listings
// and receive new Rs. 500 inspection visit requests.
bool canReceiveVisits(Map<String, dynamic> data) =>
    isApprovedWorker(data) &&
    data['isOnline'] == true &&
    data['acceptsVisits'] != false;

class WorkerModel {
  const WorkerModel({
    this.id,
    required this.name,
    required this.category,
    this.categoryKey,
    this.rating = 0,
    this.reviews = 0,
    this.price = '',
    this.image = '',
    this.phone = '',
    this.area = '',
    this.isApproved = false,
    this.isOnline = false,
    this.acceptsVisits = true,
    this.latitude,
    this.longitude,
    this.distanceKm,
  });

  final String? id;
  final String name;
  final String category;
  final String? categoryKey;
  final double rating;
  final int reviews;

  /// Populated by legacy repair tracking, never by the directory.
  final String price;
  final String image;
  final String phone;
  final String area;
  final bool isApproved;
  final bool isOnline;
  final bool acceptsVisits;
  final double? latitude;
  final double? longitude;
  final double? distanceKm;

  bool get canRequestVisit =>
      isApproved && isOnline && acceptsVisits && id?.isNotEmpty == true;

  WorkerModel copyWith({
    double? distanceKm,
    double? latitude,
    double? longitude,
  }) {
    return WorkerModel(
      id: id,
      name: name,
      category: category,
      categoryKey: categoryKey,
      rating: rating,
      reviews: reviews,
      price: price,
      image: image,
      phone: phone,
      area: area,
      isApproved: isApproved,
      isOnline: isOnline,
      acceptsVisits: acceptsVisits,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      distanceKm: distanceKm ?? this.distanceKm,
    );
  }

  String categoryLabel(bool isUrdu) {
    final trade = serviceCategoryFor(categoryKey ?? category);
    return trade == null ? category : (isUrdu ? trade.ur : trade.en);
  }

  factory WorkerModel.fromFirestore(
    Map<String, dynamic> data, {
    String? docId,
  }) {
    final trade =
        serviceCategoryFor(data['category']) ??
        serviceCategoryFor(data['categoryKey']) ??
        serviceCategoryFor(data['categoryNameEn']) ??
        serviceCategoryFor(data['categoryNameUr']);

    final rating = data['rating'];
    final reviews = data['ratingCount'] ?? data['reviews'];

    return WorkerModel(
      id: docId ?? data['uid']?.toString(),
      name: data['name']?.toString() ?? '',
      categoryKey: trade?.key,
      category: trade?.en ?? data['categoryNameEn']?.toString() ?? '',
      rating: rating is num ? rating.toDouble() : 0,
      reviews: reviews is num ? reviews.toInt() : 0,
      image:
          data['profileImage']?.toString() ??
          data['profilePicUrl']?.toString() ??
          '',
      phone: data['phone']?.toString() ?? '',
      area: data['area']?.toString() ?? data['city']?.toString() ?? '',
      isApproved: isApprovedWorker(data),
      isOnline: data['isOnline'] == true,
      acceptsVisits: data['acceptsVisits'] != false,
      latitude: (data['latitude'] as num?)?.toDouble(),
      longitude: (data['longitude'] as num?)?.toDouble(),
    );
  }
}

List<WorkerModel> directoryWorkers(
  Iterable<WorkerModel> workers, {
  required String? viewerId,
  String? categoryKey,
  bool onlineOnly = true,
  double? customerLatitude,
  double? customerLongitude,
  double maxDistanceKm = kMaxWorkerDistanceKm,
}) {
  final normalizedCategory = categoryKey == null
      ? null
      : (serviceCategoryFor(categoryKey)?.key ?? categoryKey.trim().toLowerCase());

  final listed = <WorkerModel>[];
  for (final worker in workers) {
    if (!worker.isApproved || worker.id == viewerId) continue;
    if (normalizedCategory != null &&
        normalizedCategory.isNotEmpty &&
        worker.categoryKey != normalizedCategory) {
      continue;
    }
    if (onlineOnly && (!worker.isOnline || !worker.acceptsVisits)) {
      continue;
    }

    if (customerLatitude != null && customerLongitude != null) {
      final fallback = (worker.latitude == null || worker.longitude == null)
          ? coordinatesForArea(worker.area)
          : null;
      final wLat = worker.latitude ?? fallback?.lat;
      final wLng = worker.longitude ?? fallback?.lng;
      if (wLat == null || wLng == null) {
        continue;
      }
      final dist = calculateDistanceKm(
        customerLatitude,
        customerLongitude,
        wLat,
        wLng,
      );
      if (dist > maxDistanceKm) {
        continue;
      }
      listed.add(
        worker.copyWith(
          distanceKm: double.parse(dist.toStringAsFixed(1)),
          latitude: wLat,
          longitude: wLng,
        ),
      );
    } else {
      listed.add(worker);
    }
  }

  int priority(WorkerModel worker) =>
      (worker.isOnline ? 2 : 0) + (worker.acceptsVisits ? 1 : 0);

  return listed..sort((a, b) {
    final availability = priority(b).compareTo(priority(a));
    if (availability != 0) return availability;
    if (a.distanceKm != null && b.distanceKm != null) {
      final distCompare = a.distanceKm!.compareTo(b.distanceKm!);
      if (distCompare != 0) return distCompare;
    }
    final rating = b.rating.compareTo(a.rating);
    return rating == 0 ? a.name.compareTo(b.name) : rating;
  });
}

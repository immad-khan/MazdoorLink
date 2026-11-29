import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../services/location_service.dart';
import '../screens/mazdoor_flow.dart' show bilingual;

/// Result returned from the location map picker.
class LocationPickResult {
  final String address;
  final String area;
  final String city;
  final LatLng latLng;

  const LocationPickResult({
    required this.address,
    required this.area,
    required this.city,
    required this.latLng,
  });
}

/// A full-featured interactive Map Picker modal bottom sheet.
/// Allows the user to pan/drag the map, drop a pin, fetch current GPS,
/// reverse-geocode the address, and confirm their visit location.
class LocationMapPickerSheet extends StatefulWidget {
  final LatLng? initialLocation;
  final String? initialAddress;

  const LocationMapPickerSheet({
    super.key,
    this.initialLocation,
    this.initialAddress,
  });

  static Future<LocationPickResult?> show(
    BuildContext context, {
    LatLng? initialLocation,
    String? initialAddress,
  }) {
    return showModalBottomSheet<LocationPickResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      builder: (_) => LocationMapPickerSheet(
        initialLocation: initialLocation,
        initialAddress: initialAddress,
      ),
    );
  }

  @override
  State<LocationMapPickerSheet> createState() => _LocationMapPickerSheetState();
}

class _LocationMapPickerSheetState extends State<LocationMapPickerSheet> {
  GoogleMapController? _mapController;
  late LatLng _currentCenter;
  String _currentAddress = '';
  String _currentArea = '';
  String _currentCity = 'Islamabad';
  bool _isGeocoding = false;
  bool _isFetchingGps = false;

  @override
  void initState() {
    super.initState();
    final savedLoc = LocationService.instance.currentLocation;
    _currentCenter = widget.initialLocation ??
        LatLng(savedLoc.latitude, savedLoc.longitude);
    _currentAddress = widget.initialAddress ??
        (savedLoc.fullAddress.isNotEmpty ? savedLoc.fullAddress : savedLoc.shortDisplayName);
    _currentArea = savedLoc.area;
    _currentCity = savedLoc.city;

    if (_currentAddress.isEmpty) {
      _reverseGeocodeCenter();
    }
  }

  Future<void> _reverseGeocodeCenter() async {
    if (!mounted) return;
    setState(() => _isGeocoding = true);
    try {
      final loc = await LocationService.instance.reverseGeocode(
        _currentCenter.latitude,
        _currentCenter.longitude,
      );
      if (mounted) {
        setState(() {
          _currentAddress = loc.fullAddress.isNotEmpty
              ? loc.fullAddress
              : '${loc.area}, ${loc.city}';
          _currentArea = loc.area;
          _currentCity = loc.city;
          _isGeocoding = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isGeocoding = false);
    }
  }

  Future<void> _goToCurrentGps() async {
    setState(() => _isFetchingGps = true);
    try {
      final loc = await LocationService.instance.fetchCurrentGpsLocation(context: context);
      if (loc != null && mounted) {
        final target = LatLng(loc.latitude, loc.longitude);
        _currentCenter = target;
        _currentAddress = loc.fullAddress.isNotEmpty ? loc.fullAddress : loc.shortDisplayName;
        _currentArea = loc.area;
        _currentCity = loc.city;
        _mapController?.animateCamera(
          CameraUpdate.newCameraPosition(CameraPosition(target: target, zoom: 16)),
        );
      }
    } finally {
      if (mounted) setState(() => _isFetchingGps = false);
    }
  }

  void _onAreaPicked(TwinCityArea area) {
    final target = LatLng(area.latitude, area.longitude);
    setState(() {
      _currentCenter = target;
      _currentArea = area.nameEn;
      _currentCity = area.city;
      _currentAddress = '${area.nameEn}, ${area.city}';
    });
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(target: target, zoom: 15)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isUrdu = Localizations.localeOf(context).languageCode == 'ur';
    final media = MediaQuery.of(context);

    return Container(
      height: media.size.height * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
        child: Column(
          children: [
            // Header Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: const Color(0xFF0D9488),
              child: Row(
                children: [
                  const Icon(Icons.location_on, color: Colors.white, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      bilingual(context, 'Select Location on Map', 'نقشے پر مقام منتخب کریں'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Map View with Centered Pin
            Expanded(
              child: Stack(
                children: [
                  GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: _currentCenter,
                      zoom: 15,
                    ),
                    myLocationEnabled: true,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    onMapCreated: (ctrl) => _mapController = ctrl,
                    onCameraMove: (pos) {
                      _currentCenter = pos.target;
                    },
                    onCameraIdle: () {
                      _reverseGeocodeCenter();
                    },
                  ),

                  // Fixed Center Marker Pin
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: const [
                                BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
                              ],
                            ),
                            child: Text(
                              isUrdu ? 'مقام منتخب کریں' : 'Set location here',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const Icon(
                            Icons.location_pin,
                            size: 46,
                            color: Color(0xFFEF4444),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Top Floating Search / Area Chips
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.list_alt, size: 16, color: Color(0xFF0D9488)),
                            label: Text(
                              isUrdu ? 'علاقہ منتخب کریں' : 'Choose Area',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0D9488)),
                            ),
                            backgroundColor: Colors.white,
                            elevation: 2,
                            onPressed: () async {
                              await _showQuickAreaPicker(context, isUrdu);
                            },
                          ),
                          const SizedBox(width: 8),
                          ...LocationService.supportedAreas.take(5).map((area) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                label: Text(
                                  isUrdu ? area.nameUr : area.nameEn,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                backgroundColor: Colors.white,
                                elevation: 2,
                                onPressed: () => _onAreaPicked(area),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),

                  // Floating GPS "My Location" Button
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton.small(
                      heroTag: 'map_picker_gps',
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0D9488),
                      onPressed: _isFetchingGps ? null : _goToCurrentGps,
                      child: _isFetchingGps
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0D9488)),
                            )
                          : const Icon(Icons.my_location),
                    ),
                  ),
                ],
              ),
            ),

            // Bottom Confirmation & Address Panel
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.place_outlined, color: Color(0xFF0D9488), size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isUrdu ? 'منتخب شدہ پتہ:' : 'Selected Address:',
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              if (_isGeocoding)
                                Row(
                                  children: [
                                    const SizedBox(
                                      width: 12,
                                      height: 12,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0D9488)),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      isUrdu ? 'پتہ تلاش کیا جا رہا ہے...' : 'Resolving address...',
                                      style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                                    ),
                                  ],
                                )
                              else
                                Text(
                                  _currentAddress.isNotEmpty
                                      ? _currentAddress
                                      : '${_currentCenter.latitude.toStringAsFixed(4)}, ${_currentCenter.longitude.toStringAsFixed(4)}',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1E293B),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.pop(
                            context,
                            LocationPickResult(
                              address: _currentAddress,
                              area: _currentArea,
                              city: _currentCity,
                              latLng: _currentCenter,
                            ),
                          );
                        },
                        icon: const Icon(Icons.check_circle_outline, size: 20),
                        label: Text(
                          bilingual(context, 'Confirm Location', 'یہ مقام منتخب کریں'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQuickAreaPicker(BuildContext context, bool isUrdu) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.7,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
          ),
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10),
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  isUrdu ? 'راولپنڈی اور اسلام آباد کے علاقے' : 'Rawalpindi & Islamabad Areas',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: LocationService.supportedAreas.length,
                  itemBuilder: (ctx, idx) {
                    final area = LocationService.supportedAreas[idx];
                    return ListTile(
                      leading: const Icon(Icons.location_city, color: Color(0xFF0D9488)),
                      title: Text(isUrdu ? area.nameUr : area.nameEn),
                      subtitle: Text(area.city),
                      onTap: () {
                        Navigator.pop(ctx);
                        _onAreaPicked(area);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

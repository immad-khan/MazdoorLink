import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../data/mock_data.dart';
import '../data/visit_request.dart';
import '../services/visit_repository.dart';
import '../services/location_service.dart';
import '../services/cloudinary_service.dart';
import '../services/image_upload_service.dart';
import '../widgets/visit_labels.dart';
import '../widgets/location_map_picker_sheet.dart';
import 'mazdoor_flow.dart' show AppRoutes, MzScaffold, bilingual;

class RequestVisitScreen extends StatefulWidget {
  const RequestVisitScreen({
    super.key,
    required this.worker,
    this.repository = const FirestoreVisitRepository(),
  });

  final WorkerModel worker;
  final VisitRepository repository;

  @override
  State<RequestVisitScreen> createState() => _RequestVisitScreenState();
}

class _RequestVisitScreenState extends State<RequestVisitScreen> {
  final _form = GlobalKey<FormState>();
  final _address = TextEditingController();
  final _note = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  LatLng? _selectedLatLng;
  DateTime? _preferredAt;
  String? _timeError;
  bool _sending = false;
  bool _isLocatingGps = false;

  // Cloudinary picture upload state
  final List<String> _uploadedImages = [];
  bool _isUploadingImage = false;
  String _paymentMethod = 'Cash';

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _openMapPicker() async {
    final result = await LocationMapPickerSheet.show(
      context,
      initialLocation: _selectedLatLng,
      initialAddress: _address.text,
    );

    if (result != null && mounted) {
      setState(() {
        _address.text = result.address;
        _selectedLatLng = result.latLng;
      });
    }
  }

  Future<void> _useCurrentGps() async {
    setState(() => _isLocatingGps = true);
    try {
      final loc = await LocationService.instance.fetchCurrentGpsLocation(context: context);
      if (loc != null && mounted) {
        setState(() {
          _address.text = loc.fullAddress.isNotEmpty ? loc.fullAddress : loc.shortDisplayName;
          _selectedLatLng = LatLng(loc.latitude, loc.longitude);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bilingual(context, 'Location detected via GPS!', 'GPS سے لوکیشن حاصل کر لی گئی!'),
            ),
            duration: const Duration(seconds: 2),
            backgroundColor: const Color(0xFF0D9488),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLocatingGps = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_uploadedImages.length >= 3) {
      _showError(bilingual(context, 'You can upload up to 3 images.', 'آپ زیادہ سے زیادہ 3 تصاویر اپ لوڈ کر سکتے ہیں۔'));
      return;
    }

    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: UploadPurpose.visitPhoto.quality,
        maxWidth: UploadPurpose.visitPhoto.maxWidth.toDouble(),
      );
      if (picked == null) return;

      final image = await ImageUploadService.instance.prepareFile(
        picked,
        purpose: UploadPurpose.visitPhoto,
        onError: (msg) => _showError(msg),
      );
      if (image == null) return;

      setState(() => _isUploadingImage = true);

      final uploadedUrl = await CloudinaryService.uploadImageWithOptions(
        file: image.file,
        folder: UploadPurpose.visitPhoto.folder,
        transformation: 'w_${UploadPurpose.visitPhoto.maxWidth},q_auto,f_jpg',
      );

      if (uploadedUrl != null && mounted) {
        setState(() {
          _uploadedImages.add(uploadedUrl);
          _isUploadingImage = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bilingual(context, 'Photo uploaded successfully!', 'تصویر کامیابی سے اپ لوڈ ہو گئی!'),
            ),
            backgroundColor: const Color(0xFF0D9488),
            duration: const Duration(seconds: 2),
          ),
        );
      } else if (mounted) {
        setState(() => _isUploadingImage = false);
        _showError(
          bilingual(context, 'Failed to upload image. Please try again.', 'تصویر اپ لوڈ نہیں ہو سکی۔ دوبارہ کوشش کریں۔'),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingImage = false);
        _showError(
          bilingual(context, 'Error picking image: $e', 'تصویر منتخب کرنے میں خرابی: $e'),
        );
      }
    }
  }

  void _showImageSourceModal() {
    final isUrdu = Localizations.localeOf(context).languageCode == 'ur';
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isUrdu ? 'تصویر کا انتخاب کریں' : 'Add Photo of the Problem',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE0F2FE),
                  child: Icon(Icons.camera_alt, color: Color(0xFF0284C7)),
                ),
                title: Text(isUrdu ? 'کیمرہ استعمال کریں' : 'Take Photo (Camera)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFDCFCE7),
                  child: Icon(Icons.photo_library, color: Color(0xFF16A34A)),
                ),
                title: Text(isUrdu ? 'گیلری سے منتخب کریں' : 'Choose from Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickTime() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final current = _preferredAt;
    final lastDate = DateTime(
      today.year,
      today.month,
      today.day + VisitDraft.schedulingDays,
    );
    final selectedDay = DateUtils.dateOnly(current ?? today);
    final day = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: lastDate,
      initialDate: selectedDay.isBefore(today) || selectedDay.isAfter(lastDate)
          ? today
          : selectedDay,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        current ?? DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    if (time == null || !mounted) return;
    final preferred = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      _preferredAt = preferred;
      _timeError = VisitDraft.validTime(preferred, DateTime.now())
          ? null
          : bilingual(
              context,
              'Choose a time in the future.',
              'مستقبل کا وقت منتخب کریں۔',
            );
    });
  }

  Future<void> _submit() async {
    if (_sending || !widget.worker.canRequestVisit) return;
    final validForm = _form.currentState?.validate() ?? false;
    final time = _preferredAt;
    if (time == null || !VisitDraft.validTime(time, DateTime.now())) {
      setState(
        () => _timeError = bilingual(
          context,
          'Choose a future date and time.',
          'مستقبل کی تاریخ اور وقت منتخب کریں۔',
        ),
      );
      return;
    }
    if (!validForm) return;

    FocusScope.of(context).unfocus();
    setState(() => _sending = true);

    try {
      await widget.repository.requestVisit(
        workerId: widget.worker.id!,
        draft: VisitDraft(
          address: _address.text.trim(),
          preferredAt: time,
          note: _note.text,
          latitude: _selectedLatLng?.latitude,
          longitude: _selectedLatLng?.longitude,
          imageUrl: _uploadedImages.isNotEmpty ? _uploadedImages.first : null,
          imageUrls: _uploadedImages,
          visitFee: kVisitFeePkr,
          paymentMethod: _paymentMethod,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bilingual(
              context,
              'Visit request sent. Wait for the worker to confirm.',
              'معائنے کی درخواست بھیج دی گئی ہے۔ ورکر کی تصدیق کا انتظار کریں۔',
            ),
          ),
          backgroundColor: const Color(0xFF0D9488),
        ),
      );
      Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.visits,
        (_) => false,
      );
    } on VisitException catch (error) {
      if (mounted) _showError(visitErrorMessage(context, error));
    } catch (_) {
      if (mounted) {
        _showError(
          bilingual(
            context,
            'Could not send the visit request. Please try again.',
            'معائنے کی درخواست نہیں بھیجی جا سکی۔ دوبارہ کوشش کریں۔',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final worker = widget.worker;
    final isUrdu = AppScope.of(context).isUrdu;

    return MzScaffold(
      title: bilingual(context, 'Request a Visit', 'معائنے کی درخواست'),
      showBottomNav: false,
      enableExitPopScope: false,
      child: PopScope(
        canPop: !_sending,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF006B5E),
                  child: Icon(Icons.person_outline, color: Colors.white),
                ),
                title: Text(worker.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                subtitle: Text(worker.categoryLabel(isUrdu)),
              ),
              Card(
                elevation: 0,
                color: const Color(0xFFF0FDFA),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: const Color(0xFF0D9488).withValues(alpha: 0.25)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.payments_outlined, color: Color(0xFF0D9488)),
                  title: Text(
                    bilingual(
                      context,
                      'Visit Fee: Rs. ${kVisitFeePkr.toInt()}',
                      'معائنے کی فیس: ${kVisitFeePkr.toInt()} روپے',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                  ),
                  subtitle: Text(
                    bilingual(
                      context,
                      'Fixed Rs. ${kVisitFeePkr.toInt()} inspection visit fee applies to all workers.',
                      'تمام ورکرز کے لیے معائنے کی مقررہ فیس ${kVisitFeePkr.toInt()} روپے ہے۔',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (!worker.canRequestVisit) ...[
                const SizedBox(height: 10),
                Card(
                  elevation: 0,
                  color: const Color(0xFFFEF3C7),
                  child: ListTile(
                    leading: const Icon(Icons.wifi_off, color: Color(0xFFD97706)),
                    title: Text(
                      bilingual(
                        context,
                        'Worker is currently offline or unavailable',
                        'ورکر اس وقت آف لائن یا دستیاب نہیں ہے',
                      ),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                bilingual(context, 'Visit Payment Method', 'ادائیگی کا طریقہ'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      selected: _paymentMethod == 'Cash',
                      onSelected: _sending
                          ? null
                          : (_) => setState(() => _paymentMethod = 'Cash'),
                      avatar: const Icon(Icons.money, size: 18),
                      label: Text(
                        bilingual(context, 'Cash (Rs. 500)', 'نقد (500 روپے)'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      selected: _paymentMethod == 'Safepay',
                      onSelected: _sending
                          ? null
                          : (_) => setState(() => _paymentMethod = 'Safepay'),
                      avatar: const Icon(Icons.credit_card, size: 18),
                      label: Text(
                        bilingual(context, 'Safepay (Rs. 500)', 'سیف پے (500 روپے)'),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // ── Map Loading & Location Selection Methodology ──
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    bilingual(context, 'Visit address', 'معائنے کا پتہ'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  if (_selectedLatLng != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.check_circle, size: 12, color: Color(0xFF0D9488)),
                          const SizedBox(width: 4),
                          Text(
                            bilingual(context, 'Map Pinned', 'نقشہ منتخب'),
                            style: const TextStyle(fontSize: 11, color: Color(0xFF0D9488), fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),

              // Map & GPS Buttons Row
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sending ? null : _openMapPicker,
                      icon: const Icon(Icons.map_outlined, size: 18),
                      label: Text(
                        bilingual(context, 'Select on Map', 'نقشے پر منتخب کریں'),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF006B5E),
                        side: const BorderSide(color: Color(0xFF006B5E)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _sending || _isLocatingGps ? null : _useCurrentGps,
                      icon: _isLocatingGps
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF006B5E)),
                            )
                          : const Icon(Icons.my_location, size: 18),
                      label: Text(
                        bilingual(context, 'Current GPS', 'موجودہ لوکیشن'),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF006B5E).withValues(alpha: 0.12),
                        foregroundColor: const Color(0xFF006B5E),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Address input field (supports manual input, auto-filled by Map or GPS)
              TextFormField(
                controller: _address,
                enabled: !_sending,
                decoration: InputDecoration(
                  labelText: bilingual(
                    context,
                    'Visit address',
                    'معائنے کا پتہ',
                  ),
                  hintText: bilingual(
                    context,
                    'House, street, area and city',
                    'مکان، گلی، علاقہ اور شہر',
                  ),
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.edit_location_alt, color: Color(0xFF006B5E)),
                    tooltip: bilingual(context, 'Select on Map', 'نقشے پر منتخب کریں'),
                    onPressed: _sending ? null : _openMapPicker,
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                maxLength: VisitDraft.maxAddressLength,
                maxLines: 2,
                validator: (value) => VisitDraft.validAddress(value ?? '')
                    ? null
                    : bilingual(
                        context,
                        'Enter the address for the visit.',
                        'معائنے کے لیے پتہ درج کریں۔',
                      ),
              ),

              const SizedBox(height: 12),

              // ── Date & Time Selector ──
              OutlinedButton.icon(
                onPressed: _sending ? null : _pickTime,
                icon: const Icon(Icons.calendar_today_outlined, color: Color(0xFF006B5E)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  side: BorderSide(
                    color: _timeError != null ? Theme.of(context).colorScheme.error : Colors.grey.shade400,
                  ),
                ),
                label: Text(
                  _preferredAt == null
                      ? bilingual(
                          context,
                          'Choose preferred date & time',
                          'مطلوبہ تاریخ اور وقت منتخب کریں',
                        )
                      : formatVisitTime(context, _preferredAt!),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: _preferredAt != null ? FontWeight.bold : FontWeight.normal,
                    color: _preferredAt != null ? const Color(0xFF1E293B) : Colors.grey.shade700,
                  ),
                ),
              ),
              if (_timeError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 12),
                  child: Text(
                    _timeError!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
                  ),
                ),

              const SizedBox(height: 16),

              // ── Note for the worker ──
              TextFormField(
                controller: _note,
                enabled: !_sending,
                decoration: InputDecoration(
                  labelText: bilingual(
                    context,
                    'Note for the worker (optional)',
                    'ورکر کے لیے نوٹ (اختیاری)',
                  ),
                  hintText: bilingual(
                    context,
                    'For example, water is leaking under the sink',
                    'مثال: سنک کے نیچے پانی ٹپک رہا ہے',
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                maxLength: VisitDraft.maxNoteLength,
                minLines: 2,
                maxLines: 4,
              ),

              const SizedBox(height: 12),

              // ── Cloudinary Picture Input Section ──
              Text(
                bilingual(context, 'Attach Problem Photos (Optional)', 'مسئلے کی تصویر شامل کریں (اختیاری)'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 4),
              Text(
                bilingual(
                  context,
                  'Adding photos helps the worker bring the right spare parts & tools.',
                  'تصویر منسلک کرنے سے ورکر کو مناسب سامان اور اوزار لانے میں مدد ملتی ہے۔',
                ),
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 10),

              // Photos List & Upload Button
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // Uploaded Photos Previews
                    ..._uploadedImages.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final url = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 86,
                              height: 86,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF006B5E), width: 1.5),
                                image: DecorationImage(
                                  image: NetworkImage(url),
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            Positioned(
                              top: -6,
                              right: -6,
                              child: GestureDetector(
                                onTap: _sending
                                    ? null
                                    : () {
                                        setState(() {
                                          _uploadedImages.removeAt(idx);
                                        });
                                      },
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.close, size: 14, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),

                    // Upload in Progress Indicator
                    if (_isUploadingImage)
                      Container(
                        width: 86,
                        height: 86,
                        margin: const EdgeInsets.only(right: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF006B5E)),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              bilingual(context, 'Uploading...', 'اپ لوڈ ہو رہا ہے...'),
                              style: const TextStyle(fontSize: 10, color: Color(0xFF006B5E)),
                            ),
                          ],
                        ),
                      ),

                    // Add Photo Button
                    if (_uploadedImages.length < 3 && !_isUploadingImage)
                      InkWell(
                        onTap: _sending ? null : _showImageSourceModal,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 86,
                          height: 86,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF006B5E).withValues(alpha: 0.5),
                              style: BorderStyle.solid,
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.add_a_photo_outlined, color: Color(0xFF006B5E), size: 26),
                              const SizedBox(height: 4),
                              Text(
                                bilingual(context, 'Add Photo', 'تصویر شامل کریں'),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF006B5E),
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // ── Submit Button ──
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _sending || !worker.canRequestVisit ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF006B5E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(
                    bilingual(
                      context,
                      'Send Visit Request · Rs. ${kVisitFeePkr.toInt()}',
                      'معائنے کی درخواست بھیجیں · ${kVisitFeePkr.toInt()} روپے',
                    ),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    ),
  );
}
}

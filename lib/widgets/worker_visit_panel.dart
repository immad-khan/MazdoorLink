import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../screens/mazdoor_flow.dart' show AppRoutes, bilingual;

class WorkerVisitPanel extends StatefulWidget {
  const WorkerVisitPanel({super.key});

  @override
  State<WorkerVisitPanel> createState() => _WorkerVisitPanelState();
}

class _WorkerVisitPanelState extends State<WorkerVisitPanel> {
  late final _uid = FirebaseAuth.instance.currentUser?.uid;
  late final _user = _uid == null
      ? null
      : FirebaseFirestore.instance.collection('users').doc(_uid);
  late final _profile = _user?.snapshots();
  late final _pendingVisits = _uid == null
      ? null
      : FirebaseFirestore.instance
          .collection('visit_requests')
          .where('workerId', isEqualTo: _uid)
          .snapshots()
          .map(
            (snap) => snap.docs
                .where((d) => (d.data()['status']?.toString() ?? '') == 'requested')
                .length,
          );
  bool _saving = false;

  Future<void> _setAvailable(bool acceptsVisits) async {
    final user = _user;
    if (_saving || user == null) return;
    setState(() => _saving = true);
    try {
      await user.update({'acceptsVisits': acceptsVisits});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bilingual(
                context,
                'Could not update visit availability.',
                'معائنے کے لیے دستیابی تبدیل نہیں ہو سکی۔',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        ListTile(
          leading: const Icon(Icons.event_available_outlined),
          title: Text(
            bilingual(context, 'Visit Requests', 'معائنے کی درخواستیں'),
          ),
          subtitle: Text(
            bilingual(
              context,
              'Accept, decline or complete Rs. 500 inspection visits',
              '500 روپے کی معائنہ درخواستیں قبول، رد یا مکمل کریں',
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_pendingVisits != null)
                StreamBuilder<int>(
                  stream: _pendingVisits,
                  builder: (context, snap) {
                    final count = snap.data ?? 0;
                    if (count <= 0) return const SizedBox.shrink();
                    return Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    );
                  },
                ),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () => Navigator.pushNamed(context, AppRoutes.visits),
        ),
        const Divider(height: 1),
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _profile,
          builder: (context, snapshot) {
            final data = snapshot.data?.data();
            return SwitchListTile(
              value: data != null && canReceiveVisits(data),
              onChanged: _saving || data == null || !isApprovedWorker(data)
                  ? null
                  : _setAvailable,
              title: Text(
                bilingual(
                  context,
                  'Accept new visit requests',
                  'معائنے کی نئی درخواستیں وصول کریں',
                ),
              ),
              subtitle: Text(
                bilingual(
                  context,
                  'Stay online to appear within 10 km search and receive Rs. 500 visit requests.',
                  '10 کلومیٹر سرچ میں آنے اور 500 روپے کی معائنہ درخواستیں لینے کے لیے آن لائن رہیں۔',
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
}

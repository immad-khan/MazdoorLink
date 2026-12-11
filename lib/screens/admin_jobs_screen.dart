import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../data/mock_data.dart' show kVisitFeePkr;

class JobsTab extends StatefulWidget {
  const JobsTab({super.key});

  @override
  State<JobsTab> createState() => _JobsTabState();
}

class _JobsTabState extends State<JobsTab> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5FA),
        appBar: AppBar(
          title: const Text('Jobs', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          backgroundColor: const Color(0xFF006B5E),
          automaticallyImplyLeading: false,
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Color(0xFFFFC107),
            tabs: [
              Tab(text: 'Ongoing'),
              Tab(text: 'Scheduled'),
              Tab(text: 'Completed'),
              Tab(text: 'Cancelled'),
            ],
          ),
        ),
        body: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('jobs')
              .orderBy('createdAt', descending: true)
              .snapshots(),
          builder: (context, snapshot) {
            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('visit_requests')
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, visitsSnap) {
                if (snapshot.hasError) {
                  return const Center(child: Text('Error loading jobs'));
                }
                if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final allItems = <Map<String, dynamic>>[
                  for (final doc in snapshot.data?.docs ?? const [])
                    doc.data() as Map<String, dynamic>,
                  for (final doc in visitsSnap.data?.docs ?? const [])
                    () {
                      final raw = doc.data() as Map<String, dynamic>;
                      final fee = (raw['visitFee'] as num?)?.toDouble() ?? kVisitFeePkr;
                      final cat = raw['categoryKey']?.toString() ?? '';
                      return <String, dynamic>{
                        ...raw,
                        'descriptionEn': cat.isEmpty
                            ? 'Inspection Visit'
                            : 'Inspection Visit (${cat[0].toUpperCase()}${cat.substring(1)})',
                        'price': fee,
                      };
                    }(),
                ];

                allItems.sort((a, b) {
                  final aTs = a['createdAt'] as Timestamp?;
                  final bTs = b['createdAt'] as Timestamp?;
                  if (aTs == null && bTs == null) return 0;
                  if (aTs == null) return 1;
                  if (bTs == null) return -1;
                  return bTs.compareTo(aTs);
                });

                final ongoingJobs = allItems.where((data) {
                  final st = data['status']?.toString();
                  return st != 'completed' &&
                      st != 'scheduled' &&
                      st != 'expired' &&
                      st != 'rejected' &&
                      st != 'declined' &&
                      st != 'cancelled' &&
                      st != 'arrival_declined';
                }).toList();
                final scheduledJobs = allItems.where((data) {
                  return data['status'] == 'scheduled';
                }).toList();
                final completedJobs = allItems.where((data) {
                  return data['status'] == 'completed';
                }).toList();
                final cancelledJobs = allItems.where((data) {
                  final st = data['status']?.toString();
                  return st == 'cancelled' ||
                      st == 'expired' ||
                      st == 'rejected' ||
                      st == 'declined' ||
                      st == 'arrival_declined';
                }).toList();

                return TabBarView(
                  children: [
                    _buildJobsList(context, ongoingJobs),
                    _buildJobsList(context, scheduledJobs),
                    _buildJobsList(context, completedJobs),
                    _buildJobsList(context, cancelledJobs),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildJobsList(BuildContext context, List<Map<String, dynamic>> docs) {
    if (docs.isEmpty) {
      return const Center(child: Text('No jobs found.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: docs.length,
      itemBuilder: (context, index) {
        final job = docs[index];
        final status = job['status']?.toString() ?? '';
        final isCompleted = status == 'completed';
        final isScheduled = status == 'scheduled';
        final isCancelled = status == 'cancelled' || status == 'rejected' || status == 'declined' || status == 'arrival_declined';
        final title = job['descriptionEn']?.toString() ?? job['descriptionUr']?.toString() ?? 'Service';
        final worker = job['workerName']?.toString() ?? 'Unknown';
        final customer = job['customerName']?.toString() ?? 'Unknown';
        final price = (job['price'] as num?)?.toDouble() ?? 0;
        final timestamp = job['createdAt'] as Timestamp?;
        final date = timestamp != null
            ? '${timestamp.toDate().day} ${_monthName(timestamp.toDate().month)} ${timestamp.toDate().year}'
            : 'N/A';
        final scheduledRaw = job['scheduledReminderAt'];
        final scheduledDate = scheduledRaw is Timestamp ? scheduledRaw.toDate() : null;
        final scheduledStr = scheduledDate != null
            ? '\nScheduled: ${scheduledDate.day} ${_monthName(scheduledDate.month)} at ${scheduledDate.hour.toString().padLeft(2, '0')}:${scheduledDate.minute.toString().padLeft(2, '0')}'
            : '';
        final cancelReason = job['cancelReason']?.toString();
        final cancelStr = isCancelled && cancelReason != null && cancelReason.isNotEmpty
            ? '\nReason: $cancelReason'
            : '';

        final badgeColor = isCompleted
            ? Colors.green
            : isScheduled
                ? Colors.amber.shade800
                : isCancelled
                    ? Colors.red
                    : Colors.orange;
        final badgeBg = isCompleted
            ? Colors.green.shade100
            : isScheduled
                ? Colors.amber.shade100
                : isCancelled
                    ? Colors.red.shade100
                    : Colors.orange.shade100;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))],
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: badgeBg,
              child: Icon(
                isCompleted
                    ? Icons.check_circle
                    : isScheduled
                        ? Icons.calendar_month
                        : isCancelled
                            ? Icons.cancel
                            : Icons.handyman,
                color: badgeColor,
              ),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Worker: $worker • Customer: $customer\nDate: $date$scheduledStr$cancelStr'),
            isThreeLine: true,
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Rs. ${price.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                Text(_statusLabel(status), style: TextStyle(
                  color: badgeColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                )),
              ],
            ),
            onTap: () => _showJobDetails(context, job, price),
          ),
        );
      },
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'completed': return 'Completed';
      case 'accepted': return 'Ongoing';
      case 'requested': return 'Requested';
      case 'scheduled': return 'Scheduled';
      case 'pending': return 'Pending';
      case 'rejected': return 'Rejected';
      case 'declined': return 'Declined';
      case 'cancelled': return 'Cancelled';
      case 'arrival_declined': return 'Arrival Declined';
      default: return status;
    }
  }

  String _monthName(int month) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[month - 1];
  }

  void _showJobDetails(BuildContext context, Map<String, dynamic> job, double price) {
    final penaltyController = TextEditingController();
    final title = job['descriptionEn']?.toString() ?? job['descriptionUr']?.toString() ?? 'Service';
    final worker = job['workerName']?.toString() ?? 'Unknown';
    final customer = job['customerName']?.toString() ?? 'Unknown';
    final status = job['status']?.toString() ?? '';
    final isCompleted = status == 'completed';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Job Details: $title', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Text('Worker: $worker', style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 4),
            Text('Customer: $customer', style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 4),
            Text('Status: ${_statusLabel(status)}', style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 4),
            Text('Amount: Rs. ${price.toStringAsFixed(0)}', style: const TextStyle(fontSize: 16)),
            const Divider(height: 32),
            if (isCompleted) ...[
              const Text('Add Penalty (Optional)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => penaltyController.text = (price * 0.05).toStringAsFixed(0),
                      child: const Text('5%'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => penaltyController.text = (price * 0.10).toStringAsFixed(0),
                      child: const Text('10%'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: penaltyController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Custom Penalty Amount (PKR)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Penalty of Rs. ${penaltyController.text} applied to $worker')));
                  },
                  child: const Text('Apply Penalty'),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                  },
                  child: const Text('Close'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


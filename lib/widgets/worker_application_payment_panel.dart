import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/worker_application_payment.dart';

class WorkerApplicationPaymentPanel extends StatelessWidget {
  const WorkerApplicationPaymentPanel({
    super.key,
    required this.isUrdu,
    required this.onPickReceipt,
    this.receiptBytes,
    this.existingReceiptUrl,
    this.errorText,
    this.onRemoveReceipt,
  });

  final bool isUrdu;
  final VoidCallback onPickReceipt;
  final Uint8List? receiptBytes;
  final String? existingReceiptUrl;
  final String? errorText;
  final VoidCallback? onRemoveReceipt;

  String _text(String english, String urdu) => isUrdu ? urdu : english;

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF64748B),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Directionality(
          textDirection: TextDirection.ltr,
          child: SelectableText(
            value,
            style: const TextStyle(
              color: Color(0xFF1E293B),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final existingUrl = existingReceiptUrl?.trim() ?? '';
    final hasReceipt = receiptBytes != null || existingUrl.isNotEmpty;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 12),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: errorText == null
              ? const Color(0xFF99F6E4)
              : const Color(0xFFEF4444),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.account_balance_wallet_outlined,
                  color: Color(0xFF0D9488),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _text('Worker application fee', 'ورکر درخواست کی فیس'),
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  _text('PKR ${WorkerApplicationPaymentDetails.amountPkr}', '500 روپے'),
                  style: const TextStyle(
                    color: Color(0xFF0D9488),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _text(
                'Transfer the one-time fee, then upload a screenshot of the successful payment. Admin will review the receipt with your application.',
                'ایک بار کی فیس منتقل کریں، پھر کامیاب ادائیگی کا اسکرین شاٹ اپ لوڈ کریں۔ ایڈمن رسید کو آپ کی درخواست کے ساتھ دیکھے گا۔',
              ),
              style: const TextStyle(
                color: Color(0xFF475569),
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Container(
                width: 208,
                height: 208,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset(
                  WorkerApplicationPaymentDetails.qrAssetPath,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(
                      Icons.qr_code_2,
                      size: 80,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            _detail(
              _text('Bank', 'بینک'),
              WorkerApplicationPaymentDetails.bankName,
            ),
            _detail(
              _text('Account name', 'اکاؤنٹ کا نام'),
              WorkerApplicationPaymentDetails.accountName,
            ),
            _detail(
              _text('Account number', 'اکاؤنٹ نمبر'),
              WorkerApplicationPaymentDetails.accountNumber,
            ),
            _detail(
              _text('IBAN', 'آئی بین'),
              WorkerApplicationPaymentDetails.iban,
            ),
            const Divider(height: 20),
            Text(
              _text('Payment screenshot (required)', 'ادائیگی کا اسکرین شاٹ (لازمی)'),
              style: const TextStyle(
                color: Color(0xFF1E293B),
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            if (hasReceipt) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: double.infinity,
                  height: 190,
                  child: receiptBytes != null
                      ? Image.memory(receiptBytes!, fit: BoxFit.contain)
                      : Image.network(
                          existingUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Center(
                            child: Text(
                              _text('Saved receipt selected', 'محفوظ شدہ رسید منتخب ہے'),
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: onPickReceipt,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(_text('Change screenshot', 'اسکرین شاٹ تبدیل کریں')),
                  ),
                  if (onRemoveReceipt != null)
                    IconButton(
                      tooltip: _text('Remove screenshot', 'اسکرین شاٹ ہٹائیں'),
                      onPressed: onRemoveReceipt,
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    ),
                ],
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onPickReceipt,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(_text('Upload payment screenshot', 'ادائیگی کا اسکرین شاٹ اپ لوڈ کریں')),
                ),
              ),
            if (errorText != null) ...[
              const SizedBox(height: 4),
              Text(
                errorText!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

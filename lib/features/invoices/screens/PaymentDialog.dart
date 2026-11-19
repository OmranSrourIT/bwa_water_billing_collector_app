import 'dart:ui';
import 'package:bwa_water_billing_collector_app/core/Serivces/minesec_service.dart'; 
import 'package:bwa_water_billing_collector_app/features/Payment/model/pos_payment_models.dart';
import 'package:bwa_water_billing_collector_app/features/Payment/providers/pos_payment_provider.dart'; 
import 'package:bwa_water_billing_collector_app/core/widgets/app_alert.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/parseError.dart' show parseError;
import 'package:bwa_water_billing_collector_app/features/Payment/debuggeingPayment/screen/payment_debug_screen.dart';
import 'package:bwa_water_billing_collector_app/features/Payment/debuggeingPayment/service/payment_debug_service.dart';
import 'package:bwa_water_billing_collector_app/features/Payment/model/payment_request_model.dart';
import 'package:bwa_water_billing_collector_app/features/Payment/providers/paymentProvider.dart'; 
import 'package:bwa_water_billing_collector_app/features/invoices/providers/invoiceDetails_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/invoice_provider.dart'; 
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'dart:ui' as ui;
enum PaymentTestScenario {
  realPayment,
  success,
  insufficientBalance,
  expiredCard,
  cancelled,
  noResponse,
  deviceError,
}

class PaymentDialog extends ConsumerStatefulWidget {
  final String Invoicenumber;
  final String paymentReference;
  final double amount;
  final String batchId;

  final String subscriberName;
  final String accountNumber; 
  final String? meterNumber;
  final String? subscriptionType;

  final void Function(
    bool success,
    Map<String, dynamic> data,
    String invoiceStatus,
  )?
  onPaymentFinished;

  const PaymentDialog({
    super.key,
    required this.Invoicenumber,
    required this.paymentReference,
    required this.amount,
    required this.batchId,
    required this.subscriberName,
    required this.accountNumber,
  
    this.meterNumber,
    this.subscriptionType,
    this.onPaymentFinished,
  });

  @override
  ConsumerState<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends ConsumerState<PaymentDialog> {
  bool isProcessing = false;
  Map<String, dynamic>? paymentResult;

  double? previousReading;
  double? currentReading;
  bool isLoadingInvoice = false;
  bool _paymentResultHandled = false;
  String? meterNumber;

 
 
  @override
  void initState() {
    super.initState();
    MineSecService.init(_onPaymentResult);
    _loadInvoice();
  }

  Future<void> _loadInvoice() async {
    setState(() => isLoadingInvoice = true);

    try {
      final invoiceDetails = await ref.read(
        invoiceDetailProvider(widget.Invoicenumber).future,
      );

      if (!mounted) return;

      setState(() {
        previousReading = invoiceDetails.previousReading;
        currentReading = invoiceDetails.currentReading;
        meterNumber = invoiceDetails.waterMeterSerialNo ?? '';
        isLoadingInvoice = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoadingInvoice = false);
    }
  }

  Future<void> _onPaymentResult(String status, dynamic data) async {
    // منع استقبال نفس callback أكثر من مرة
    if (_paymentResultHandled) {
      debugPrint('[PAYMENT] Duplicate payment result ignored');
      return;
    }

    _paymentResultHandled = true;

    final resultData = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{"raw": data?.toString() ?? ""};

    final normalizedStatus = status.toLowerCase();

    PaymentDebugService.addEvent(
      title: "Payment Response",
      description: resultData.toString(),
    );

    PaymentDebugService.finish(
      success: normalizedStatus == "success",
      response: resultData,
    );

    // =====================================================
    // أولًا: الدفع مرفوض أو فشل من جهاز POS
    // =====================================================
    if (normalizedStatus != "success") {
      await _releaseInvoiceSafely();

      if (!mounted) {
        return;
      }

      setState(() {
        isProcessing = false;
      });

      Navigator.of(context).pop();

      widget.onPaymentFinished?.call(false, resultData, "");

      return;
    }

    try {
      final paymentResponse = await ref.read(
        paymentProvider(
          PaymentRequest(
            invoiceNo: widget.Invoicenumber,
            tranId: resultData["tranId"]?.toString() ?? "",
            trace: resultData["trace"]?.toString() ?? "",
            rrn: resultData["rrn"]?.toString() ?? "",
            tranType: resultData["tranType"]?.toString() ?? "",
            tranStatus: resultData["tranStatus"]?.toString() ?? "",
            approvalCode: resultData["approvalCode"]?.toString() ?? "",
            paymentMethod: resultData["paymentMethod"]?.toString() ?? "",
            entryMode: resultData["entryMode"]?.toString() ?? "",
            maskedAccount: resultData["maskedAccount"]?.toString() ?? "",
            cvmPerformed: resultData["cvmPerformed"]?.toString() ?? "",
            acqMid: resultData["acqMid"]?.toString() ?? "",
            acqTid: resultData["acqTid"]?.toString() ?? "",
            posMessageId: resultData["posMessageId"]?.toString() ?? "",
            mchAddress: resultData["mchAddress"]?.toString() ?? "",
            mchName: resultData["mchName"]?.toString() ?? "",
            totalAmount:
                double.tryParse(resultData["totalAmount"]?.toString() ?? "") ??
                widget.amount,
            createByName: resultData["createByName"]?.toString() ?? "",
            createdAt:
                resultData["createdAt"]?.toString() ??
                paymentDate.toIso8601String(),
            updatedAt:
                resultData["updatedAt"]?.toString() ??
                paymentDate.toIso8601String(),
            amount: widget.amount,
            description: "Payment from POS",
          ),
        ).future,
      );

      if (!paymentResponse.isSuccess) {
        throw Exception(
          paymentResponse.arMessage.isNotEmpty
              ? paymentResponse.arMessage
              : "تعذر حفظ عملية الدفع",
        );
      }

      if (!mounted) {
        return;
      }

      // تحديث الحالة المحلية بدون انتظار
      ref.invalidate(invoiceDetailProvider(widget.Invoicenumber));

      ref.invalidate(invoicesProvider(widget.batchId));

      setState(() {
        isProcessing = false;
      });

      // حفظ callback قبل إغلاق النافذة
      final onPaymentFinished = widget.onPaymentFinished;

      // إغلاق نافذة تأكيد الدفع فوراً
      Navigator.of(context).pop();

      // فتح PaymentResultDialog مباشرة
      onPaymentFinished?.call(true, resultData, "COL");
      // _releaseInvoiceSafely();
    } catch (e, stack) {
      debugPrint("[PAYMENT SAVE ERROR] $e");
      debugPrint("$stack"); 
      final statusResponse = await _checkUnknownPayment(); 
      if (!mounted) {
        return;
      }

      setState(() {
        isProcessing = false;
      });

      final bool isPaid = statusResponse?.isPaid == true;

      if (statusResponse == null) {
        AppPopupAlert.show(
          context,
          message: "تعذر الاتصال بخدمة التحقق من حالة الدفع.",
          isError: true,
        );

        _paymentResultHandled = false;
        return;
      }

      final message = statusResponse.arMessage;

      AppPopupAlert.show(context, message: message, isError: !isPaid);
      // السماح بإعادة المحاولة إذا لم نستطع تثبيت النتيجة.
      _paymentResultHandled = false;
    }
  }

  Future<void> _releaseInvoiceSafely() async {
    try {
      final response = await ref
          .read(posPaymentRepositoryProvider)
          .releaseInvoice(invoiceNo: widget.Invoicenumber);

      if (!response.isSuccess) {
        debugPrint(
          '[POS] Failed to release invoice. '
          'Status: ${response.statusCode}, '
          'Message: ${response.message}',
        );
      }
    } catch (e, stack) {
      // لا نغيّر نتيجة الدفع بسبب فشل عكس الفلاج.
      debugPrint('[POS] Release invoice exception: $e');
      debugPrint('$stack');
    }
  }

  Future<PaymentStatusCheckResponse?> _checkUnknownPayment() async {
    try {
      return await ref
          .read(posPaymentRepositoryProvider)
          .checkPayment(invoiceNo: widget.Invoicenumber);
    } catch (e, stack) {
      debugPrint('[PAYMENT] Check payment status exception: $e');
      debugPrint('$stack');

      return null;
    }
  }

  

  Future<void> _startReservedPayment() async {
    if (isProcessing || _paymentResultHandled) {
      return;
    }

    if (!mounted) return;

    setState(() {
      isProcessing = true;
      _paymentResultHandled = false;
    });

    bool reservedByCurrentAttempt = false;

    try {
      // =====================================================
      // 1. فحص حالة الفاتورة قبل إنشاء حجز جديد
      // =====================================================
      final invoiceDetails = await ref.refresh(
        invoiceDetailProvider(widget.Invoicenumber).future,
      );

      final isAlreadySentToPos = invoiceDetails.payment?.isSentToPos == true;

      PaymentDebugService.addEvent(
        title: 'Checking existing POS payment state',
        description: 'IsSentToPOS: $isAlreadySentToPos',
      );

      // =====================================================
      // 2. توجد عملية دفع سابقة قيد المعالجة
      // =====================================================
      if (isAlreadySentToPos) {
        final statusResponse = await _checkUnknownPayment();

        if (statusResponse == null) {
          if (!mounted) return;

          setState(() {
            isProcessing = false;
          });

          // لا يوجد API response حتى نعرض رسالته
          AppPopupAlert.show(
            context,
            message: parseError(
              Exception('CheckPaymentStatus returned no response'),
            ),
            isError: true,
          );

          return;
        }

        final apiMessage = statusResponse.arMessage.trim().isNotEmpty
            ? statusResponse.arMessage.trim()
            : statusResponse.enMessage.trim();

        PaymentDebugService.addEvent(
          title: 'Previous POS payment status',
          description:
              'IsPaid: ${statusResponse.isPaid}, '
              'IsVerified: ${statusResponse.isVerified}, '
              'Message: $apiMessage',
        );

        // =====================================================
        // 3. العملية السابقة ناجحة
        // =====================================================
        if (statusResponse.isPaid) {
          if (!mounted) return;

          setState(() {
            isProcessing = false;
          });

          ref.invalidate(invoiceDetailProvider(widget.Invoicenumber));

          ref.invalidate(invoicesProvider(widget.batchId));

          AppPopupAlert.show(context, message: apiMessage, isError: false);

          return;
        }

        if (!statusResponse.isPaid) {
          PaymentDebugService.addEvent(
            title: 'Previous POS payment rejected',
            description: apiMessage,
          );

          if (!mounted) return;

          setState(() {
            isProcessing = false;
          });

          AppPopupAlert.show(context, message: apiMessage, isError: true);

          return;
        }
      }

      // =====================================================
      // 5. لا توجد عملية سابقة فعالة، ننشئ حجزاً جديداً
      // =====================================================
      final referenceId = 'BWA-${DateTime.now().millisecondsSinceEpoch}';

      final reserveResponse = await ref
          .read(posPaymentRepositoryProvider)
          .reserveInvoice(
            invoiceNo: widget.Invoicenumber,
            posReference: referenceId,
          );

      if (!reserveResponse.isSuccess || reserveResponse.isSentToPos != true) {
        throw Exception(reserveResponse.message.trim());
      }

      reservedByCurrentAttempt = true;

      PaymentDebugService.addEvent(
        title: 'POS invoice reserved',
        description:
            'Invoice: ${widget.Invoicenumber}, '
            'Reference: $referenceId',
      );

  
      PaymentDebugService.start(
        request: {
          'invoiceNumber': widget.Invoicenumber,
          'paymentReference': widget.paymentReference,
          'posReference': referenceId,
          'amount': widget.amount,
          'amountSent': widget.amount * 10,
          'batchId': widget.batchId,
          'paymentDate': paymentDate.toIso8601String(),
        },
      );

      await MineSecService.startPayment(
        amount: widget.amount * 10,
        referenceId: referenceId,
      );
    } catch (e, stack) {
      debugPrint('[PAYMENT START ERROR] $e');
      debugPrint('[PAYMENT START STACK] $stack');

      // لا تحرر إلا الحجز الذي أنشأته هذه المحاولة
      if (reservedByCurrentAttempt) {
        await _releaseInvoiceSafely();
      }

      if (!mounted) return;

      setState(() {
        isProcessing = false;
      });

      AppPopupAlert.show(context, message: parseError(e), isError: true);
    }
  }

  DateTime paymentDate = DateTime.now();

  String formatDate(DateTime date) {
    return "${date.day.toString().padLeft(2, '0')}/"
        "${date.month.toString().padLeft(2, '0')}/"
        "${date.year}";
  }
   
  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 650,
          maxHeight: MediaQuery.of(context).size.height * .82,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.95),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ================= HEADER =================
                  Container(
                    height: 56,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xff2F318B), Color(0xff27A9E1)],
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ),

                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            icon: Icon(Icons.bug_report, color: Colors.white),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const PaymentDebugScreen(),
                                ),
                              );
                            },
                          ),
                        ),

                        const Text(
                          "دفع الفاتورة",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ================= BODY (FIXED LAYOUT) =================
 // ================= BODY =================
Flexible(
  child: SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // عنوان التفاصيل
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xffEEF1FF),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                color: Color(0xff353A91),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "تفاصيل الفاتورة",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xff202124),
                    ),
                  ),
                  
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // بيانات الفاتورة
        isLoadingInvoice
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Color(0xff353A91),
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final cardWidth = (constraints.maxWidth - 10) / 2;
                  final meterValue = meterNumber?.trim() ?? '';

                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: cardWidth,
                        child: _InfoCard(
                          title: "اسم المشترك",
                          value: widget.subscriberName,
                          icon: Icons.person_outline_rounded,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _InfoCard(
                          title: "رقم الحساب",
                          value: widget.accountNumber,
                          icon: Icons.account_box_outlined,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _InfoCard(
                          title: "رقم الفاتورة",
                          value: widget.Invoicenumber,
                          icon: Icons.receipt_outlined,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _InfoCard(
                          title: "نوع التحصيل",
                          value: widget.subscriptionType!,
                          icon: Icons.category_outlined,
                        ),
                      ),
                      if (meterValue.isNotEmpty)
                        SizedBox(
                          width: cardWidth,
                          child: _InfoCard(
                            title: "رقم المقياس",
                            value: meterValue,
                            icon: Icons.speed_outlined,
                            highlighted: true,
                          ),
                        ),
                      SizedBox(
                        width: cardWidth,
                        child: _InfoCard(
                        title: "رقم الدفع المرجعي",   
                          value: widget.paymentReference,
                          icon: Icons.tag_rounded,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _InfoCard(
                          title: "تاريخ الدفع",
                          value: formatDate(paymentDate),
                          icon: Icons.calendar_today_outlined,
                        ),
                      ),
                    ],
                  );
                },
              ),

        const SizedBox(height: 16),

        // بطاقة المبلغ
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 16,
          ),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                Color(0xff128653),
                Color(0xff0B7047),
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xff0B7047).withOpacity(.18),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
         child: Row(
  children: [
    Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.14),
        borderRadius: BorderRadius.circular(13),
      ),
      child: const Icon(
        Icons.payments_outlined,
        color: Colors.white,
        size: 22,
      ),
    ),

    const SizedBox(width: 12),

    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            "المبلغ المطلوب",
            style: TextStyle(
              color: Colors.white.withOpacity(.90),
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),

          const SizedBox(height: 5),

          Directionality(
            textDirection: ui.TextDirection.rtl,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  NumberFormat('#,##0.000').format(widget.amount),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(width: 7),

                const Text(
                  "د.ع", 
                  style: TextStyle( 
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  ],
),

        ),

        const SizedBox(height: 12),

        // ملاحظة الدفع
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          decoration: BoxDecoration(
            color: Colors.amberAccent.withOpacity(.2),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: const Color(0xffE6EAF0),
            ),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: Color(0xff687386),
                size: 18,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  "يرجى التأكد من بيانات المشترك والمبلغ قبل تأكيد عملية الدفع.",
                  style: TextStyle(
                  
                    color: Color(0xff687386),
                    fontSize: 15,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  ),
),
                  // ================= FOOTER =================
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.6),
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(24),
                        bottomRight: Radius.circular(24),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text("إلغاء"),
                            style: ElevatedButton.styleFrom(
                              foregroundColor: Colors.black,
                              minimumSize: const Size.fromHeight(46),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: isProcessing
                                ? null
                                : _startReservedPayment,

                            icon: const Icon(Icons.payments),
                            label: const Text("تأكيد الدفع"),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xff0F9D58),
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                
                
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

 class _InfoCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final bool highlighted;

  const _InfoCard({
    required this.title,
    required this.value,
    required this.icon,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final cleanValue = value.trim();

    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: highlighted
            ? const Color(0xffF1FBF6)
            : const Color(0xffFFFFFF),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: highlighted
              ? const Color(0xffA9DCC1)
              : const Color(0xffE7EAF0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(.025),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 17,
            color: highlighted
                ? const Color(0xff168B55)
                : const Color(0xff737B8C),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff8A909B),
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  cleanValue.isEmpty ? "-" : cleanValue,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: highlighted
                        ? const Color(0xff126B42)
                        : const Color(0xff252A32),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

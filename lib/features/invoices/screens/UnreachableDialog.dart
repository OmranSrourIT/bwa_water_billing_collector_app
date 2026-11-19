import 'dart:ui';
import 'package:bwa_water_billing_collector_app/core/constants/AppColors.dart';
import 'package:bwa_water_billing_collector_app/core/utlis/connection_provider.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/BwaLoadingOverlay.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/app_alert.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/image_helper.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/parseError.dart';
import 'package:bwa_water_billing_collector_app/features/Printer%20VAN_GOLD/printer_service.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/FailureReasonRequestModel.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/invoiceDetails_model.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/location_request_model.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/failure_reason_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/field_failure_lookup_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/invoiceDetails_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/invoice_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/location_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/reading_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class UnreachableDialog extends ConsumerStatefulWidget {
  final String invoiceNumber;
  final String batchId;

  const UnreachableDialog({
    super.key,
    required this.invoiceNumber,
    required this.batchId,
  });

  @override
  ConsumerState<UnreachableDialog> createState() => _UnreachableDialogState();
}

class _UnreachableDialogState extends ConsumerState<UnreachableDialog> {
  final notesController = TextEditingController();

  String? selectedReasonCode;
  String? selectedReasonLabel;

  String? base64Image;
  String? invoiceStatus;
  bool isSaving = false;
  String getLookupValue(
    InvoiceInformationModel invoice,
    String lookupType,
    BuildContext context,
  ) {
    final item = invoice.lookup.firstWhere(
      (e) => e.lookupType == lookupType,
      orElse: () => LookupModel.empty(),
    );

    return item.code;
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.read(connectionProvider);
    final lookupReasons = ref.watch(
      fieldFailureLookupProvider("FieldFailureReason"),
    );
    final invoiceAsync = ref.watch(
      invoiceDetailProvider(widget.invoiceNumber.toString()),
    );

    final showCamera =
        selectedReasonCode == "DAM" || selectedReasonCode == "LCK";

    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return Stack(
      children: [
        Dialog(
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
                    color: Colors.white.withOpacity(.96),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    children: [
                      // ================= HEADER =================
                      Container(
                        height: 62,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xff2F318B), Color(0xff27A9E1)],
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: IconButton(
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(
                                  Icons.close,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const Text(
                              "تعذر التنفيذ",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),

                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // ================= INFO CARD =================
                              Container(
                                width: double.infinity,
                                padding: EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.red.withOpacity(.08),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: Colors.red.withOpacity(.15),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber,
                                      color: Colors.red,
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        "سيتم تسجيل حالة تعذر التنفيذ للفاتورة رقم ${widget.invoiceNumber} وإرسالها للمراجعة",
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 22),

                              // ================= REASON =================
                              const Text(
                                "سبب التعذر *",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),

                              const SizedBox(height: 8),
                              lookupReasons.when(
                                loading: () => const Center(
                                  child: CircularProgressIndicator(),
                                ),

                                error: (error, stack) {
                                  final errorInfo = parseErrorInfo(error);

                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (!context.mounted) return;

                                    AppPopupAlert.show(
                                      context,
                                      message: errorInfo.userMessage,
                                      technicalDetails: errorInfo.isSystemError
                                          ? errorInfo.technicalDetails
                                          : null,
                                      isError: true,
                                    );
                                  });

                                  return const SizedBox();
                                },

                                data: (data) {
                                  return invoiceAsync.when(
                                    loading: () => const Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                    error: (error, stack) {
                                      final errorInfo = parseErrorInfo(error);

                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (!context.mounted) return;

                                            Navigator.of(context).pop();

                                            AppPopupAlert.show(
                                              context,
                                              message: errorInfo.userMessage,
                                              technicalDetails:
                                                  errorInfo.isSystemError
                                                  ? errorInfo.technicalDetails
                                                  : null,
                                              isError: true,
                                            );
                                          });

                                      return const SizedBox.shrink();
                                    },
                                    data: (invoice) {
                                      final invoiceStatus = getLookupValue(
                                        invoice,
                                        "InvoiceStatus",
                                        context,
                                      );

                                      // فلترة الأسباب حسب حالة الفاتورة
                                      final filteredData = data.where((item) {
                                        final invoiceStatusValue = invoiceStatus
                                            .trim();

                                        switch (invoiceStatusValue) {
                                          case "ISS":
                                            return item.code == "CNA" ||
                                                item.code == "NTM" ||
                                                item.code == "DAM" ||
                                                item.code == "MST" ||
                                                item.code == "RPE" ||
                                                item.code == "ACR" ||
                                                item.code == "MNT" ||
                                                item.code == "OTH";

                                          case "RDY":
                                            return item.code == "CNA" ||
                                                item.code == "OTH" ||
                                                item.code == "INS" ||
                                                item.code == "ACR" ||
                                                item.code == "CNP";

                                          case "UNC":
                                            return item.code == "CNA" ||
                                                item.code == "CNP" ||
                                                item.code == "INS" ||
                                                item.code == "ACR" ||
                                                item.code == "OTH";

                                          case "UEX":
                                            return item.code == "CNA" ||
                                                item.code == "NTM" ||
                                                item.code == "DAM" ||
                                                item.code == "MST" ||
                                                item.code == "RPE" ||
                                                item.code == "ACR" ||
                                                item.code == "MNT" ||
                                                item.code == "OTH";

                                          default:
                                            return true;
                                        }
                                      }).toList();

                                      // ترتيب حسب Order
                                      filteredData.sort(
                                        (a, b) => a.order!.compareTo(b.order!),
                                      );

                                      return DropdownButtonFormField<String>(
                                        value: selectedReasonCode,

                                        isExpanded: true,

                                        icon: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: AppColors.primary
                                                .withOpacity(.1),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.keyboard_arrow_down_rounded,
                                            color: AppColors.primary,
                                          ),
                                        ),

                                        decoration: InputDecoration(
                                          filled: true,

                                          fillColor: Colors.white,

                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 16,
                                                vertical: 14,
                                              ),

                                          hintText: "اختر سبب التعذر",

                                          hintStyle: TextStyle(
                                            color: Colors.grey.shade500,
                                            fontSize: 14,
                                          ),

                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),

                                            borderSide: BorderSide(
                                              color: Colors.grey.shade200,
                                            ),
                                          ),

                                          focusedBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),

                                            borderSide: BorderSide(
                                              color: AppColors.primary,
                                              width: 1.5,
                                            ),
                                          ),

                                          errorBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),

                                            borderSide: const BorderSide(
                                              color: Colors.red,
                                            ),
                                          ),
                                        ),

                                        dropdownColor: Colors.white,

                                        borderRadius: BorderRadius.circular(16),

                                        items: filteredData.map((item) {
                                          return DropdownMenuItem<String>(
                                            value: item.code,

                                            child: Directionality(
                                              textDirection: isArabic
                                                  ? TextDirection.rtl
                                                  : TextDirection.ltr,

                                              child: Row(
                                                children: [
                                                  Container(
                                                    width: 34,
                                                    height: 34,

                                                    decoration: BoxDecoration(
                                                      color: AppColors.primary
                                                          .withOpacity(.1),

                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            10,
                                                          ),
                                                    ),

                                                    child: const Icon(
                                                      Icons
                                                          .report_problem_outlined,
                                                      size: 18,
                                                      color: AppColors.primary,
                                                    ),
                                                  ),

                                                  const SizedBox(width: 12),

                                                  Expanded(
                                                    child: Text(
                                                      isArabic
                                                          ? item.arDesc
                                                          : item.enDesc,

                                                      style: const TextStyle(
                                                        fontSize: 14,

                                                        fontWeight:
                                                            FontWeight.w600,

                                                        color: Colors.black87,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        }).toList(),

                                        onChanged: (value) {
                                          setState(() {
                                            selectedReasonCode = value;

                                            base64Image = null;
                                          });
                                        },
                                      );
                                    },
                                  );
                                },
                              ),

                              const SizedBox(height: 22),

                              // ================= NOTES =================
                              const Text(
                                "الملاحظات",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),

                              const SizedBox(height: 8),

                              TextField(
                                controller: notesController,
                                maxLines: 6,
                                decoration: InputDecoration(
                                  hintText: "اكتب تفاصيل إضافية...",
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 22),

                              // ================= ATTACH IMAGE =================
                              if (showCamera)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withOpacity(.06),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.blue.withOpacity(.15),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      const Icon(
                                        Icons.camera_alt,
                                        size: 40,
                                        color: Colors.blue,
                                      ),
                                      const SizedBox(height: 10),

                                      const Text("التقاط صورة إلزامي"),

                                      const SizedBox(height: 10),

                                      ElevatedButton.icon(
                                        onPressed: () async {
                                          final img =
                                              await ImageHelper.pickImageBase64();
                                          if (img != null) {
                                            setState(() {
                                              base64Image = img;
                                            });
                                          }
                                        },
                                        icon: const Icon(Icons.camera),
                                        label: const Text("فتح الكاميرا"),
                                      ),

                                      if (base64Image != null)
                                        const Padding(
                                          padding: EdgeInsets.only(top: 8),
                                          child: Text("✓ تم التقاط الصورة"),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

                      // ================= FOOTER =================
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(context),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(52),
                                ),
                                child: const Text("إلغاء"),
                              ),
                            ),

                            const SizedBox(width: 12),

                            Expanded(
                              flex: 2,
                              child: ElevatedButton.icon(
                                onPressed: isSaving
                                    ? null
                                    : () async {
                                        if (selectedReasonCode == null) {
                                          AppPopupAlert.show(
                                            context,
                                            message: "يجب اختيار سبب التعذر",
                                            isError: true,
                                          );
                                          return;
                                        }

                                        // if (notesController.text
                                        //     .trim()
                                        //     .isEmpty) {
                                        //   AppPopupAlert.show(
                                        //     context,
                                        //     message: "يجب كتابة ملاحظات",
                                        //     isError: true,
                                        //   );
                                        //   return;
                                        // }

                                        if (showCamera && base64Image == null) {
                                          AppPopupAlert.show(
                                            context,
                                            message: "يجب التقاط صورة",
                                            isError: true,
                                          );
                                          return;
                                        }

                                        setState(() {
                                          isSaving = true;
                                        });

                                        try {
                                          final invoice = await ref.refresh(
                                            invoiceDetailProvider(
                                              widget.invoiceNumber.toString(),
                                            ).future,
                                          );

                                          final currentStatus = getLookupValue(
                                            invoice,
                                            "InvoiceStatus",
                                            context,
                                          );

                                          final invoices = await ref.refresh(
                                            invoicesProvider(
                                              widget.batchId.toString(),
                                            ).future,
                                          );

                                          final invoiceFromList = invoices
                                              .firstWhere(
                                                (item) =>
                                                    item.invoiceNo ==
                                                    widget.invoiceNumber,
                                              );

                                          final hasCoordinates =
                                              invoiceFromList
                                                  .coordinates
                                                  ?.isValid ??
                                              false;

                                          LocationRequest? locationRequest;

                                          if (!hasCoordinates) {
                                            final position =
                                                await getLocation();

                                            if (position == null) {
                                              throw Exception(
                                                "تعذر تحديد الموقع",
                                              );
                                            }

                                            locationRequest = LocationRequest(
                                              invoiceNumber:
                                                  widget.invoiceNumber,
                                              latitude: position.latitude
                                                  .toString(),
                                              longitude: position.longitude
                                                  .toString(),
                                            );
                                          }

                                          // 🔥 تحويل الحالة إلى status جديد
                                          String newStatus;

                                          if (currentStatus == "ISS") {
                                            newStatus = "UEX";
                                          } else if (currentStatus == "RDY") {
                                            newStatus = "UNC";
                                          } else if (currentStatus == "UNC") {
                                            // إذا كانت الفاتورة أصلًا تعذر تحصيل،
                                            // نبقيها على نفس الحالة عند إعادة تسجيل التعذر
                                            newStatus = "UNC";
                                          } else if (currentStatus == "UEX") {
                                            // إذا كانت أصلًا تعذر تنفيذ،
                                            // نبقيها على نفس الحالة
                                            newStatus = "UEX";
                                          } else {
                                            throw Exception(
                                              "حالة الفاتورة غير قابلة للتعذر: $currentStatus",
                                            );
                                          }

                                          final failureRequest =
                                              FailureReasonRequest(
                                                invoiceNo: widget.invoiceNumber,
                                                code: selectedReasonCode!,
                                                failureReason:
                                                    selectedReasonCode!,
                                                notes: notesController.text,
                                                base64: base64Image,
                                              );

                                          final result = await ref.refresh(
                                            failureReasonProvider(
                                              failureRequest,
                                            ).future,
                                          );

                                          if (locationRequest != null) {
                                            await ref.read(
                                              insertLocationProvider(
                                                locationRequest!,
                                              ).future,
                                            );
                                          }

                                          // 🔥 تحديث الحالة - إجبار تنفيذ API في كل مرة
                                          final statusRequest = (
                                            invoiceNo: widget.invoiceNumber
                                                .toString(),
                                            status: newStatus,
                                          );

                                          final statusResult = await ref
                                              .refresh(
                                                updateInvoiceStatusProvider(
                                                  statusRequest,
                                                ).future,
                                              );

                                          debugPrint(
                                            '[UNREACHABLE STATUS] '
                                            'invoice=${statusRequest.invoiceNo}, '
                                            'status=${statusRequest.status}, '
                                            'result=$statusResult',
                                          );

                                          // تحديث بيانات الفاتورة بعد انتهاء طلب الحالة
                                          await ref.refresh(
                                            invoicesProvider(
                                              widget.batchId.toString(),
                                            ).future,
                                          );

                                          await ref.refresh(
                                            invoiceDetailProvider(
                                              widget.invoiceNumber.toString(),
                                            ).future,
                                          );

                                          AppPopupAlert.show(
                                            context,
                                            message: isArabic
                                                ? result.arMessage
                                                : result.enMessage,
                                            isError: false,
                                            onOk: () {
                                              Navigator.pop(context, result);
                                            },
                                          );
                                        } catch (e) {
                                          final errorInfo = parseErrorInfo(e);

                                          if (!mounted) return;

                                          AppPopupAlert.show(
                                            context,
                                            message: errorInfo.userMessage,
                                            technicalDetails:
                                                errorInfo.isSystemError
                                                ? errorInfo.technicalDetails
                                                : null,
                                            isError: true,
                                          );
                                        } finally {
                                          setState(() {
                                            isSaving = false;
                                          });
                                        }
                                      },
                                icon: const Icon(Icons.save),
                                label: const Text("حفظ التعذر"),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size.fromHeight(52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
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
        ),
        BwaLoadingOverlay(isLoading: isSaving),
      ],
    );
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:bwa_water_billing_collector_app/core/widgets/BwaLoadingOverlay.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/app_alert.dart';
import 'package:bwa_water_billing_collector_app/core/widgets/parseError.dart';
import 'package:bwa_water_billing_collector_app/features/Printer%20VAN_GOLD/printer_service.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/invoiceDetails_model.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/location_request_model.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/reading_request_model.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/invoiceDetails_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/invoice_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/location_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/providers/reading_provider.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/screens/AnimatedMeterNumber.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

class ReadingDialog extends ConsumerStatefulWidget {
  final String invoiceNumber;
  final String batchId;
  final bool isEditing;

  const ReadingDialog({
    super.key,
    required this.invoiceNumber,
    required this.batchId,
    this.isEditing = false,
  });

  @override
  ConsumerState<ReadingDialog> createState() => _ReadingDialogState();
}

class _ReadingDialogState extends ConsumerState<ReadingDialog> {
  final TextEditingController currentReadingController =
      TextEditingController();

  DateTime readingDate = DateTime.now();

  bool resetMeter = false;

  File? imageFile;

  String? base64Image = "";
  bool isLoading = false;

  String? oldImageUrl;
  bool oldReadingLoaded = false;
  bool oldReadingLoadingStarted = false;

  final FocusNode currentReadingFocusNode = FocusNode();

Future<File> compressImage(File originalFile) async {
  final Uint8List? compressedBytes =
      await FlutterImageCompress.compressWithFile(
    originalFile.path,

    // أقصى أبعاد للصورة
    minWidth: 1600,
    minHeight: 1600,

    // جودة مناسبة وواضحة
    quality: 78,

    // تحويلها إلى JPG لتقليل الحجم
    format: CompressFormat.jpeg,

    // تدوير الصورة حسب اتجاه الكاميرا
    autoCorrectionAngle: true,
  );

  if (compressedBytes == null || compressedBytes.isEmpty) {
    return originalFile;
  }

  final compressedFile = File(
    '${Directory.systemTemp.path}/compressed_reading_${DateTime.now().millisecondsSinceEpoch}.jpg',
  );

  await compressedFile.writeAsBytes(compressedBytes);

  return compressedFile;
}


  Future<void> loadOldReadingData(InvoiceInformationModel invoice) async {
    if (!widget.isEditing || oldReadingLoaded) return;

    oldReadingLoaded = true;

    currentReadingController.text = invoice.currentReading.toInt().toString();

    readingDate = invoice.currentReadDateTime ?? DateTime.now();

    resetMeter = invoice.isMeterRollover;

    final attachment = invoice.attachment;

    if (attachment == null || attachment.trim().isEmpty) {
      return;
    }

    final imageValue = attachment.trim();

    try {
      // إذا كانت الصورة Base64
      if (!imageValue.startsWith('http://') &&
          !imageValue.startsWith('https://')) {
        String base64Value = imageValue;

        // إزالة prefix إذا كانت الصورة بهذا الشكل:
        // data:image/jpeg;base64,xxxxxxxx
        if (base64Value.contains(',')) {
          base64Value = base64Value.split(',').last;
        }

        final bytes = base64Decode(base64Value);

        final file = File(
          '${Directory.systemTemp.path}/reading_${widget.invoiceNumber}.jpg',
        );

        await file.writeAsBytes(bytes);

        imageFile = file;
        base64Image = base64Encode(bytes);
      } else {
        // إذا كانت الصورة رابطًا
        oldImageUrl = imageValue;
      }
    } catch (e, stack) {
      debugPrint('[LOAD OLD READING IMAGE ERROR] $e');
      debugPrint('[LOAD OLD READING IMAGE STACK] $stack');
    }

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> pickImage() async {
  try {
    final picker = ImagePicker();

    final image = await picker.pickImage(
      source: ImageSource.camera,

      // تقليل الأبعاد من البداية
      maxWidth: 1600,
      maxHeight: 1600,

      // جودة أولية جيدة
      imageQuality: 85,
    );

    if (image == null) return;

    final originalFile = File(image.path);

    // ضغط إضافي ومضمون
    final compressedFile = await compressImage(originalFile);

    final compressedBytes = await compressedFile.readAsBytes();

    debugPrint(
      'Original size: '
      '${(await originalFile.length() / 1024).toStringAsFixed(1)} KB',
    );

    debugPrint(
      'Compressed size: '
      '${(compressedBytes.length / 1024).toStringAsFixed(1)} KB',
    );

    if (!mounted) return;

    setState(() {
      imageFile = compressedFile;

      // تخزين الصورة المضغوطة فقط
      base64Image = base64Encode(compressedBytes);

      oldImageUrl = null;
    });
  } catch (e) {
    if (!mounted) return;

    final errorInfo = parseErrorInfo(e);

    AppPopupAlert.show(
      context,
      message: errorInfo.userMessage,
      technicalDetails: errorInfo.isSystemError
          ? errorInfo.technicalDetails
          : null,
      isError: true,
    );
  }
}


  Future<void> saveReading(InvoiceInformationModel invoice) async {
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    // 🔥 1. قراءة إلزامية
    if (currentReadingController.text.trim().isEmpty) {
      AppPopupAlert.show(
        context,
        message: "يجب إدخال القراءة الحالية",
        isError: true,
      );
      return;
    }

    final text = currentReadingController.text.trim();

    final current = int.tryParse(text);

    if (current == null) {
      AppPopupAlert.show(
        context,
        message: "الرجاء إدخال قراءة صحيحة",
        isError: true,
      );
      return;
    }

    final previous = invoice.previousReading.toInt();

    if (resetMeter && previous < 90000) {
      AppPopupAlert.show(
        context,
        message:
            "لا يمكن تدوير المقياس؛ القراءة السابقة لا تقترب من الحد الأقصى",
        isError: true,
      );
      return;
    }

    if (!resetMeter) {
      // القراءة العادية
      if (current < previous) {
        AppPopupAlert.show(
          context,
          message:
              "القراءة الحالية يجب أن تكون أكبر من أو تساوي القراءة السابقة",
          isError: true,
        );
        return;
      }
    } else {
      // إعادة تسلسل العداد
      if (current >= previous) {
        AppPopupAlert.show(
          context,
          message:
              "عند إعادة تسلسل العداد يجب أن تكون القراءة الحالية أقل من القراءة السابقة",
          isError: true,
        );
        return;
      }
    }

    // 🔥 2. صورة إلزامية
    if (imageFile == null || base64Image == null || base64Image!.isEmpty) {
      AppPopupAlert.show(
        context,
        message: "يجب التقاط صورة للقراءة",
        isError: true,
      );
      FocusScope.of(context).unfocus();
      return;
    }

    final invoices = await ref.read(invoicesProvider(widget.batchId).future);

    final invoiceFromList = invoices.firstWhere(
      (item) => item.invoiceNo == widget.invoiceNumber,
    );

    final hasCoordinates = invoiceFromList.coordinates?.isValid ?? false;

    Position? position;

    if (!hasCoordinates) {
      position = await getLocation();

      if (position == null) {
        const message = "تعذر تحديد الموقع";
        AppPopupAlert.show(context, message: message, isError: true);

        return;
      }
    }

    final previousDate = DateUtils.dateOnly(invoice.previousReadingDateTime!);

    final selectedDate = DateUtils.dateOnly(readingDate);

    if (selectedDate.isBefore(previousDate)) {
      AppPopupAlert.show(
        context,
        message:
            "لا يمكن أن يكون تاريخ القراءة الحالية أقل من تاريخ القراءة السابقة",
        isError: true,
      );
      return;
    }

    final isReadingUpdated = widget.isEditing;

    debugPrint(
      '[READING] isEditing=${widget.isEditing}, '
      'isReadingUpdated=$isReadingUpdated',
    );

    final request = ReadingRequest(
      invoiceNumber: widget.invoiceNumber,

      previousReading: previous.toDouble(),

      currentReading: current.toDouble(),

      currentReadDateTime: readingDate.toUtc().toIso8601String(),

      previousReadingDateTime:
          invoice.previousReadingDateTime?.toUtc().toIso8601String() ?? "",

      isMeterRollover: resetMeter,

      isReadingUpdated: isReadingUpdated,

      base64: base64Image,
    );

    final locationRequest = position == null
        ? null
        : LocationRequest(
            invoiceNumber: widget.invoiceNumber,
            latitude: position.latitude.toString(),
            longitude: position.longitude.toString(),
          );

    try {
      final response = await ref.read(insertReadingProvider(request).future);

      try {
        if (!response.isSuccess) {
          AppPopupAlert.show(
            context,
            message: response.arMessage,
            isError: true,
          );

          ref.invalidate(invoicesProvider(widget.batchId.toString()));

          ref.invalidate(
            invoiceDetailProvider(widget.invoiceNumber.toString()),
          );

          return;
        }

        if (locationRequest != null) {
          await ref.read(insertLocationProvider(locationRequest).future);
        }

        // 🔥 تحديث الحالة
        await ref.read(
          updateInvoiceStatusProvider((
            invoiceNo: widget.invoiceNumber,
            status: "RDY",
          )).future,
        );

        AppPopupAlert.show(
          context,
          message: response.arMessage,
          isError: false,
          onOk: () {
            Navigator.pop(context, true);
          },
        );

        ref.invalidate(invoicesProvider(widget.batchId.toString()));

        ref.invalidate(invoiceDetailProvider(widget.invoiceNumber.toString()));
      } catch (e) {
        if (!context.mounted) return;

        final errorInfo = parseErrorInfo(e);

        AppPopupAlert.show(
          context,
          message: errorInfo.userMessage,
          technicalDetails: errorInfo.isSystemError
              ? errorInfo.technicalDetails
              : null,
          isError: true,
        );
      }
    } catch (e) {
      String? backendArabicMessage;

      if (e is DioException) {
        final data = e.response?.data;

        try {
          dynamic decodedData = data;

          if (data is String && data.trim().isNotEmpty) {
            decodedData = jsonDecode(data);
          }

          if (decodedData is List && decodedData.isNotEmpty) {
            final firstError = decodedData.first;

            if (firstError is Map) {
              backendArabicMessage =
                  firstError['AR_message']?.toString() ??
                  firstError['ar_message']?.toString();
            }
          } else if (decodedData is Map) {
            backendArabicMessage =
                decodedData['AR_message']?.toString() ??
                decodedData['ar_message']?.toString() ??
                decodedData['message']?.toString();
          }
        } catch (_) {
          // إذا لم تكن استجابة الـ API قابلة للتحليل،
          // نستخدم معالجة الخطأ العامة.
        }
      }

      if (!context.mounted) return;

      if (backendArabicMessage != null &&
          backendArabicMessage.trim().isNotEmpty) {
        // رسالة business/validation من الـ API تبقى كما هي
        AppPopupAlert.show(
          context,
          message: backendArabicMessage,
          isError: true,
        );
      } else {
        // خطأ اتصال أو نظام
        final errorInfo = parseErrorInfo(e);

        AppPopupAlert.show(
          context,
          message: errorInfo.userMessage,
          technicalDetails: errorInfo.isSystemError
              ? errorInfo.technicalDetails
              : null,
          isError: true,
        );
      }
    }
  }

  String formatDate(DateTime d) {
    return "${d.day.toString().padLeft(2, '0')}/"
        "${d.month.toString().padLeft(2, '0')}/"
        "${d.year}";
  }

  String formatApiDate(DateTime? d) {
    if (d == null) return "-";

    return "${d.day.toString().padLeft(2, '0')}/"
        "${d.month.toString().padLeft(2, '0')}/"
        "${d.year}";
  }

  @override
  void dispose() {
    currentReadingController.dispose();
    currentReadingFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final invoiceAsync = ref.watch(invoiceDetailProvider(widget.invoiceNumber));
    return invoiceAsync.when(
      loading: () => Dialog(
        child: SizedBox(
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),

      error: (error, stack) {
        debugPrint('[READING DETAIL ERROR] $error');
        debugPrint('[READING DETAIL STACK] $stack');

        final errorInfo = parseErrorInfo(error);

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;

          AppPopupAlert.show(
            context,
            message: errorInfo.userMessage,
            technicalDetails: errorInfo.isSystemError
                ? errorInfo.technicalDetails
                : null,
            isError: true,
          );
        });

        return const Dialog(
          child: SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      },

      data: (invoice) {
        if (widget.isEditing && !oldReadingLoadingStarted) {
          oldReadingLoadingStarted = true;

          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              loadOldReadingData(invoice);
            }
          });
        }
        return Stack(
          children: [
            Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.all(20),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * .92,
                  maxWidth: 750,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.92),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white.withOpacity(.4)),
                      ),
                      child: Column(
                        children: [
                          // HEADER
                          Container(
                            height: 72,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0xff2F318B), Color(0xff27A9E1)],
                              ),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  onPressed: () => Navigator.pop(context),
                                  icon: const Icon(
                                    Icons.close,
                                    color: Colors.white,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  widget.isEditing
                                      ? "تعديل القراءة الحالية"
                                      : "إدخال القراءة الحالية",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),

                                const Spacer(),
                              ],
                            ),
                          ),

                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                children: [
                                  _SectionCard(
                                    title: "معلومات القراءة السابقة",
                                    child: Column(
                                      children: [
                                        _InfoRow(
                                          label: "القراءة السابقة",
                                          value: invoice.previousReading
                                              .toInt()
                                              .toString(),
                                        ),
                                        _InfoRow(
                                          label: "تاريخ القراءة السابقة",
                                          value: formatApiDate(
                                            invoice.previousReadingDateTime,
                                          ),
                                        ),
                                        _InfoRow(
                                          label: "رقم المقياس",
                                          value:
                                              invoice.waterMeterSerialNo ?? "-",
                                          highlight: true,
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  _SectionCard(
                                    title: widget.isEditing
                                        ? "تعديل القراءة الحالية"
                                        : "إدخال القراءة الحالية",
                                    child: Column(
                                      children: [
                                        Container(
                                          height: 54,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: Colors.grey.shade300,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(Icons.calendar_month),
                                              const SizedBox(width: 10),
                                              Text(formatDate(readingDate)),
                                            ],
                                          ),
                                        ),

                                        const SizedBox(height: 14),

                                        TextField(
                                          controller: currentReadingController,
                                          focusNode: currentReadingFocusNode,

                                          textInputAction: TextInputAction.done,

                                          keyboardType: TextInputType.number,

                                          inputFormatters: [
                                            FilteringTextInputFormatter
                                                .digitsOnly,
                                          ],

                                          onSubmitted: (value) {
                                            currentReadingFocusNode.unfocus();
                                            FocusManager.instance.primaryFocus
                                                ?.unfocus();
                                          },

                                          decoration: InputDecoration(
                                            labelText: "القراءة الحالية",
                                            prefixIcon: const Icon(Icons.speed),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  _SectionCard(
                                    title: "إعادة تدوير المقياس",
                                    child: CupertinoSlidingSegmentedControl<bool>(
                                      groupValue: resetMeter,
                                      thumbColor: resetMeter
                                          ? Colors.green
                                          : Colors.red,
                                      backgroundColor: Colors.grey.shade300,
                                      children: {
                                        true: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Text(
                                            "نعم",
                                            style: TextStyle(
                                              color: resetMeter
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        false: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Text(
                                            "لا",
                                            style: TextStyle(
                                              color: !resetMeter
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      },
                                      onValueChanged: (value) {
                                        if (value == true &&
                                            invoice.previousReading.toInt() <
                                                90000) {
                                          AppPopupAlert.show(
                                            context,
                                            message:
                                                "لا يمكن تدوير المقياس؛ القراءة السابقة لا تقترب من الحد الأقصى",
                                            isError: true,
                                          );
                                          return;
                                        }

                                        if (value != null) {
                                          setState(() {
                                            resetMeter = value;
                                          });
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 16),

                                  _SectionCard(
                                    title: "صورة القراءة",
                                    child: Column(
                                      children: [
                                        Stack(
                                          children: [
                                            Container(
                                              width: double.infinity,
                                              decoration: BoxDecoration(
                                                color: Colors.grey.shade100,
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                                child: imageFile != null
                                                    ? Image.file(
                                                        imageFile!,
                                                        fit: BoxFit.fitWidth,
                                                      )
                                                    : oldImageUrl != null
                                                    ? Image.network(
                                                        oldImageUrl!,
                                                        fit: BoxFit.fitWidth,
                                                        errorBuilder:
                                                            (
                                                              context,
                                                              error,
                                                              stackTrace,
                                                            ) {
                                                              return const SizedBox(
                                                                height: 350,
                                                                child: Center(
                                                                  child: Text(
                                                                    "تعذر تحميل صورة القراءة السابقة",
                                                                  ),
                                                                ),
                                                              );
                                                            },
                                                      )
                                                    : SizedBox(
                                                        height: 350,
                                                        child: Column(
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: const [
                                                            Icon(
                                                              Icons
                                                                  .photo_camera_outlined,
                                                              size: 70,
                                                              color:
                                                                  Colors.grey,
                                                            ),
                                                            SizedBox(
                                                              height: 10,
                                                            ),
                                                            Text(
                                                              "لم يتم التقاط صورة",
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                              ),
                                            ),
                                            Positioned(
                                              top: 12,
                                              left: 12,
                                              child: FloatingActionButton.small(
                                                heroTag: "camera_btn",
                                                backgroundColor: const Color(
                                                  0xff2F318B,
                                                ),
                                                foregroundColor: Colors.white,
                                                onPressed: pickImage,
                                                child: const Icon(
                                                  Icons.camera_alt,
                                                ),
                                              ),
                                            ),

                                            if (imageFile != null)
                                              Positioned(
                                                top: 12,
                                                right: 12,
                                                child:
                                                    FloatingActionButton.small(
                                                      heroTag:
                                                          "remove_image_btn",
                                                      backgroundColor:
                                                          Colors.red,
                                                      foregroundColor:
                                                          Colors.white,
                                                      onPressed: () {
                                                        setState(() {
                                                          imageFile = null;
                                                          base64Image = "";
                                                          oldImageUrl = null;
                                                        });
                                                      },

                                                      child: const Icon(
                                                        Icons.close,
                                                      ),
                                                    ),
                                              ),
                                          ],
                                        ),

                                        const SizedBox(height: 20),

                                        SizedBox(
                                          width: 220,
                                          height: 52,
                                          child: ElevatedButton.icon(
                                            onPressed: pickImage,
                                            icon: const Icon(Icons.camera_alt),
                                            label: const Text("التقاط صورة"),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xff2F318B,
                                              ),
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(30),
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

                          Container(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text("إلغاء"),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 2,
                                  child: ElevatedButton.icon(
                                    onPressed: () async {
                                      FocusManager.instance.primaryFocus
                                          ?.unfocus();
                                      SystemChannels.textInput.invokeMethod(
                                        'TextInput.hide',
                                      );

                                      await Future.delayed(
                                        const Duration(milliseconds: 100),
                                      );

                                      if (!mounted) return;

                                      setState(() {
                                        isLoading = true;
                                      });

                                      try {
                                        await saveReading(invoice);

                                        ref.invalidate(
                                          invoiceDetailProvider(
                                            widget.invoiceNumber,
                                          ),
                                        );

                                        await ref.read(
                                          invoiceDetailProvider(
                                            widget.invoiceNumber,
                                          ).future,
                                        );
                                      } finally {
                                        if (mounted) {
                                          setState(() {
                                            isLoading = false;
                                          });
                                        }
                                      }
                                    },
                                    icon: Icon(
                                      widget.isEditing
                                          ? Icons.edit
                                          : Icons.save,
                                    ),
                                    label: Text(
                                      widget.isEditing
                                          ? "تعديل القراءة"
                                          : "حفظ القراءة",
                                    ),

                                    style: ElevatedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 15,
                                      ),
                                      backgroundColor: const Color(0xff0F9D58),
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

            if (isLoading)
              const Positioned.fill(child: BwaLoadingOverlay(isLoading: true)),
          ],
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.04), blurRadius: 12),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: Color(0xff2F318B),
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _InfoRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Spacer(),
          highlight
              ? AnimatedMeterNumber(value: value)
              : Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
        ],
      ),
    );
  }
}

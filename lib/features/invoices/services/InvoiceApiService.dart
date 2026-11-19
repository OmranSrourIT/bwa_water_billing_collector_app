import 'package:dio/dio.dart';

import '../models/invoice_model.dart';
import 'invoice_service.dart';
import '../../../core/constants/api_constants.dart';

class InvoiceApiService implements InvoiceService {
  final Dio dio;

  InvoiceApiService(this.dio);

  @override
  Future<List<InvoiceModel>> getInvoices(String batchId) async {
    try {
      final response = await dio.get(
        ApiConstants.invoices(batchId),
      );

      // حماية إضافية إذا كان DioClient يسمح باستجابات 4xx
      // ولا يحولها تلقائياً إلى DioException.
      final statusCode = response.statusCode;

      if (statusCode != null && statusCode >= 400) {
        throw DioException(
          requestOptions: response.requestOptions,
          response: response,
          type: DioExceptionType.badResponse,
          message: 'HTTP $statusCode',
        );
      }

      final data = response.data;

      if (data is! List) {
        throw FormatException(
          'Unexpected invoices response format: ${data.runtimeType}',
        );
      }

      return data
          .whereType<Map<String, dynamic>>()
          .map(InvoiceModel.fromJson)
          .toList();
    } on DioException {
      // لا نحول DioException إلى Exception جديد،
      // حتى تبقى statusCode وresponse.data والتفاصيل الأصلية موجودة.
      rethrow;
    } catch (_) {
      // أخطاء تنسيق البيانات تصل كما هي إلى طبقة معالجة الأخطاء.
      rethrow;
    }
  }

  @override
  Future<InvoiceModel> getInvoiceDetails(
    String batchId,
    String invoiceNo,
  ) async {
    final invoices = await getInvoices(batchId);

    return invoices.firstWhere(
      (invoice) => invoice.invoiceNo == invoiceNo,
    );
  }
}

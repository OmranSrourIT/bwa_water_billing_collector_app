import 'package:bwa_water_billing_collector_app/core/constants/api_constants.dart';
import 'package:bwa_water_billing_collector_app/features/invoices/models/invoiceDetails_model.dart';
import 'package:dio/dio.dart';

class InvoiceDetailsService {
  final Dio dio;

  InvoiceDetailsService(this.dio);

  Future<InvoiceInformationModel> getInvoiceDeatils(
    String invoiceNumber,
  ) async {
    try {
      final response = await dio.get(
        ApiConstants.invoiceDetails(invoiceNumber),
      );

      return InvoiceInformationModel.fromJson(response.data);
    } on DioException {
      // نحافظ على الخطأ الأصلي:
      // Timeout / SSL / 404 / 500 / Connection وغيرها
      // حتى يعالجه parseErrorInfo ويعرض زر التفاصيل.
      rethrow;
    } catch (_) {
      // أخطاء قراءة أو تحويل البيانات تبقى كما هي
      rethrow;
    }
  }

  Future<String> updateNoticePrint(String invoiceNo) async {
    try {
      final response = await dio.post(
        ApiConstants.updateNoticePrint,
        data: {
          "InvoiceNo": invoiceNo,
        },
      );

      final data = response.data;

      if (data is Map && data['Invoice'] != null) {
        final invoice = data['Invoice'];

        return invoice['NoticePrintedDateTime'].toString();
      }

      return data.toString();
    } on DioException {
      // لا نستخدم throw Exception(e.toString())
      // حتى لا نفقد تفاصيل DioException.
      rethrow;
    } catch (_) {
      rethrow;
    }
  }
}

import 'dart:convert';

import 'package:bwa_water_billing_collector_app/core/constants/api_constants.dart';
import 'package:bwa_water_billing_collector_app/features/batch/models/BatchEndResponse.dart';
import 'package:bwa_water_billing_collector_app/features/batch/models/batch_model.dart';
import 'package:dio/dio.dart';

class BatchApiService {
  final Dio dio;

  BatchApiService(this.dio);

  Future<List<BatchModel>> getBatches() async {
    try {
      final response = await dio.get(ApiConstants.batches);
_throwIfRequestFailed(response);
      dynamic data = response.data;

      if (data is String) {
        final text = data.trim();

        if (text.isEmpty) {
          return [];
        }

        try {
          data = jsonDecode(text);
        } catch (_) {
          // النص العادي من الـ API يعني عدم وجود سجلات
          return [];
        }
      }

      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map((item) => BatchModel.fromJson(item))
            .toList();
      }

      if (data is Map<String, dynamic>) {
        final listData =
            data["Data"] ??
            data["data"] ??
            data["Batches"] ??
            data["batches"] ??
            data["Result"];

        if (listData is List) {
          return listData
              .whereType<Map<String, dynamic>>()
              .map((item) => BatchModel.fromJson(item))
              .toList();
        }

        return [];
      }

      return [];
    } on DioException {
      // نحافظ على DioException الأصلي لتظهر التفاصيل التقنية لاحقاً
      rethrow;
    } catch (_) {
      // أي خطأ parsing أو تنسيق غير متوقع يصل كما هو
      rethrow;
    }
  }

  void _throwIfRequestFailed(Response response) {
  final statusCode = response.statusCode;

  if (statusCode != null && statusCode >= 400) {
    throw DioException(
      requestOptions: response.requestOptions,
      response: response,
      type: DioExceptionType.badResponse,
      message: "HTTP $statusCode",
    );
  }
}


  Future<BatchEndResponse> endBatch(String batchId) async {
    try {
      final response = await dio.post(
        ApiConstants.endBatch,
        data: {
          "BatchNumber": batchId,
        },
        options: Options(
          // أخطاء 4xx ستصل كاستجابة عادية وتحافظ على رسالة الـ API
          // أما أخطاء 5xx فستتحول إلى DioException
          validateStatus: (status) => status != null && status < 500,
          responseType: ResponseType.plain,
        ),
       
      );
 _throwIfRequestFailed(response);
      Map<String, dynamic> jsonData;

      if (response.data is String) {
        if (response.data.toString().trim().isEmpty) {
          return BatchEndResponse.error(
            "استجابة فارغة",
            "Empty response",
          );
        }

        jsonData = jsonDecode(response.data);
      } else if (response.data is Map) {
        jsonData = Map<String, dynamic>.from(response.data);
      } else {
        return BatchEndResponse.error(
          "تنسيق غير مدعوم",
          "Unsupported format",
        );
      }

      // رسائل النجاح أو أخطاء العملية القادمة من الـ API تبقى كما هي
      return BatchEndResponse.fromJson(jsonData);
    } on DioException {
      // أخطاء الاتصال، SSL، Timeout، 500، 502، وغيرها
      // نمرر الخطأ الأصلي مع تفاصيله
      rethrow;
    } catch (_) {
      // أخطاء parsing أو معالجة البيانات
      // نمرر الخطأ الأصلي حتى يظهر في التفاصيل
      rethrow;
    }
  }
}

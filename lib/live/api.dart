import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

typedef Data = Map<String, dynamic>;
const origin = String.fromEnvironment(
  'API_ORIGIN',
  defaultValue: 'http://10.0.2.2:8129',
);
const vault = FlutterSecureStorage();

class ApiFailure implements Exception {
  final String message;
  final int status;
  ApiFailure(this.message, [this.status = 0]);
  bool get canRetry =>
      status == 0 || status == 408 || status == 429 || status >= 500;
  @override
  String toString() => message;
}

/// Count multipart bytes handed to the transport. Only the API response confirms storage.
class _ReportUpload extends http.MultipartRequest {
  final ValueChanged<double> progress;
  _ReportUpload(Uri url, this.progress) : super('POST', url);
  @override
  http.ByteStream finalize() {
    final length = contentLength;
    int sent = 0;
    return http.ByteStream(
      super.finalize().map((chunk) {
        sent += chunk.length;
        progress((sent / length).clamp(0, 1));
        return chunk;
      }),
    );
  }
}

class ResidentApi {
  String? token;
  VoidCallback? expired;
  final http.Client client;
  ResidentApi({http.Client? client}) : client = client ?? http.Client();
  Map<String, String> get headers => {
    if (token != null) 'Authorization': 'Bearer $token',
  };
  Future<dynamic> call(
    String path, {
    Data? data,
    String? method,
    List<XFile>? photos,
    String? nonce,
    ValueChanged<double>? onUpload,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    if (kReleaseMode && !origin.startsWith('https://')) {
      throw ApiFailure('Configure a secure API address.');
    }
    final url = Uri.parse('$origin/api/v1$path');
    final verb = method ?? (data == null ? 'GET' : 'POST');
    final session = token;
    try {
      final http.BaseRequest req;
      if (photos != null) {
        final form = onUpload == null
            ? http.MultipartRequest('POST', url)
            : _ReportUpload(url, onUpload);
        form.fields.addAll(data!.map((k, v) => MapEntry(k, v.toString())));
        for (final photo in photos) {
          form.files.add(
            await http.MultipartFile.fromPath('photos[]', photo.path),
          );
        }
        req = form;
      } else {
        final json = http.Request(verb, url);
        if (data != null) {
          json.headers['Content-Type'] = 'application/json';
          json.body = jsonEncode(data);
        }
        req = json;
      }
      if (session != null) req.headers['Authorization'] = 'Bearer $session';
      if (nonce != null) req.headers['Idempotency-Key'] = nonce;
      final res = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(timeout);
      if (res.statusCode == 401 && session != null && session == token) {
        expired?.call();
      }
      if (res.statusCode >= 500) {
        throw ApiFailure('MyHanns is temporarily unavailable.', res.statusCode);
      }
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body['success'] != true) {
        throw ApiFailure(body['message'], res.statusCode);
      }
      return body['data'];
    } on TimeoutException {
      throw ApiFailure('Timed out. Check your connection and retry.');
    } on http.ClientException {
      throw ApiFailure('Unable to reach MyHanns. Check your connection.');
    } on IOException {
      throw ApiFailure('Could not read the attachment or reach MyHanns.');
    } on FormatException {
      throw ApiFailure('Unexpected response from MyHanns.');
    }
  }

  Future<List<Data>> list(String path) async =>
      (await call(path) as List).cast<Data>();
}

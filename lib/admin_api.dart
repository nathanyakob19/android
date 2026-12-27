
import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;

// Avora hosted FastAPI backend. Override at build time for local development.
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://avora-exdaaydvgcdebwhc.southeastasia-01.azurewebsites.net',
);

class AdminApi {
  AdminApi({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  final String _baseUrl = apiBaseUrl.replaceFirst(
    RegExp(r'/+$'),
    '',
  );

  // ------------------------------------------
  // DASHBOARD
  // ------------------------------------------

  Future<Map<String, dynamic>> getDashboard() async {
    return _asMap(
      await _request('/api/dashboard'),
    );
  }

  // ------------------------------------------
  // PRODUCTS
  // ------------------------------------------

  Future<List<Map<String, dynamic>>> getProducts() async {
    return _asMapList(
      await _request('/api/products?includeImages=false'),
    );
  }

  // ------------------------------------------
  // ORDERS
  // ------------------------------------------

  Future<List<Map<String, dynamic>>> getOrders() async {
    return _asMapList(
      await _request('/api/orders?includeItems=false'),
    );
  }

  Future<List<Map<String, dynamic>>> getOffers() async => _asMapList(await _request('/api/offers'));

  Future<List<Map<String, dynamic>>> getCustomers() async => _asMapList(await _request('/api/customers'));

  Future<void> saveOffer(int id, String description, bool active) async {
    await _request('/api/offers/$id', method: 'PUT', headers: const {'Content-Type': 'application/json'}, body: jsonEncode({'description': description, 'active': active}));
  }

  Future<void> deleteOffer(int id) async { await _request('/api/offers/$id', method: 'DELETE'); }

  // ------------------------------------------
  // UPDATE PRODUCT STOCK
  // ------------------------------------------

  Future<void> updateStock(
      String productId,
      int stock,
      ) async {
    await _request(
      '/api/products/${Uri.encodeComponent(productId)}',
      method: 'PATCH',
      query: {
        'stock': stock.toString(),
      },
    );
  }

  Future<void> updatePrice(
      String productId,
      double price,
      ) async {
    await _request(
      '/api/products/${Uri.encodeComponent(productId)}',
      method: 'PATCH',
      query: {
        'price': price.toString(),
      },
    );
  }

  // ------------------------------------------
  // UPDATE ORDER STATUS
  // ------------------------------------------

  Future<void> updateOrderStatus(
      String orderId,
      String status,
      ) async {
    await _request(
      '/api/orders/${Uri.encodeComponent(orderId)}',
      method: 'PATCH',
      query: {
        'status': status,
      },
    );
  }

  Future<void> updateDeliveryLocation(
    String orderId,
    Map<String, String> location,
  ) async {
    await _request(
      '/api/orders/${Uri.encodeComponent(orderId)}/location',
      method: 'PATCH',
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(location),
    );
  }

  // ------------------------------------------
  // CREATE PRODUCT
  // ------------------------------------------

  Future<void> createProduct(
      Map<String, dynamic> product,
      ) async {
    await _request(
      '/api/products',
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
      },
      body: jsonEncode(product),
    );
  }

  Future<void> saveProduct(String id, Map<String, dynamic> product) async {
    await _request('/api/products/${Uri.encodeComponent(id)}', method: 'PUT',
        headers: const {'Content-Type': 'application/json'}, body: jsonEncode(product));
  }

  Future<void> deleteProduct(String id) async {
    await _request('/api/products/${Uri.encodeComponent(id)}', method: 'DELETE');
  }

  Future<void> deleteOrder(String id) async {
    await _request('/api/orders/${Uri.encodeComponent(id)}', method: 'DELETE');
  }

  // ------------------------------------------
  // EXPORT ORDERS
  // ------------------------------------------

  Uri get ordersExportUri {
    return Uri.parse(
      '$_baseUrl/api/orders/export',
    );
  }

  // ------------------------------------------
  // COMMON API REQUEST HANDLER
  // ------------------------------------------

  Future<dynamic> _request(
      String path, {
        String method = 'GET',
        Map<String, String>? query,
        Map<String, String>? headers,
        Object? body,
      }) async {
    final pathUri = Uri.parse('$_baseUrl$path');

    final uri = query == null
        ? pathUri
        : pathUri.replace(
      queryParameters: {
        ...pathUri.queryParameters,
        ...query,
      },
    );

    final request = http.Request(method, uri);

    request.headers.addAll(
      headers ?? const {},
    );

    if (body != null) {
      request.body = body.toString();
    }

    late http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await _client.send(request).timeout(
        const Duration(seconds: 20),
      );
    } on TimeoutException {
      throw const AdminApiException(
        'The API did not respond. Check your connection and try again.',
      );
    } on http.ClientException catch (error) {
      throw AdminApiException(
        'Could not connect to the API: ${error.message}',
      );
    }

    final responseBody =
    await streamedResponse.stream.bytesToString();

    if (streamedResponse.statusCode < 200 ||
        streamedResponse.statusCode >= 300) {
      var message =
          'Request failed (${streamedResponse.statusCode}). '
          'Check the API connection and try again.';

      try {
        final decoded = jsonDecode(responseBody);

        if (decoded is Map) {
          message = (
              decoded['detail'] ??
                  decoded['error'] ??
                  decoded['message'] ??
                  message
          ).toString();
        }
      } on FormatException {
        // Response was not JSON.
      }

      throw AdminApiException(message);
    }

    if (responseBody.isEmpty) {
      return null;
    }

    try {
      return jsonDecode(responseBody);
    } on FormatException {
      throw const AdminApiException(
        'The server returned an invalid response.',
      );
    }
  }

  // ------------------------------------------
  // CONVERT RESPONSE TO MAP
  // ------------------------------------------

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    throw const FormatException(
      'The API returned an unexpected object.',
    );
  }

  // ------------------------------------------
  // CONVERT RESPONSE TO LIST
  // ------------------------------------------

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is List) {
      return value
          .whereType<Map<String, dynamic>>()
          .toList();
    }

    throw const FormatException(
      'The API returned an unexpected list.',
    );
  }

  // ------------------------------------------
  // CLOSE HTTP CLIENT
  // ------------------------------------------

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

// ==========================================
// API EXCEPTION
// ==========================================

class AdminApiException implements Exception {
  const AdminApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/table_model.dart';
import '../models/raw_material.dart';
import '../models/branch.dart';

const _secureStorage = FlutterSecureStorage();

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;

  // === URL SERVER ===
  static const String baseUrl = 'https://temansudut.vercel.app/api';
  // ========================================

  late final Dio _dio;

  ApiService._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        followRedirects: true,
        maxRedirects: 5,
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final prefs = await SharedPreferences.getInstance();

            if (options.headers['Authorization'] == null && options.path != '/login') {
              String? token;
              if (kIsWeb) {
                token = prefs.getString('auth_token_web');
              } else {
                try {
                  token = await _secureStorage.read(key: 'auth_token');
                } catch (_) {
                  token = prefs.getString('auth_token_web');
                }
              }
              if (token != null && token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer $token';
              }
            }

            if (options.headers['X-Branch-Id'] == null) {
              final branchId = prefs.getInt('active_branch_id');
              if (branchId != null) {
                options.headers['X-Branch-Id'] = branchId.toString();
              }
            }
          } catch (e) {
            developer.log('Interceptor error: $e');
          }

          handler.next(options);
        },
      ),
    );
  }

  void setToken(String token) {
    _dio.options.headers['Authorization'] = 'Bearer $token';
  }

  void setBranchId(int? branchId) {
    if (branchId != null && branchId > 0) {
      _dio.options.headers['X-Branch-Id'] = branchId.toString();
    } else {
      _dio.options.headers.remove('X-Branch-Id');
    }
  }

  Future<String?> getExportSignedUrl(String format, {String? filter}) async {
    try {
      final response = await _dio.post(
        '/transactions/export/signed-url',
        data: {
          'format': format,
          if (filter != null && filter.isNotEmpty) 'filter': filter,
        },
      );
      if (response.statusCode == 200 && response.data is Map) {
        return response.data['url']?.toString();
      }
      return null;
    } catch (e) {
      developer.log('Failed to get export signed URL: $e');
      return null;
    }
  }

  Future<Response<List<int>>> downloadExportBytes(String format, {String? filter}) async {
    return _dio.post<List<int>>(
      '/transactions/export/$format',
      queryParameters: {
        if (filter != null && filter.isNotEmpty) 'filter': filter,
      },
      options: Options(responseType: ResponseType.bytes),
    );
  }

  void clearToken() {
    _dio.options.headers.remove('Authorization');
  }

  String getImageUrl(String? path) {
    if (path == null || path.isEmpty) return '';

    if (path.startsWith('http')) {
      // External cloud storage URLs (e.g. Supabase Storage) must be loaded directly
      if (path.contains('/storage/v1/object/') || path.contains('supabase.co')) {
        return path;
      }
      final storagePrefix = '/storage/';
      int index = path.indexOf(storagePrefix);
      if (index != -1) {
        return '$baseUrl/images/${path.substring(index + storagePrefix.length)}';
      }
      return path;
    }

    return '$baseUrl/images/$path';
  }

  String? lastErrorMessage;

  Future<Map<String, dynamic>?> login(String email, String password) async {
    lastErrorMessage = null;
    try {
      final response = await _dio.post(
        '/login',
        data: {'email': email.trim(), 'password': password},
      );
      if (kDebugMode) {
        developer.log('Login Success Response: ${response.data}');
      }
      return response.data;
    } catch (e) {
      if (e is DioException) {
        developer.log('Failed to login (Dio): ${e.message}');
        developer.log('Response Body: ${e.response?.data}');
        if (e.response?.data is Map && e.response?.data['message'] != null) {
          final msg = e.response?.data['message'].toString() ?? '';
          if (msg == 'Invalid login credentials') {
            lastErrorMessage = 'Email atau password tidak sesuai.';
          } else {
            lastErrorMessage = msg;
          }
        } else if (e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout) {
          lastErrorMessage = 'Koneksi ke server timeout. Silakan periksa jaringan Anda.';
        } else {
          lastErrorMessage = 'Gagal terhubung ke server (${e.response?.statusCode ?? 'Koneksi error'}).';
        }
      } else {
        developer.log('Failed to login (Unknown): $e');
        lastErrorMessage = 'Terjadi kesalahan sistem: $e';
      }
      return null;
    }
  }

  Future<void> logout() async {
    try {
      await _dio.post('/logout');
    } catch (e) {}
  }

  Future<Map<String, dynamic>?> getUser() async {
    try {
      final response = await _dio.get('/user');
      return response.data;
    } catch (e) {
      return null;
    }
  }

  Future<Map<String, dynamic>> updateProfile(String name, String email) async {
    try {
      final response = await _dio.put(
        '/profile',
        data: {'name': name, 'email': email},
      );
      return {'success': true, 'user': response.data['user']};
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Gagal memperbarui profil.';
      return {'success': false, 'message': msg};
    } catch (e) {
      return {'success': false, 'message': 'Terjadi kesalahan.'};
    }
  }

  Future<Map<String, dynamic>> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    try {
      await _dio.put(
        '/profile/password',
        data: {
          'current_password': currentPassword,
          'new_password': newPassword,
          'new_password_confirmation': newPassword,
        },
      );
      return {'success': true};
    } on DioException catch (e) {
      final msg = e.response?.data?['message'] ?? 'Gagal mengubah password.';
      return {'success': false, 'message': msg};
    } catch (e) {
      return {'success': false, 'message': 'Terjadi kesalahan.'};
    }
  }

  Future<Map<String, dynamic>?> getPermissions() async {
    try {
      final response = await _dio.get('/permissions');
      developer.log('Permissions Response: ${response.data}');
      return response.data;
    } catch (e) {
      developer.log('Failed to get permissions: $e');
      return null;
    }
  }

  Future<List<dynamic>> getHistory(String filter) async {
    try {
      final response = await _dio.get(
        '/transactions/history',
        queryParameters: {'filter': filter},
      );
      return response.data;
    } catch (e) {
      developer.log('Failed to get history: $e');
      return [];
    }
  }

  Future<List<dynamic>> getActiveOrders() async {
    try {
      final response = await _dio.get('/transactions/active');
      return response.data;
    } catch (e) {
      developer.log('Failed to get active orders: $e');
      return [];
    }
  }

  Future<bool> updateTransactionStatus(
    int id,
    String status, {
    dynamic photo,
    String? orderType,
    double? amountReceived,
    double? changeAmount,
  }) async {
    try {
      Response response;
      if (photo != null) {
        // Read bytes and encode as base64
        final xfile = photo as dynamic;
        final bytes = await xfile.readAsBytes();
        final base64Image = base64Encode(bytes);

        response = await _dio.put(
          '/transactions/$id/status',
          data: {
            'kitchen_status': status,
            'completion_photo_base64': base64Image,
            'order_type': ?orderType,
            'amount_received': ?amountReceived,
            'change_amount': ?changeAmount,
          },
        );
      } else {
        response = await _dio.put(
          '/transactions/$id/status',
          data: {
            'kitchen_status': status,
            'completion_photo_base64':
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
            'order_type': ?orderType,
            'amount_received': ?amountReceived,
            'change_amount': ?changeAmount,
          },
        );
      }

      if (response.statusCode == 200) {
        return true;
      } else {
        developer.log(
          'Update status failed with status code: ${response.statusCode}',
        );
        developer.log('Response data: ${response.data}');
        return false;
      }
    } catch (e) {
      if (e is DioException) {
        developer.log('Dio error updating status: ${e.message}');
        developer.log('Response: ${e.response?.data}');
      } else {
        developer.log('Unknown error updating status: $e');
      }
      return false;
    }
  }

  // ── Saved (Held) Transactions ────────────────────────────────────────────

  Future<Map<String, dynamic>> saveTransaction(
    Map<String, dynamic> payload,
  ) async {
    try {
      developer.log('=== SAVE TRANSACTION REQUEST ===');
      developer.log('Payload: $payload');
      final response = await _dio.post('/transactions/save', data: payload);
      developer.log('=== SAVE TRANSACTION RESPONSE ===');
      developer.log('Status: ${response.statusCode}');
      developer.log('Data: ${response.data}');
      if (response.data is Map) {
        return Map<String, dynamic>.from(response.data);
      }
      return {'success': response.statusCode == 200 || response.statusCode == 201};
    } catch (e) {
      developer.log('=== SAVE TRANSACTION ERROR ===');
      String errMsg = 'Gagal menyimpan pesanan';
      if (e is DioException) {
        developer.log('Status: ${e.response?.statusCode}');
        developer.log('Response data: ${e.response?.data}');
        developer.log('Message: ${e.message}');
        final resData = e.response?.data;
        if (resData is Map) {
          if (resData['error'] != null) {
            errMsg = resData['error'].toString();
          } else if (resData['message'] != null) {
            errMsg = resData['message'].toString();
          }
          if (resData['details'] is Map) {
            final details = (resData['details'] as Map)
                .values
                .expand((x) => x is List ? x : [x])
                .join(', ');
            if (details.isNotEmpty) errMsg = '$errMsg: $details';
          }
        }
      } else {
        developer.log('Error: $e');
      }
      return {'success': false, 'error': errMsg};
    }
  }

  Future<List<dynamic>> getSavedTransactions() async {
    try {
      final response = await _dio.get('/transactions/saved');
      return response.data ?? [];
    } catch (e) {
      developer.log('Failed to load saved transactions: $e');
      return [];
    }
  }

  Future<bool> deleteSavedTransaction(int id) async {
    try {
      final response = await _dio.delete('/transactions/saved/$id');
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to delete saved transaction: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> activateSavedTransaction(
    int id,
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await _dio.post(
        '/transactions/saved/$id/activate',
        data: payload,
      );
      if (response.data is Map) {
        return Map<String, dynamic>.from(response.data);
      }
      return {'success': response.statusCode == 200};
    } catch (e) {
      developer.log('=== ACTIVATE SAVED ERROR ===');
      String errMsg = 'Gagal memproses pesanan';
      List<dynamic> details = [];
      if (e is DioException) {
        developer.log('Status: ${e.response?.statusCode}');
        developer.log('Response: ${e.response?.data}');
        final resData = e.response?.data;
        if (resData is Map) {
          if (resData['error'] != null) {
            errMsg = resData['error'].toString();
          } else if (resData['message'] != null) {
            errMsg = resData['message'].toString();
          }
          if (resData['details'] is List) {
            details = resData['details'];
          }
        }
      }
      return {'success': false, 'error': errMsg, 'details': details};
    }
  }

  Future<List<Category>> getCategories() async {
    try {
      final response = await _dio.get('/categories');
      List<dynamic> data = response.data;
      return data.map((json) => Category.fromJson(json)).toList();
    } catch (e) {
      developer.log('Failed to load categories: $e');
      return [];
    }
  }

  Future<List<Product>> getProducts({int? categoryId, String? search}) async {
    try {
      final response = await _dio.get(
        '/products',
        queryParameters: {
          'category_id': ?categoryId,
          if (search != null && search.isNotEmpty) 'search': search,
        },
      );
      List<dynamic> data = response.data;
      return data.map((json) => Product.fromJson(json)).toList();
    } catch (e) {
      developer.log('Failed to load products: $e');
      return [];
    }
  }

  Future<bool> updateProduct(int id, Map<String, dynamic> data) async {
    try {
      final response = await _dio.put('/products/$id', data: data);
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to update product: $e');
      return false;
    }
  }

  Future<List<TableModel>> getAvailableTables() async {
    try {
      final response = await _dio.get('/tables/available');
      List<dynamic> data = response.data;
      return data.map((json) => TableModel.fromJson(json)).toList();
    } catch (e) {
      developer.log('Failed to load tables: $e');
      return [];
    }
  }

  /// Returns {'success': true} on success, or {'success': false, 'error': '...', 'details': [...]} on failure
  Future<Map<String, dynamic>> createTransaction(
    Map<String, dynamic> transactionData, {
    dynamic photo,
  }) async {
    try {
      if (photo != null) {
        final xfile = photo as dynamic;
        final bytes = await xfile.readAsBytes();
        final base64Image = base64Encode(bytes);
        transactionData['completion_photo_base64'] =
            'data:image/jpeg;base64,$base64Image';
      }
      final response = await _dio.post('/transactions', data: transactionData);
      return {'success': response.statusCode == 201};
    } catch (e) {
      if (e is DioException) {
        final data = e.response?.data;
        String errMsg = 'Gagal membuat transaksi';
        List<dynamic> details = [];
        if (data is Map) {
          if (data['error'] != null) {
            errMsg = data['error'].toString();
          } else if (data['message'] != null) {
            errMsg = data['message'].toString();
          }
          if (data['details'] is List) {
            details = data['details'];
          } else if (data['errors'] is Map) {
            details = (data['errors'] as Map)
                .values
                .expand((x) => x is List ? x : [x])
                .toList();
          }
        }
        developer.log('Create transaction DioException: $errMsg, details: $details');
        return {
          'success': false,
          'error': errMsg,
          'details': details,
        };
      }
      developer.log('Failed to create transaction: $e');
      return {'success': false, 'error': 'Gagal membuat transaksi: $e'};
    }
  }

  Future<bool> deleteTransaction(int id) async {
    try {
      final response = await _dio.delete('/transactions/$id');
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to delete transaction: $e');
      return false;
    }
  }

  // ---- User Management ----

  Future<List<dynamic>> getUsers() async {
    try {
      final response = await _dio.get('/users');
      return response.data;
    } catch (e) {
      developer.log('Failed to get users: $e');
      return [];
    }
  }

  Future<bool> createUser(Map<String, dynamic> data) async {
    try {
      final response = await _dio.post('/users', data: data);
      return response.statusCode == 201;
    } catch (e) {
      developer.log('Failed to create user: $e');
      return false;
    }
  }

  Future<bool> updateUser(int id, Map<String, dynamic> data) async {
    try {
      final response = await _dio.put('/users/$id', data: data);
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to update user: $e');
      return false;
    }
  }

  Future<bool> deleteUser(int id) async {
    try {
      final response = await _dio.delete('/users/$id');
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to delete user: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> getCurrentShift({int? branchId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final targetBranchId = branchId ?? prefs.getInt('active_branch_id');
      final response = await _dio.get(
        '/shifts/current',
        queryParameters: targetBranchId != null ? {'branch_id': targetBranchId} : null,
      );
      if (response.data['status'] == 'success') {
        return response.data['data'];
      }
      return null;
    } catch (e) {
      developer.log('Failed to get current shift: $e');
      return null;
    }
  }

  Future<bool> openShift(double startingCash, {int? branchId}) async {
    lastErrorMessage = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final targetBranchId = branchId ?? prefs.getInt('active_branch_id');
      final response = await _dio.post(
        '/shifts/open',
        data: {
          'starting_cash': startingCash,
          if (targetBranchId != null) 'branch_id': targetBranchId,
        },
      );
      return (response.statusCode == 200 || response.statusCode == 201) &&
          response.data['status'] == 'success';
    } catch (e) {
      if (e is DioException) {
        lastErrorMessage = e.response?.data?['message']?.toString();
      }
      developer.log('Failed to open shift: $e');
      return false;
    }
  }

  Future<bool> closeShift({double? endingCash, int? branchId}) async {
    lastErrorMessage = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final targetBranchId = branchId ?? prefs.getInt('active_branch_id');
      final response = await _dio.post(
        '/shifts/close',
        data: {
          'ending_cash': endingCash,
          if (targetBranchId != null) 'branch_id': targetBranchId,
        },
      );
      return response.statusCode == 200 && response.data['status'] == 'success';
    } catch (e) {
      if (e is DioException) {
        lastErrorMessage = e.response?.data?['message']?.toString();
      }
      developer.log('Failed to close shift: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> getProductDetail(int id) async {
    try {
      final response = await _dio.get('/products/$id');
      if (response.statusCode == 200 && response.data is Map) {
        return Map<String, dynamic>.from(response.data);
      }
      return null;
    } catch (e) {
      developer.log('Failed to load product detail: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>> createProduct(Map<String, dynamic> data) async {
    return _submitMutation(() => _dio.post('/products', data: data), 'Gagal membuat produk');
  }

  Future<Map<String, dynamic>> updateProductFull(int id, Map<String, dynamic> data) async {
    return _submitMutation(() => _dio.put('/products/$id', data: data), 'Gagal memperbarui produk');
  }

  Future<Map<String, dynamic>> deleteProduct(int id) async {
    return _submitMutation(() => _dio.delete('/products/$id'), 'Gagal menghapus produk');
  }

  Future<Map<String, dynamic>> createRawMaterial(Map<String, dynamic> data) async {
    return _submitMutation(() => _dio.post('/raw-materials', data: data), 'Gagal membuat bahan baku');
  }

  Future<Map<String, dynamic>> updateRawMaterialFull(int id, Map<String, dynamic> data) async {
    return _submitMutation(() => _dio.put('/raw-materials/$id', data: data), 'Gagal memperbarui bahan baku');
  }

  Future<Map<String, dynamic>> deleteRawMaterial(int id) async {
    return _submitMutation(() => _dio.delete('/raw-materials/$id'), 'Gagal menghapus bahan baku');
  }

  Future<Map<String, dynamic>> _submitMutation(
    Future<Response<dynamic>> Function() request,
    String defaultError,
  ) async {
    try {
      final response = await request();
      final msg = response.data is Map ? response.data['message']?.toString() : null;
      return {
        'success': response.statusCode == 200 || response.statusCode == 201,
        'data': response.data,
        'message': msg,
      };
    } catch (e) {
      String message = defaultError;
      if (e is DioException) {
        final respData = e.response?.data;
        if (respData is Map) {
          if (respData['message'] != null) {
            message = respData['message'].toString();
          } else if (respData['errors'] is Map) {
            message = (respData['errors'] as Map)
                .values
                .expand((v) => v is List ? v : [v])
                .join('\n');
          }
        }
      }
      return {'success': false, 'message': message};
    }
  }

  // ---- Raw Materials ----

  Future<List<RawMaterial>> getRawMaterials() async {
    try {
      final response = await _dio.get('/raw-materials');
      List<dynamic> data = response.data;
      return data.map((json) => RawMaterial.fromJson(json)).toList();
    } catch (e) {
      developer.log('Failed to load raw materials: $e');
      return [];
    }
  }

  Future<bool> updateRawMaterial(int id, Map<String, dynamic> data) async {
    try {
      final response = await _dio.put('/raw-materials/$id', data: data);
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to update raw material: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> restockRawMaterial(
    int id,
    double quantity, {
    String? notes,
    bool recordExpense = true,
  }) async {
    try {
      final response = await _dio.post(
        '/raw-materials/$id/restock',
        data: {
          'quantity': quantity,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
          'record_expense': recordExpense,
        },
      );
      if (response.statusCode == 200 && response.data is Map) {
        return Map<String, dynamic>.from(response.data);
      }
      return null;
    } catch (e) {
      developer.log('Failed to restock raw material: $e');
      return null;
    }
  }

  // ---- Finance Entries ----

  Future<List<dynamic>> getFinanceEntries({
    String? type,
    String? category,
    String? date,
    Map<String, String>? dateRange,
  }) async {
    try {
      String? filterParam;
      if (dateRange != null) {
        filterParam = 'date_range:${dateRange['start']},${dateRange['end']}';
      }
      final response = await _dio.get(
        '/finance-entries',
        queryParameters: {
          if (type != null && type.isNotEmpty) 'type': type,
          if (category != null && category.isNotEmpty) 'category': category,
          if (date != null && date.isNotEmpty) 'date': date,
          'filter': ?filterParam,
        },
      );
      return response.data as List;
    } catch (e) {
      developer.log('Failed to get finance entries: $e');
      return [];
    }
  }

  Future<bool> createFinanceEntry(Map<String, dynamic> data) async {
    try {
      final response = await _dio.post('/finance-entries', data: data);
      return response.statusCode == 201;
    } catch (e) {
      developer.log('Failed to create finance entry: $e');
      return false;
    }
  }

  Future<bool> updateFinanceEntry(int id, Map<String, dynamic> data) async {
    try {
      final response = await _dio.put('/finance-entries/$id', data: data);
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to update finance entry: $e');
      return false;
    }
  }

  Future<bool> deleteFinanceEntry(int id) async {
    try {
      final response = await _dio.delete('/finance-entries/$id');
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to delete finance entry: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> getFinanceSummary(
    String filter, {
    String? specificDate,
    Map<String, String>? dateRange,
  }) async {
    try {
      String effectiveFilter;
      if (dateRange != null) {
        effectiveFilter =
            'date_range:${dateRange['start']},${dateRange['end']}';
      } else if (specificDate != null) {
        effectiveFilter = 'date:$specificDate';
      } else {
        effectiveFilter = filter;
      }
      final response = await _dio.get(
        '/finance-entries/summary',
        queryParameters: {'filter': effectiveFilter},
      );
      return response.data as Map<String, dynamic>;
    } catch (e) {
      developer.log('Failed to get finance summary: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> getFinanceChart(String period) async {
    try {
      final response = await _dio.get(
        '/finance-entries/chart',
        queryParameters: {'period': period},
      );
      return response.data as Map<String, dynamic>;
    } catch (e) {
      developer.log('Failed to get finance chart: $e');
      return null;
    }
  }

  Future<List<Branch>> getBranches() async {
    try {
      final response = await _dio.get('/branches');
      if (response.data != null && response.data['data'] != null) {
        final list = response.data['data'] as List;
        final branches = list.map((item) => Branch.fromJson(item as Map<String, dynamic>)).toList();
        if (branches.isNotEmpty) {
          return branches;
        }
      }
      return [Branch.defaultBranch];
    } catch (e) {
      developer.log('Failed to get branches (fallback to default): $e');
      return [Branch.defaultBranch];
    }
  }

  Future<bool> cloneCatalog(int targetBranchId, int sourceBranchId) async {
    try {
      final response = await _dio.post(
        '/branches/$targetBranchId/clone-catalog',
        data: {'source_branch_id': sourceBranchId},
      );
      return response.statusCode == 200;
    } catch (e) {
      developer.log('Failed to clone catalog: $e');
      return false;
    }
  }
}

import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/branch.dart';
import '../services/api_service.dart';
import '../services/cache_service.dart';

const _secureStorage = FlutterSecureStorage();

class AuthProvider with ChangeNotifier {
  final ApiService _apiService = ApiService();
  bool _isAuthenticated = false;
  String? _token;
  String _role = 'cashier'; // default role
  Map<String, dynamic>? _user;
  Map<String, dynamic> _permissions = {};

  List<Branch> _branches = [];
  Branch? _activeBranch;

  bool get isAuthenticated => _isAuthenticated;
  Map<String, dynamic>? get user => _user;
  String? get token => _token;
  String get role => _role;
  bool get isOwner => _role == 'owner';
  bool get isCashier => _role == 'cashier';
  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<Branch> get branches => _branches;
  Branch? get activeBranch => _activeBranch;
  int get activeBranchId => _activeBranch?.id ?? 1;
  String get activeBranchName => _activeBranch?.name ?? 'Cabang Ring Road';

  bool can(String feature) {
    if (_permissions.containsKey(feature)) {
      return _permissions[feature][_role] == true ||
          _permissions[feature][_role] == 1;
    }
    return false;
  }

  AuthProvider() {
    _loadStoredData();
  }

  Future<void> _loadStoredData() async {
    final prefs = await SharedPreferences.getInstance();
    if (kIsWeb) {
      _token = prefs.getString('auth_token_web');
    } else {
      try {
        _token = await _secureStorage.read(key: 'auth_token');
      } catch (_) {
        _token = prefs.getString('auth_token_web');
      }
    }

    final storedBranchId = prefs.getInt('active_branch_id');
    final storedBranchName = prefs.getString('active_branch_name');
    if (storedBranchId != null && storedBranchName != null) {
      _activeBranch = Branch(id: storedBranchId, name: storedBranchName);
      _apiService.setBranchId(storedBranchId);
    }

    if (_token != null) {
      _apiService.setToken(_token!);
      await fetchUser();
    } else {
      _isAuthenticated = false;
      notifyListeners();
    }
  }

  Future<bool> login(String email, String password) async {
    _errorMessage = null;
    developer.log('Attempting login for: $email');
    try {
      final response = await _apiService.login(email.trim(), password);
      if (response != null && response['access_token'] != null) {
        developer.log('Login success, parsing user data...');
        _token = response['access_token'];
        _user = response['user'];
        _role = response['user']?['role'] ?? 'cashier';
        developer.log('Set role to: $_role');

        if (kIsWeb) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('auth_token_web', _token!);
        } else {
          try {
            await _secureStorage.write(key: 'auth_token', value: _token!);
          } catch (_) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('auth_token_web', _token!);
          }
        }
        _apiService.setToken(_token!);
        if (response['branches'] != null && response['branches'] is List && (response['branches'] as List).isNotEmpty) {
          final list = response['branches'] as List;
          _branches = list.map((item) => Branch.fromJson(item as Map<String, dynamic>)).toList();
        } else {
          _branches = await _apiService.getBranches();
        }

        if (_branches.isEmpty) {
          _branches = [Branch.defaultBranch];
        }

        // If user has only 1 branch, select it automatically.
        // Otherwise, force branch selection at login.
        if (_branches.length == 1) {
          await setActiveBranch(_branches.first, notify: false);
        } else {
          _activeBranch = null;
        }

        _isAuthenticated = true;

        developer.log('Fetching permissions...');
        await fetchPermissions();
        developer.log('Ready! Notifying listeners.');
        notifyListeners();
        return true;
      } else {
        _errorMessage = _apiService.lastErrorMessage ?? 'Email atau password tidak sesuai.';
        developer.log('Login failed: $_errorMessage');
      }
    } catch (e) {
      _errorMessage = 'Terjadi kesalahan sistem: $e';
      developer.log('Login Exception: $e');
    }
    return false;
  }

  Future<void> setActiveBranch(Branch branch, {bool notify = true}) async {
    _activeBranch = branch;
    _apiService.setBranchId(branch.id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('active_branch_id', branch.id);
    await prefs.setString('active_branch_name', branch.name);
    await CacheService.invalidateAll();
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> clearActiveBranch() async {
    _activeBranch = null;
    _apiService.setBranchId(null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('active_branch_id');
    await prefs.remove('active_branch_name');
    await CacheService.invalidateAll();
    notifyListeners();
  }

  Future<void> switchBranch(Branch branch) async {
    await setActiveBranch(branch, notify: true);
  }

  Future<void> fetchUser() async {
    try {
      _user = await _apiService.getUser();
      if (_user != null) {
        _isAuthenticated = true;
        _role = _user?['role'] ?? 'cashier';

        // Update branches
        if (_user?['branches'] != null && _user!['branches'] is List && (_user!['branches'] as List).isNotEmpty) {
          final list = _user!['branches'] as List;
          _branches = list.map((item) => Branch.fromJson(item as Map<String, dynamic>)).toList();
        } else {
          _branches = await _apiService.getBranches();
        }

        if (_branches.isEmpty) {
          _branches = [Branch.defaultBranch];
        }

        final prefs = await SharedPreferences.getInstance();
        final storedBranchId = prefs.getInt('active_branch_id');
        if (storedBranchId != null && _branches.isNotEmpty) {
          _activeBranch = _branches.firstWhere(
            (b) => b.id == storedBranchId,
            orElse: () => _branches.first,
          );
          _apiService.setBranchId(_activeBranch?.id);
        } else if (_branches.isNotEmpty) {
          await setActiveBranch(_branches.first, notify: false);
        }

        await fetchPermissions();
      } else {
        await logout();
      }
      notifyListeners();
    } catch (e) {
      developer.log('Fetch user error: $e');
      await logout();
    }
  }

  Future<void> fetchPermissions() async {
    try {
      final perms = await _apiService.getPermissions();
      if (perms != null) {
        _permissions = perms;
      }
    } catch (e) {
      developer.log('Fetch permissions error: $e');
    }
  }

  Future<void> logout() async {
    try {
      await _apiService.logout();
    } catch (e) {
      developer.log('Logout error: $e');
    }
    _token = null;
    _user = null;
    _permissions = {};
    _branches = [];
    _activeBranch = null;
    _isAuthenticated = false;
    _apiService.setBranchId(null);
    _apiService.clearToken();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token_web');
    if (!kIsWeb) {
      try {
        await _secureStorage.delete(key: 'auth_token');
      } catch (_) {}
    }
    await prefs.remove('active_branch_id');
    await prefs.remove('active_branch_name');
    await CacheService.invalidateAll();

    notifyListeners();
  }
}

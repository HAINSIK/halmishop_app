import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/banchan_model.dart';
import 'models/order_model.dart';
import 'services/banchan_service.dart';
import 'services/order_service.dart';
import 'services/auth_service.dart';

class CartItem {
  final Banchan banchan;
  int quantity;
  CartItem({required this.banchan, this.quantity = 1});
}

// 153-12-7-13-9-6-3-1단계:
// 장바구니 상품 가격 변경 정보
class CartPriceChange {
  final int productId;
  final String productName;
  final int oldPrice;
  final int newPrice;
  final int quantity;

  const CartPriceChange({
    required this.productId,
    required this.productName,
    required this.oldPrice,
    required this.newPrice,
    required this.quantity,
  });
}

// 153-12-7-13-9-6-3-1단계:
// 장바구니 최신 상품 정보 갱신 결과
class CartRefreshResult {
  final bool success;
  final String? errorMessage;

  final List<CartItem> removedItems;
  final List<CartItem> stoppedItems;
  final List<CartPriceChange> priceChanges;

  const CartRefreshResult({
    required this.success,
    this.errorMessage,
    this.removedItems = const [],
    this.stoppedItems = const [],
    this.priceChanges = const [],
  });

  bool get hasRemovedItems => removedItems.isNotEmpty;

  bool get hasStoppedItems => stoppedItems.isNotEmpty;

  bool get hasPriceChanges => priceChanges.isNotEmpty;
}

class CartProvider with ChangeNotifier {
  final List<CartItem> _items = [];
  final OrderService _orderService = OrderService();

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-1단계:
  // 실제 주문 처리 중 중복 요청 및 장바구니 변경 보호
  bool _isPlacingOrder = false;

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-1단계:
  // 진행 중인 실제 주문의 종료를 기다리기 위한 객체
  Completer<void>? _orderCompletion;

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-5-1단계:
  // 장바구니 복원 중복 실행 및 다른 작업과의 충돌 보호
  bool _isRestoringCart = false;

  // 진행 중인 장바구니 복원 종료 대기 객체
  Completer<void>? _restoreCompletion;

  bool get isRestoringCart => _isRestoringCart;

  // 현재 실제 주문 처리 진행 여부
  bool get isPlacingOrder => _isPlacingOrder;

  // 153-12-7-13-9-6-3-2단계:
  // 장바구니 최신 상품 정보 갱신 상태
  Future<CartRefreshResult>? _activeCartRefresh;

  bool _isRefreshingCart = false;

  String? _cartRefreshError;

  // 153-12-7-13-9-6-3-6-3-1단계:
  // 고객이 아직 확인하지 않은 장바구니 변경 내역
  final List<CartItem> _pendingRemovedItems = [];

  final Map<int, CartPriceChange> _pendingPriceChanges = {};

  // 숨김·삭제 상품 제거 안내
  List<CartItem> get pendingRemovedItems =>
      List.unmodifiable(_pendingRemovedItems);

  // 가격 변경 안내
  List<CartPriceChange> get pendingPriceChanges =>
      List.unmodifiable(_pendingPriceChanges.values);

  // 고객 확인이 필요한 변경 사항 존재 여부
  bool get hasPendingCartChanges =>
      _pendingRemovedItems.isNotEmpty || _pendingPriceChanges.isNotEmpty;

  // 153-12-7-13-9-6-3-5단계:
  // 로그인 복원 중 제거된 상품 품목 수
  int _removedItemsDuringRestore = 0;

  int get removedItemsDuringRestore => _removedItemsDuringRestore;

  // 153-12-7-13-9-6-3-6-1단계:
  // 로그인 복원 중 제거된 상품 안내 확인 처리
  void dismissRestoreNotice() {
    if (_removedItemsDuringRestore == 0) return;

    _removedItemsDuringRestore = 0;

    notifyListeners();
  }

  // 153-12-7-13-9-6-3-6-3-1단계:
  // 장바구니 변경 내역 고객 확인 처리
  void dismissCartChangeNotice() {
    // 상품 갱신 중에는 확인 처리하지 않음
    if (_isRefreshingCart) return;

    if (!hasPendingCartChanges) return;

    _pendingRemovedItems.clear();
    _pendingPriceChanges.clear();

    notifyListeners();
  }

  // 로그인 계정 변경 시 이전 조회 결과 반영 방지
  int _cartSessionVersion = 0;

  // 현재 장바구니를 복원한 회원의 저장 공간
  String? _activeCartStorageKey;

  bool get isRefreshingCart => _isRefreshingCart;

  String? get cartRefreshError => _cartRefreshError;

  // 153-12-7-13-9-6-3-4-2단계:
  // 상품 정보 갱신 중 장바구니 변경 차단
  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-2단계:
  // 실제 주문 처리 중에도 장바구니 변경 차단
  bool get canModifyCart =>
      _activeCartStorageKey != null &&
      !_isRefreshingCart &&
      !_isPlacingOrder &&
      !_isRestoringCart;

  Future<void> _pendingCartSave = Future.value();

  // 장바구니 저장 실패 시 회원별 재시도 데이터 보관
  final Map<String, String> _failedCartSaves = {};

  Future<String?> _cartStorageKey() async {
    final prefs = await SharedPreferences.getInstance();

    final memberId = prefs.getString('member_id');

    if (memberId == null || memberId.isEmpty) {
      return null;
    }

    return 'cart_member_$memberId';
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-3단계:
  // 실제 주문 요청 회원 및 로그인 세션 일치 여부 확인
  Future<bool> _isOrderSessionCurrent({
    required int sessionVersion,
    required String storageKey,
  }) async {
    // 로그인 세션이 이미 변경된 경우
    if (_cartSessionVersion != sessionVersion) {
      return false;
    }

    try {
      // 현재 로그인 회원의 장바구니 저장 공간 확인
      final currentKey = await _cartStorageKey();

      // 회원 정보 조회 도중 세션 변경 여부도 함께 확인
      return _cartSessionVersion == sessionVersion &&
          currentKey == storageKey &&
          _activeCartStorageKey == storageKey;
    } catch (error) {
      debugPrint('⚠️ 주문 회원 정보 확인 실패: ${error.runtimeType}');

      return false;
    }
  }

  // 153-12-7-13-9-6-3-4-1단계:
  // 회원별 장바구니 저장 공간 및 저장 결과 보호
  Future<void> _saveCart({String? storageKey, List<CartItem>? itemsToSave}) {
    // 저장 요청 시점의 장바구니 데이터 복사
    final sourceItems = itemsToSave ?? _items;

    final cartData = sourceItems.map((item) {
      return {'productId': item.banchan.id, 'quantity': item.quantity};
    }).toList();

    final encodedData = jsonEncode(cartData);

    // 저장 요청 시점의 회원 저장 공간 고정
    final key = storageKey ?? _activeCartStorageKey;
    // 기존 저장 요청과 순차적으로 처리
    final saveTask = _pendingCartSave
        .catchError((Object error) {
          debugPrint('이전 장바구니 저장 오류: $error');
        })
        .then((_) async {
          // 저장 요청 시점에 확보한 회원 저장 공간 검증
          if (key == null ||
              !RegExp(r'^cart_member_[1-9][0-9]*$').hasMatch(key)) {
            throw StateError('장바구니 회원 저장 공간을 확인할 수 없습니다.');
          }

          try {
            final prefs = await SharedPreferences.getInstance();

            final saved = await prefs.setString(key, encodedData);

            // 실제 저장 결과 확인
            if (!saved) {
              throw StateError('장바구니 저장에 실패했습니다.');
            }

            // 정상 저장된 회원의 이전 실패 데이터 제거
            _failedCartSaves.remove(key);

            debugPrint('장바구니 저장 성공: ${cartData.length}개 품목');
          } catch (error) {
            // 저장 실패 시 해당 회원의 최신 저장 요청 데이터 보관
            _failedCartSaves[key] = encodedData;

            debugPrint(
              '⚠️ 장바구니 저장 실패 데이터 보관: '
              '${cartData.length}개 품목, '
              '오류 유형: ${error.runtimeType}',
            );

            // 기존 호출부에도 저장 실패 전달
            rethrow;
          }
        });

    _pendingCartSave = saveTask;

    // await 없이 호출하는 기존 함수의 비동기 오류 보호
    saveTask.catchError((Object error) {
      debugPrint('장바구니 저장 실패: $error');
    });

    return saveTask;
  }

  // 지정된 회원의 장바구니 저장 실패 데이터 재시도
  Future<void> _retryFailedCartSaves(String storageKey) async {
    final encodedData = _failedCartSaves[storageKey];

    // 해당 회원의 실패 데이터가 없으면 재시도 생략
    if (encodedData == null) return;

    try {
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setString(storageKey, encodedData);

      if (!saved) {
        throw StateError('장바구니 재저장 실패');
      }

      // 정상 저장된 실패 데이터만 제거
      if (_failedCartSaves[storageKey] == encodedData) {
        _failedCartSaves.remove(storageKey);
      }

      debugPrint('✅ 해당 회원의 장바구니 재저장 성공');
    } catch (error) {
      debugPrint('⚠️ 장바구니 재저장 실패: ${error.runtimeType}');

      rethrow;
    }
  }

  // 지정된 회원의 장바구니 저장 완료 및 재시도 보호
  Future<void> waitForCartSave({required String storageKey}) async {
    final retryTask = _pendingCartSave
        .catchError((Object error) {
          debugPrint('⚠️ 이전 장바구니 저장 오류: ${error.runtimeType}');

          // 회원별로 복구할 수 없는 저장 오류는 그대로 전달
          if (_failedCartSaves.isEmpty) {
            throw error;
          }
        })
        .then((_) async {
          // 현재 작업 대상 회원의 실패 데이터만 재시도
          await _retryFailedCartSaves(storageKey);
        });

    // 기존 순차 저장 구조 유지
    _pendingCartSave = retryTask;

    try {
      await retryTask;

      debugPrint('✅ 해당 회원의 장바구니 저장 작업 완료');
    } catch (error) {
      debugPrint('⚠️ 장바구니 저장 대기 중 오류: ${error.runtimeType}');

      rethrow;
    }
  }

  // 153-12-7-13-9-4-7-7-4-10-2-7단계:
  // 정상 빈 장바구니와 저장 데이터 읽기 오류 구분
  Future<List<Map<String, int>>?> _loadSavedCart(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedData = prefs.getString(key);

      // 정상적으로 저장된 장바구니가 없는 경우
      if (savedData == null || savedData.isEmpty) {
        return [];
      }

      final decoded = jsonDecode(savedData);

      // 저장 데이터 형식 오류
      if (decoded is! List) {
        debugPrint('장바구니 저장 데이터 형식 오류');
        return null;
      }

      final List<Map<String, int>> result = [];

      for (final item in decoded) {
        if (item is! Map) {
          debugPrint('장바구니 저장 품목 형식 오류');
          return null;
        }

        final productId = int.tryParse(item['productId'].toString());

        final quantity = int.tryParse(item['quantity'].toString());

        if (productId == null ||
            productId <= 0 ||
            quantity == null ||
            quantity <= 0) {
          debugPrint('장바구니 저장 품목 데이터 오류');
          return null;
        }

        result.add({'productId': productId, 'quantity': quantity});
      }

      return result;
    } catch (e) {
      debugPrint('장바구니 저장 데이터 읽기 오류: $e');
      return null;
    }
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-1단계:
  // 진행 중인 실제 주문이 종료될 때까지 대기
  Future<void> _waitForOrderCompletion() async {
    while (_isPlacingOrder) {
      final completion = _orderCompletion;

      if (completion == null) {
        throw StateError('주문 종료 대기 정보를 확인할 수 없습니다.');
      }

      await completion.future;
    }
  }

  // 153-12-7-13-9-6-3-5단계:
  // 로그인 복원 및 숨김·삭제 상품 영구 제거

  Future<bool> restoreCart() async {
    // 복원을 요청한 시점의 로그인 세션 확보
    final sessionVersion = _cartSessionVersion;

    // 이전 장바구니 복원이 진행 중이면 종료까지 대기
    while (_isRestoringCart) {
      final completion = _restoreCompletion;

      if (completion == null) {
        debugPrint('⚠️ 장바구니 복원 종료 대기 정보 누락');
        return false;
      }

      debugPrint('장바구니 복원 대기: 이전 복원 작업 진행 중');

      await completion.future;

      // 대기 중 로그인 세션 변경 확인
      if (_cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 대기 중 로그인 세션 변경');
        return false;
      }
    }

    // 상품 정보 갱신 중에는 복원 보류
    if (_isRefreshingCart) {
      debugPrint('장바구니 복원 보류: 상품 정보 갱신 중');
      return false;
    }

    // 복원 시작 전 로그인 세션 최종 확인
    if (_cartSessionVersion != sessionVersion) {
      return false;
    }

    // 현재 복원 작업의 종료 대기 객체 생성
    final restoreCompletion = Completer<void>();

    _restoreCompletion = restoreCompletion;

    // 장바구니 복원 잠금 활성화
    _isRestoringCart = true;

    try {
      notifyListeners();

      final key = await _cartStorageKey();

      if (key == null || _cartSessionVersion != sessionVersion) {
        return false;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-3단계:
      // 진행 중인 실제 주문이 종료될 때까지 장바구니 복원 대기
      if (_isPlacingOrder) {
        debugPrint('장바구니 복원 대기: 실제 주문 처리 중');

        await _waitForOrderCompletion();
      }

      // 주문 종료 대기 중 로그인 계정 및 세션 변경 확인
      final keyAfterOrder = await _cartStorageKey();

      if (keyAfterOrder != key || _cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 주문 대기 중 로그인 계정 변경');

        return false;
      }

      // 이전 장바구니 저장 작업 완료 후 복원
      await waitForCartSave(storageKey: key);

      // 저장 작업 대기 중 로그인 계정 및 세션 변경 확인
      final keyAfterPendingSave = await _cartStorageKey();

      if (keyAfterPendingSave != key || _cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 저장 대기 중 로그인 계정 변경');

        return false;
      }

      final savedItems = await _loadSavedCart(key);

      // 저장 데이터 읽기 실패 시 복원 보류
      if (savedItems == null) {
        debugPrint('장바구니 복원 보류: 저장 데이터 읽기 실패');

        return false;
      }

      // 로그인 계정 및 세션 변경 확인
      final currentKey = await _cartStorageKey();

      if (currentKey != key || _cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 로그인 계정 변경');

        return false;
      }

      // 빈 장바구니는 상품 조회 생략
      if (savedItems.isEmpty) {
        _items.clear();

        _removedItemsDuringRestore = 0;

        // 복원에 성공한 회원의 저장 공간 연결
        _activeCartStorageKey = key;

        notifyListeners();
        debugPrint('장바구니 복원 완료: 0개 품목 - 상품 조회 생략');

        return true;
      }

      // 서버에서 최신 고객용 상품 목록 조회
      final service = BanchanService();

      final products = await service.fetchBanchanList();

      final loadError = service.lastBanchanLoadError;

      // 상품 조회 실패 시 기존 저장 데이터 보호
      if (loadError != null) {
        debugPrint('장바구니 복원 보류: $loadError');

        return false;
      }

      if (products.isEmpty) {
        debugPrint('장바구니 복원: 현재 고객 노출 상품 0개');
      }

      // 상품 조회 도중 로그인 계정 변경 확인
      final keyAfterLoad = await _cartStorageKey();

      if (keyAfterLoad != key || _cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 로그인 계정 변경');

        return false;
      }

      // 상품 ID 기준 최신 상품 정보 구성
      final latestProducts = <int, Banchan>{
        for (final product in products) product.id: product,
      };

      final restoredItems = <CartItem>[];

      int removedCount = 0;

      for (final saved in savedItems) {
        final productId = saved['productId'];
        final quantity = saved['quantity'];

        final product = latestProducts[productId];

        // 숨김 또는 삭제된 상품 제외
        if (product == null || !product.isVisible) {
          removedCount++;

          continue;
        }

        // 판매중지 상품도 기존 수량 그대로 복원
        restoredItems.add(CartItem(banchan: product, quantity: quantity!));
      }

      // 숨김·삭제 상품이 제거된 경우
      // 변경된 장바구니를 먼저 저장
      if (removedCount > 0) {
        await _saveCart(storageKey: key, itemsToSave: restoredItems);
      }

      // 저장 도중 로그인 계정 변경 확인
      final keyAfterSave = await _cartStorageKey();

      if (keyAfterSave != key || _cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 로그인 계정 변경');

        return false;
      }

      // 저장 성공 및 계정 확인 후 복원 결과 반영
      _items.clear();
      _items.addAll(restoredItems);

      _removedItemsDuringRestore = removedCount;

      // 복원에 성공한 회원의 저장 공간 연결
      _activeCartStorageKey = key;

      notifyListeners();

      debugPrint(
        '장바구니 복원 완료: '
        '${_items.length}개 품목, '
        '제거 $removedCount개 품목',
      );

      return true;
    } catch (e) {
      debugPrint('장바구니 복원 중 오류: $e');

      return false;
    } finally {
      // 성공·실패·계정 변경 여부와 관계없이 복원 잠금 해제
      _isRestoringCart = false;

      // 종료된 복원 작업의 대기 객체 정리
      if (identical(_restoreCompletion, restoreCompletion)) {
        _restoreCompletion = null;
      }

      // 이전 복원 종료를 기다리는 작업에 완료 신호 전달
      if (!restoreCompletion.isCompleted) {
        restoreCompletion.complete();
      }

      notifyListeners();

      debugPrint('장바구니 복원 잠금 해제');
    }
  }

  // 153-12-7-13-9-6-4-4단계:
  // 현재 장바구니 기준 가격 변경 안내 정리
  void _syncPendingPriceChanges() {
    if (_pendingPriceChanges.isEmpty) return;

    final currentItems = <int, CartItem>{
      for (final item in _items) item.banchan.id: item,
    };

    // 장바구니에서 삭제된 상품의 가격 안내 제거
    _pendingPriceChanges.removeWhere(
      (productId, change) => !currentItems.containsKey(productId),
    );

    // 현재 장바구니 수량 및 상품명 반영
    _pendingPriceChanges.updateAll((productId, change) {
      final item = currentItems[productId]!;

      return CartPriceChange(
        productId: change.productId,
        productName: item.banchan.name,
        oldPrice: change.oldPrice,
        newPrice: change.newPrice,
        quantity: item.quantity,
      );
    });
  }

  // 153-12-7-13-9-6-3-6-3-2단계:
  // 고객이 확인하지 않은 상품 변경 내역 누적
  void _accumulateCartChanges({
    required List<CartItem> removedItems,
    required List<CartPriceChange> priceChanges,
  }) {
    // 숨김·삭제 상품 제거 내역 누적
    for (final item in removedItems) {
      _pendingRemovedItems.add(
        CartItem(banchan: item.banchan, quantity: item.quantity),
      );

      // 제거된 상품의 가격 변경 안내는 제외
      _pendingPriceChanges.remove(item.banchan.id);
    }

    // 가격 변경 내역 누적
    for (final change in priceChanges) {
      final previousChange = _pendingPriceChanges[change.productId];

      // 고객이 아직 확인하지 않았다면 최초 가격 유지
      final originalPrice = previousChange?.oldPrice ?? change.oldPrice;

      // 최초 가격으로 돌아온 경우 변경 안내 제거
      if (originalPrice == change.newPrice) {
        _pendingPriceChanges.remove(change.productId);

        continue;
      }

      // 최초 가격과 최신 가격을 기준으로 안내 갱신
      _pendingPriceChanges[change.productId] = CartPriceChange(
        productId: change.productId,
        productName: change.productName,
        oldPrice: originalPrice,
        newPrice: change.newPrice,
        quantity: change.quantity,
      );
    }

    // 현재 장바구니 기준 가격 변경 안내 정리
    _syncPendingPriceChanges();
  }

  // 153-12-7-13-9-6-3-3단계:
  // 장바구니 최신 상품 정보 갱신 및 중복 요청 보호

  Future<CartRefreshResult> refreshCartProducts() async {
    // 장바구니 복원 중 상품 정보 갱신 차단
    if (_isRestoringCart) {
      debugPrint('장바구니 상품 갱신 보류: 장바구니 복원 중');

      return const CartRefreshResult(
        success: false,
        errorMessage: '장바구니를 불러오고 있어요.',
      );
    }
    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-2단계:
    // 실제 주문 처리 중 장바구니 상품 갱신 차단
    if (_isPlacingOrder) {
      debugPrint('장바구니 상품 갱신 보류: 실제 주문 처리 중');

      return const CartRefreshResult(
        success: false,
        errorMessage: '현재 주문을 처리하고 있어요.',
      );
    }

    // 이미 진행 중인 갱신 요청 재사용
    final activeRequest = _activeCartRefresh;

    if (activeRequest != null) {
      debugPrint('장바구니 상품 갱신: 기존 요청 재사용');

      return await activeRequest;
    }

    final sessionVersion = _cartSessionVersion;

    _isRefreshingCart = true;
    _cartRefreshError = null;

    final request = _refreshCartProductsInternal(sessionVersion);

    _activeCartRefresh = request;

    notifyListeners();

    try {
      final result = await request;

      // 현재 로그인 세션에만 갱신 결과 반영
      if (_cartSessionVersion == sessionVersion) {
        _cartRefreshError = result.success ? null : result.errorMessage;
      }

      return result;
    } finally {
      // 이전 로그인 세션의 요청이
      // 새로운 갱신 상태를 초기화하지 않도록 보호
      if (_cartSessionVersion == sessionVersion &&
          identical(_activeCartRefresh, request)) {
        _activeCartRefresh = null;
        _isRefreshingCart = false;

        notifyListeners();
      }
    }
  }

  // 153-12-7-13-9-6-3-3단계:
  // 실제 장바구니 상품 정보 갱신
  Future<CartRefreshResult> _refreshCartProductsInternal(
    int sessionVersion,
  ) async {
    const accountChangedResult = CartRefreshResult(
      success: false,
      errorMessage: '로그인 정보가 변경되었습니다.',
    );

    try {
      final key = await _cartStorageKey();

      // 현재 로그인 회원과 장바구니 복원 회원 일치 확인
      if (key == null ||
          key != _activeCartStorageKey ||
          _cartSessionVersion != sessionVersion) {
        return accountChangedResult;
      }

      // 빈 장바구니는 상품 조회 생략
      if (_items.isEmpty) {
        debugPrint('장바구니 상품 갱신: 빈 장바구니');

        return const CartRefreshResult(success: true);
      }

      // 요청별 서비스 사용으로 조회 오류 상태 분리
      final service = BanchanService();

      final products = await service.fetchBanchanList();

      final loadError = service.lastBanchanLoadError;

      final currentKey = await _cartStorageKey();

      // 조회 도중 로그인 계정 변경 확인
      if (_cartSessionVersion != sessionVersion || currentKey != key) {
        return accountChangedResult;
      }

      // 서버 조회 실패 시 기존 장바구니 보존
      if (loadError != null) {
        debugPrint('장바구니 상품 갱신 실패: $loadError');

        return CartRefreshResult(success: false, errorMessage: loadError);
      }

      // 상품 ID 기준으로 최신 상품 정보 구성
      final latestProducts = <int, Banchan>{
        for (final product in products) product.id: product,
      };

      final updatedItems = <CartItem>[];
      final removedItems = <CartItem>[];
      final stoppedItems = <CartItem>[];
      final priceChanges = <CartPriceChange>[];

      for (final item in _items) {
        final latestProduct = latestProducts[item.banchan.id];

        // 숨김 또는 삭제된 상품은 장바구니 제외
        if (latestProduct == null || !latestProduct.isVisible) {
          removedItems.add(
            CartItem(banchan: item.banchan, quantity: item.quantity),
          );

          continue;
        }

        // 상품 가격 변경 기록
        if (item.banchan.price != latestProduct.price) {
          priceChanges.add(
            CartPriceChange(
              productId: latestProduct.id,
              productName: latestProduct.name,
              oldPrice: item.banchan.price,
              newPrice: latestProduct.price,
              quantity: item.quantity,
            ),
          );
        }

        // 기존 수량을 유지하면서 최신 상품 정보 반영
        final updatedItem = CartItem(
          banchan: latestProduct,
          quantity: item.quantity,
        );

        updatedItems.add(updatedItem);

        // 판매중지 상품은 삭제하지 않고 유지
        if (!latestProduct.isSaleEnabled) {
          stoppedItems.add(
            CartItem(banchan: latestProduct, quantity: item.quantity),
          );
        }
      }

      // 153-12-7-13-9-6-3-4-2단계:
      // 숨김·삭제 상품 제거 결과를 먼저 저장
      if (removedItems.isNotEmpty) {
        await _saveCart(storageKey: key, itemsToSave: updatedItems);
      }

      // 저장 도중 로그인 계정 및 세션 변경 확인
      final keyAfterSave = await _cartStorageKey();

      if (_cartSessionVersion != sessionVersion || keyAfterSave != key) {
        return accountChangedResult;
      }

      // 저장 성공 및 로그인 정보 확인 후
      // 최신 장바구니 정보 반영
      _items.clear();
      _items.addAll(updatedItems);

      // 153-12-7-13-9-6-3-6-3-2단계:
      // 고객 확인 전까지 변경 안내 유지
      _accumulateCartChanges(
        removedItems: removedItems,
        priceChanges: priceChanges,
      );

      notifyListeners();

      debugPrint(
        '장바구니 상품 갱신 완료: '
        '현재 ${_items.length}개, '
        '제거 ${removedItems.length}개, '
        '판매중지 ${stoppedItems.length}개, '
        '가격 변경 ${priceChanges.length}개',
      );

      return CartRefreshResult(
        success: true,
        removedItems: List.unmodifiable(removedItems),
        stoppedItems: List.unmodifiable(stoppedItems),
        priceChanges: List.unmodifiable(priceChanges),
      );
    } catch (e) {
      debugPrint('장바구니 상품 갱신 중 오류: $e');

      return const CartRefreshResult(
        success: false,
        errorMessage:
            '장바구니 정보를 갱신하지 못했습니다. '
            '잠시 후 다시 시도해 주세요.',
      );
    }
  }

  List<CartItem> get items => List.unmodifiable(_items);

  // 153-12-7-13-9-6-4-2단계:
  // 현재 장바구니 판매중지 상품 목록
  List<CartItem> get stoppedCartItems =>
      List.unmodifiable(_items.where((item) => !item.banchan.isSaleEnabled));

  // 현재 장바구니 판매중지 상품 존재 여부
  bool get hasStoppedCartItems =>
      _items.any((item) => !item.banchan.isSaleEnabled);

  // 현재 장바구니 판매중지 상품 품목 수
  int get stoppedCartItemCount => stoppedCartItems.length;

  // 153-12-7-13-9-6-4-5단계:
  // 장바구니 주문 차단 사유 통합 관리

  String? get cartOrderBlockReason {
    // 장바구니 복원 중 신규 주문 차단
    if (_isRestoringCart) {
      return '장바구니를 불러오고 있어요.';
    }
    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-2단계:
    // 실제 주문 처리 중 추가 주문 차단
    if (_isPlacingOrder) {
      return '현재 주문을 처리하고 있어요.';
    }

    // 상품 정보 갱신 중
    if (_isRefreshingCart) {
      return '반찬 정보를 확인하고 있어요.';
    }

    // 상품 정보 갱신 실패
    if (_cartRefreshError != null) {
      return '반찬 정보를 다시 확인해 주세요.';
    }

    // 상품 변경 안내 미확인
    if (hasPendingCartChanges) {
      return '변경된 장바구니 내용을 확인해 주세요.';
    }

    // 빈 장바구니
    if (_items.isEmpty) {
      return '장바구니가 비어 있어요.';
    }

    // 숨김 상품 보호
    if (_items.any((item) => !item.banchan.isVisible)) {
      return '현재 주문할 수 없는 반찬이 있어요.';
    }

    // 판매중지 상품 보호
    if (hasStoppedCartItems) {
      return '판매 준비중인 반찬이 있어요.';
    }

    // 상품별 주문 수량 보호
    if (_items.any((item) => item.quantity < 1 || item.quantity > 99)) {
      return '반찬 주문 수량을 확인해 주세요.';
    }

    // 모든 조건 충족
    return null;
  }

  // 현재 장바구니 주문 가능 여부
  bool get canPlaceOrder => cartOrderBlockReason == null;

  // 153-12-7-13-9-6-3-2단계:
  // 로그인 계정 변경 시 장바구니 갱신 상태 초기화
  void clearCartForAccountChange() {
    _cartSessionVersion++;

    // 이전 회원의 장바구니 저장 공간 연결 해제
    _activeCartStorageKey = null;

    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-5단계:
    // 계정이 변경되어도 진행 중인 실제 주문 잠금은 유지
    // _isPlacingOrder는 기존 주문 함수의 finally에서 해제

    _activeCartRefresh = null;
    _isRefreshingCart = false;
    _cartRefreshError = null;

    // 로그인 복원 안내 초기화
    _removedItemsDuringRestore = 0;

    // 이전 회원의 상품 변경 안내 초기화
    _pendingRemovedItems.clear();
    _pendingPriceChanges.clear();

    _items.clear();

    notifyListeners();
  }

  // 153-12-7-13-9-6-4-3단계:
  // 판매중지·숨김 상품 담기 및 최대 수량 보호
  void addBanchan(Banchan banchan) {
    if (!canModifyCart) return;

    // 판매중지 또는 숨김 상품 담기 차단
    if (!banchan.isSaleEnabled || !banchan.isVisible) {
      return;
    }

    final index = _items.indexWhere((item) => item.banchan.id == banchan.id);

    if (index >= 0) {
      final existingItem = _items[index];

      // 장바구니에 반영된 상품 상태도 확인
      if (!existingItem.banchan.isSaleEnabled ||
          !existingItem.banchan.isVisible) {
        return;
      }

      // 상품별 최대 수량 보호
      if (existingItem.quantity >= 99) {
        return;
      }

      existingItem.quantity++;
    } else {
      _items.add(CartItem(banchan: banchan));
    }

    // 현재 수량 기준 가격 변경 안내 갱신
    _syncPendingPriceChanges();

    // 회원별 장바구니 저장 요청 먼저 등록
    _saveCart();

    // 저장 요청 등록 후 화면 갱신
    notifyListeners();
  }

  // 153-12-7-13-9-6-4-3단계:
  // 판매중지·숨김 상품 수량 증가 차단
  void increaseQuantity(int index) {
    if (!canModifyCart) return;

    if (index < 0 || index >= _items.length) return;

    final item = _items[index];

    // 판매중지 또는 숨김 상품 수량 증가 차단
    if (!item.banchan.isSaleEnabled || !item.banchan.isVisible) {
      return;
    }

    // 상품별 최대 수량 보호
    if (item.quantity >= 99) {
      return;
    }

    item.quantity++;

    // 현재 수량 기준 가격 변경 안내 갱신
    _syncPendingPriceChanges();

    // 회원별 장바구니 저장 요청 먼저 등록
    _saveCart();

    // 저장 요청 등록 후 화면 갱신
    notifyListeners();
  }

  // 153-12-7-13-9-6-4-4단계:
  // 수량 감소 및 상품 제거 시 가격 변경 안내 정리
  void decreaseQuantity(int index) {
    if (!canModifyCart) return;

    if (index < 0 || index >= _items.length) return;

    if (_items[index].quantity > 1) {
      _items[index].quantity--;
    } else {
      _items.removeAt(index);
    }

    // 현재 장바구니 기준 가격 변경 안내 정리
    _syncPendingPriceChanges();

    // 회원별 장바구니 저장 요청 먼저 등록
    _saveCart();

    // 저장 요청 등록 후 화면 갱신
    notifyListeners();
  }

  // 149-7-41-11-6단계: 판매중지 상품 일괄 삭제
  // 153-12-7-13-9-6-4-4단계: 가격 변경 안내 정리
  Future<void> removeCartItemsByProductIds(Set<int> productIds) async {
    if (!canModifyCart) return;

    if (productIds.isEmpty) return;

    _items.removeWhere((item) => productIds.contains(item.banchan.id));

    // 삭제된 상품의 가격 변경 안내 정리
    _syncPendingPriceChanges();

    // 저장 대상 회원 및 장바구니 데이터 먼저 확보
    final saveTask = _saveCart();

    // 화면 갱신
    notifyListeners();

    // 실제 저장 완료 확인
    await saveTask;
  }

  int get totalPrice =>
      _items.fold(0, (sum, item) => sum + item.banchan.price * item.quantity);

  // 149-7-41-10단계: 장바구니 주문 실패 메시지 전달
  String? get lastOrderError => _orderService.lastOrderError;

  Future<bool> placeOrderFromCartWithDetails({
    required String address,
    required String depositor,
    required String recipientName,
    required String recipientPhone,
    String orderMemo = '',

    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-1단계:
    // CartScreen에서 확보한 주문 회원번호 및 JWT 전달
    required String expectedMemberId,
    required String expectedOrderToken,
  }) async {
    // 153-12-7-13-9-6-4-5단계:
    // 공통 주문 가능 여부 확인
    final blockReason = cartOrderBlockReason;

    if (blockReason != null) {
      debugPrint('장바구니 주문 차단: $blockReason');

      return false;
    }

    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-3-4-4단계:
    // 주문 시작 시점의 로그인 세션 확보
    final sessionVersion = _cartSessionVersion;

    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-2단계:
    // 실제 주문 종료 대기 객체 생성
    final orderCompletion = Completer<void>();

    _orderCompletion = orderCompletion;

    // 실제 주문 처리 잠금 활성화
    _isPlacingOrder = true;

    try {
      notifyListeners();

      // 현재 주문 회원의 장바구니 저장 공간 확보
      final storageKey = await _cartStorageKey();

      // 로그인 회원과 장바구니 복원 회원 일치 확인
      if (storageKey == null ||
          storageKey != _activeCartStorageKey ||
          _cartSessionVersion != sessionVersion) {
        debugPrint('⚠️ 주문 요청 차단: 장바구니 회원 정보 불일치');

        return false;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-4-3단계:
      // 주문 시작 회원번호 확보
      const storageKeyPrefix = 'cart_member_';

      // 회원별 장바구니 저장 공간 형식 확인
      if (!storageKey.startsWith(storageKeyPrefix)) {
        debugPrint('⚠️ 주문 요청 차단: 회원 저장 공간 형식 오류');

        return false;
      }

      // 주문을 시작한 회원번호 추출
      final orderMemberId = storageKey.substring(storageKeyPrefix.length);

      // 정상 회원번호 형식 확인
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(orderMemberId)) {
        debugPrint('⚠️ 주문 요청 차단: 회원번호 형식 오류');
        return false;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-2단계:
      // CartScreen과 CartProvider의 주문 회원번호 일치 여부 확인

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-6-3단계:
      // 주문 화면과 CartProvider의 회원번호 필수 일치 검증
      if (expectedMemberId != orderMemberId) {
        debugPrint('⚠️ 주문 요청 차단: 주문 화면과 장바구니 회원 불일치');

        return false;
      }

      // 기존 장바구니 저장 작업 완료 확인
      await waitForCartSave(storageKey: storageKey);

      // 주문 요청 이전 회원 및 세션 재확인
      final isCurrentSession = await _isOrderSessionCurrent(
        sessionVersion: sessionVersion,
        storageKey: storageKey,
      );

      if (!isCurrentSession || _cartSessionVersion != sessionVersion) {
        debugPrint('⚠️ 주문 요청 차단: 로그인 정보 변경');

        return false;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-4-4단계:
      // 주문 회원과 일치하는 JWT 인증정보 확보
      final orderToken = await AuthService.captureOrderToken(
        expectedMemberId: orderMemberId,
      );

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-4-5단계:
      // 주문 인증정보 확보 실패 시 실제 주문 요청 차단
      if (orderToken == null || orderToken.trim().isEmpty) {
        debugPrint('⚠️ 주문 요청 차단: 주문 회원 인증정보 확인 실패');

        return false;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-3단계:
      // CartScreen과 CartProvider의 주문 JWT 일치 여부 확인

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-6-4단계:
      // 주문 화면과 CartProvider의 JWT 필수 일치 검증
      if (expectedOrderToken != orderToken) {
        debugPrint('⚠️ 주문 요청 차단: 주문 화면과 장바구니 JWT 불일치');

        return false;
      }

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-5단계:
      // 주문 요청 직전 회원 및 JWT 인증정보 재확인
      final currentOrderToken = await AuthService.captureOrderToken(
        expectedMemberId: orderMemberId,
      );

      // 주문 시작 이후 로그인 세션 및 JWT 변경 여부 확인
      if (_cartSessionVersion != sessionVersion ||
          currentOrderToken == null ||
          currentOrderToken != orderToken) {
        debugPrint('⚠️ 주문 요청 차단: 주문 준비 중 로그인 인증정보 변경');

        return false;
      }

      // 실제 주문 요청 데이터 생성
      final request = OrderRequest(
        deliveryAddress: address.trim(),
        depositorName: depositor.trim(),
        recipientName: recipientName.trim(),
        recipientPhone: recipientPhone.trim(),
        orderMemo: orderMemo.trim(),
        items: _items
            .map(
              (item) => OrderItemRequest(
                id: item.banchan.id,
                quantity: item.quantity,
              ),
            )
            .toList(),
      );

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-6단계:
      // 주문 회원과 일치하는 JWT를 직접 전달하여 주문 요청
      final success = await _orderService.createOrder(
        request,
        orderToken: orderToken,
      );

      if (success) {
        // 주문 응답 대기 중 로그인 정보 변경 여부 확인
        final isCurrentSessionAfterOrder = await _isOrderSessionCurrent(
          sessionVersion: sessionVersion,
          storageKey: storageKey,
        );

        // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-1단계:
        // 정상 주문 응답 이후 주문 회원 및 JWT 인증정보 재확인
        final responseOrderToken = await AuthService.captureOrderToken(
          expectedMemberId: orderMemberId,
        );

        // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-4단계:
        // 주문 요청 당시 회원, 세션 및 JWT 일치 여부 확인
        final canApplyOrderToCurrentCart =
            isCurrentSessionAfterOrder &&
            _cartSessionVersion == sessionVersion &&
            responseOrderToken != null &&
            responseOrderToken == orderToken;

        // 동일 회원 및 로그인 세션일 때만 현재 장바구니 정리
        if (canApplyOrderToCurrentCart) {
          _items.clear();

          notifyListeners();

          debugPrint('정상 주문 접수: 현재 장바구니 정리 완료');
        } else {
          debugPrint(
            '⚠️ 주문 접수 성공: 로그인 인증정보 변경으로 '
            '현재 장바구니 반영 생략',
          );
        }

        // 로그인 계정 변경 여부와 관계없이
        // 실제 주문을 요청한 회원의 저장 공간에만 반영
        await _saveCart(
          storageKey: storageKey,
          itemsToSave: const <CartItem>[],
        );

        debugPrint('정상 주문 접수: 주문 회원의 장바구니 저장 정리 완료');
      }

      return success;
    } finally {
      // 실제 주문 처리 종료 및 잠금 해제
      _isPlacingOrder = false;

      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-6-2-2단계:
      // 종료된 주문의 대기 객체 정리
      if (identical(_orderCompletion, orderCompletion)) {
        _orderCompletion = null;
      }

      // 주문 종료를 기다리는 작업에 완료 신호 전달
      if (!orderCompletion.isCompleted) {
        orderCompletion.complete();
      }

      notifyListeners();

      debugPrint('실제 주문 처리 잠금 해제');
    }
  }
}

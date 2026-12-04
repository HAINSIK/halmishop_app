import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/banchan_model.dart';
import 'models/order_model.dart';
import 'services/banchan_service.dart';
import 'services/order_service.dart';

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

  bool get isRefreshingCart => _isRefreshingCart;

  String? get cartRefreshError => _cartRefreshError;

  // 153-12-7-13-9-6-3-4-2단계:
  // 상품 정보 갱신 중 장바구니 변경 차단
  bool get canModifyCart => !_isRefreshingCart;

  Future<void> _pendingCartSave = Future.value();

  Future<String?> _cartStorageKey() async {
    final prefs = await SharedPreferences.getInstance();

    final memberId = prefs.getString('member_id');

    if (memberId == null || memberId.isEmpty) {
      return null;
    }

    return 'cart_member_$memberId';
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

    // 이미 확인된 회원 저장 공간이 있으면 사용
    final Future<String?> keyFuture = storageKey != null
        ? Future<String?>.value(storageKey)
        : _cartStorageKey();

    // 기존 저장 요청과 순차적으로 처리
    final saveTask = _pendingCartSave
        .catchError((Object error) {
          debugPrint('이전 장바구니 저장 오류: $error');
        })
        .then((_) async {
          final key = await keyFuture;

          if (key == null || key.isEmpty) {
            throw StateError('장바구니 회원 저장 공간을 확인할 수 없습니다.');
          }

          final prefs = await SharedPreferences.getInstance();

          final saved = await prefs.setString(key, encodedData);

          // 실제 저장 결과 확인
          if (!saved) {
            throw StateError('장바구니 저장에 실패했습니다.');
          }

          debugPrint('장바구니 저장 성공: ${cartData.length}개 품목');
        });

    _pendingCartSave = saveTask;

    // await 없이 호출하는 기존 함수의 비동기 오류 보호
    saveTask.catchError((Object error) {
      debugPrint('장바구니 저장 실패: $error');
    });

    return saveTask;
  }

  Future<void> waitForCartSave() async {
    try {
      await _pendingCartSave;
      debugPrint('장바구니 저장 작업 완료');
    } catch (e) {
      debugPrint('장바구니 저장 대기 중 오류: $e');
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

  // 153-12-7-13-9-6-3-5단계:
  // 로그인 복원 및 숨김·삭제 상품 영구 제거
  Future<bool> restoreCart() async {
    final sessionVersion = _cartSessionVersion;

    try {
      final key = await _cartStorageKey();

      if (key == null || _cartSessionVersion != sessionVersion) {
        return false;
      }

      // 이전 장바구니 저장 작업 완료 후 복원
      await waitForCartSave();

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

      if (key == null || _cartSessionVersion != sessionVersion) {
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

    notifyListeners();

    _saveCart();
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

    notifyListeners();

    _saveCart();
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

    notifyListeners();

    _saveCart();
  }

  // 149-7-41-11-6단계: 판매중지 상품 일괄 삭제
  // 153-12-7-13-9-6-4-4단계: 가격 변경 안내 정리
  Future<void> removeCartItemsByProductIds(Set<int> productIds) async {
    if (!canModifyCart) return;

    if (productIds.isEmpty) return;

    _items.removeWhere((item) => productIds.contains(item.banchan.id));

    // 삭제된 상품의 가격 변경 안내 정리
    _syncPendingPriceChanges();

    notifyListeners();

    await _saveCart();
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
  }) async {
    // 153-12-7-13-9-6-4-5단계:
    // 공통 주문 가능 여부 확인
    final blockReason = cartOrderBlockReason;

    if (blockReason != null) {
      debugPrint('장바구니 주문 차단: $blockReason');

      return false;
    }

    final request = OrderRequest(
      deliveryAddress: address.trim(),
      depositorName: depositor.trim(),
      recipientName: recipientName.trim(),
      recipientPhone: recipientPhone.trim(),
      orderMemo: orderMemo.trim(),
      items: _items
          .map(
            (item) =>
                OrderItemRequest(id: item.banchan.id, quantity: item.quantity),
          )
          .toList(),
    );
    final success = await _orderService.createOrder(request);
    if (success) {
      _items.clear();
      notifyListeners();

      await _saveCart();
    }
    return success;
  }
}

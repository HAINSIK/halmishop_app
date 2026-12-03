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
  final BanchanService _banchanService = BanchanService();

  // 153-12-7-13-9-6-3-2단계:
  // 장바구니 최신 상품 정보 갱신 상태
  Future<CartRefreshResult>? _activeCartRefresh;

  bool _isRefreshingCart = false;

  String? _cartRefreshError;

  // 로그인 계정 변경 시 이전 조회 결과 반영 방지
  int _cartSessionVersion = 0;

  bool get isRefreshingCart => _isRefreshingCart;

  String? get cartRefreshError => _cartRefreshError;

  Future<void> _pendingCartSave = Future.value();

  Future<String?> _cartStorageKey() async {
    final prefs = await SharedPreferences.getInstance();

    final memberId = prefs.getString('member_id');

    if (memberId == null || memberId.isEmpty) {
      return null;
    }

    return 'cart_member_$memberId';
  }

  Future<void> _saveCart() {
    // 저장 요청 시점의 장바구니 데이터를 미리 복사
    final cartData = _items.map((item) {
      return {'productId': item.banchan.id, 'quantity': item.quantity};
    }).toList();

    final encodedData = jsonEncode(cartData);

    // 저장 요청을 순서대로 실행
    final keyFuture = _cartStorageKey();

    final saveTask = _pendingCartSave
        .catchError((Object error) {
          debugPrint('이전 장바구니 저장 오류: $error');
        })
        .then((_) async {
          // 저장 요청이 발생했을 때의 회원 저장 공간 사용
          final key = await keyFuture;
          if (key == null) return;

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, encodedData);
        });

    _pendingCartSave = saveTask;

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

  Future<bool> restoreCart() async {
    final key = await _cartStorageKey();

    if (key == null) return false;

    final savedItems = await _loadSavedCart(key);

    // 저장 데이터 읽기 실패 시 복원 보류
    if (savedItems == null) {
      debugPrint('장바구니 복원 보류: 저장 데이터 읽기 실패');
      return false;
    }

    // 153-12-7-13-9-4-7-7-4-10-2-5단계:
    // 장바구니 복원 중 로그인 계정 변경 확인
    if (await _cartStorageKey() != key) {
      debugPrint('장바구니 복원 취소: 로그인 계정 변경');
      return false;
    }

    // 복원할 품목이 없으면 상품 목록 조회 생략
    if (savedItems.isEmpty) {
      _items.clear();

      notifyListeners();

      debugPrint('장바구니 복원 완료: 0개 품목 - 상품 조회 생략');

      return true;
    }

    // 서버에서 최신 상품 목록 가져오기
    final products = await _banchanService.fetchBanchanList();

    // 153-12-7-13-9-4-7-7-4-10-2-6단계:
    // 정상 상품 0개와 상품 조회 실패 구분
    final loadError = _banchanService.lastBanchanLoadError;

    // 상품 조회 실패 시 기존 장바구니 저장 데이터 보호
    if (loadError != null) {
      debugPrint('장바구니 복원 보류: $loadError');
      return false;
    }

    // 정상 조회 결과 상품이 0개인 경우
    if (products.isEmpty) {
      debugPrint('장바구니 복원: 현재 고객 노출 상품 0개');
    }

    // 비동기 작업 중 로그인 계정이 바뀌었는지 확인
    if (await _cartStorageKey() != key) {
      debugPrint('장바구니 복원 취소: 로그인 계정 변경');
      return false;
    }

    final List<CartItem> restoredItems = [];

    for (final saved in savedItems) {
      final productId = saved['productId'];
      final quantity = saved['quantity'];

      for (final product in products) {
        if (product.id == productId) {
          restoredItems.add(CartItem(banchan: product, quantity: quantity!));
          break;
        }
      }
    }

    _items.clear();
    _items.addAll(restoredItems);

    notifyListeners();

    debugPrint('장바구니 복원 완료: ${_items.length}개 품목');

    return true;
  }

  List<CartItem> get items => List.unmodifiable(_items);

  // 153-12-7-13-9-6-3-2단계:
  // 로그인 계정 변경 시 장바구니 갱신 상태 초기화
  void clearCartForAccountChange() {
    _cartSessionVersion++;

    _activeCartRefresh = null;
    _isRefreshingCart = false;
    _cartRefreshError = null;

    _items.clear();

    notifyListeners();
  }

  void addBanchan(Banchan banchan) {
    final index = _items.indexWhere((item) => item.banchan.id == banchan.id);

    if (index >= 0) {
      _items[index].quantity++;
    } else {
      _items.add(CartItem(banchan: banchan));
    }

    notifyListeners();

    _saveCart();
  }

  void increaseQuantity(int index) {
    if (index < 0 || index >= _items.length) return;
    _items[index].quantity++;
    notifyListeners();
    _saveCart();
  }

  void decreaseQuantity(int index) {
    if (index < 0 || index >= _items.length) return;
    if (_items[index].quantity > 1) {
      _items[index].quantity--;
    } else {
      _items.removeAt(index);
    }
    notifyListeners();
    _saveCart();
  }

  // 149-7-41-11-6단계: 판매중지 상품 일괄 삭제
  Future<void> removeCartItemsByProductIds(Set<int> productIds) async {
    if (productIds.isEmpty) return;

    _items.removeWhere((item) => productIds.contains(item.banchan.id));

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
    if (_items.isEmpty) return false;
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

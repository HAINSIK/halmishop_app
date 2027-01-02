import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/banchan_model.dart';
import 'models/order_model.dart';
import 'services/banchan_service.dart';
import 'services/product_option_service.dart';
import 'services/order_service.dart';
import 'services/auth_service.dart';
import 'models/product_option_model.dart';

// 5-7-4-7-3-6-2-3-5-3-1단계:
// 로그아웃 전체 진행 구간의 FCM 세션 보호
import 'notification_service.dart';
// 153-15-4-1-5-2단계:
// 웹 관리자 알림 로그아웃 세션 보호
import 'services/admin_notification_polling_service.dart';

// 153-12-7-13-10-3-2단계:
// 구매 옵션별 장바구니 품목 모델 확장
class CartItem {
  final Banchan banchan;

  // 고객이 선택한 구매 옵션
  final ProductOption? option;

  // 구매 옵션별 수량
  int quantity;

  // 반찬 및 구매 옵션별 개별 요청사항
  String itemMemo;

  CartItem({
    required this.banchan,
    this.option,
    this.quantity = 1,
    this.itemMemo = '',
  });

  // 상품 ID
  int get productId => banchan.id;

  // 구매 옵션 ID
  int? get optionId => option?.id;

  // 상품 및 구매 옵션별 고유 식별값
  String get itemKey => '$productId:${optionId ?? 0}';

  // 구매 옵션 적용 여부
  bool get hasPurchaseOption => option != null;

  // 구매 옵션 1개당 가격
  int get unitPrice => option?.regularPrice ?? banchan.price;

  // 구매 옵션별 내용량
  String get netWeight => option?.netWeight ?? banchan.netWeight;

  // 구매 옵션별 상품 합계
  int get subtotal => unitPrice * quantity;

  // 고객 노출 여부
  bool get isVisible => banchan.isVisible;

  // 상품 및 구매 옵션 판매 가능 여부
  bool get isSaleEnabled =>
      banchan.isSaleEnabled && (option?.isSaleEnabled ?? false);

  // 정상 구매 옵션 여부
  bool get hasValidPurchaseOption {
    final selectedOption = option;

    return selectedOption != null &&
        selectedOption.id > 0 &&
        selectedOption.productId == banchan.id &&
        selectedOption.regularPrice > 0 &&
        selectedOption.netWeight.trim().isNotEmpty;
  }
}

// 153-12-7-13-10-3-5-3-2단계:
// 장바구니 구매 옵션별 가격 및 내용량 변경 정보
class CartPriceChange {
  final int productId;
  final int? optionId;
  final String productName;

  final int oldPrice;
  final int newPrice;

  final String oldNetWeight;
  final String newNetWeight;

  final int quantity;

  const CartPriceChange({
    required this.productId,
    this.optionId,
    required this.productName,
    required this.oldPrice,
    required this.newPrice,
    this.oldNetWeight = '',
    this.newNetWeight = '',
    required this.quantity,
  });

  // 상품 및 구매 옵션별 고유 식별값
  String get itemKey => '$productId:${optionId ?? 0}';

  // 가격 변경 여부
  bool get hasPriceChanged => oldPrice != newPrice;

  // 내용량 변경 여부
  bool get hasNetWeightChanged => oldNetWeight != newNetWeight;

  // 가격 또는 내용량 변경 여부
  bool get hasChanged => hasPriceChanged || hasNetWeightChanged;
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

  // 153-12-7-13-10-3-5-1단계:
  // 장바구니 구매 옵션 일괄 조회 서비스
  final ProductOptionService _productOptionService = ProductOptionService();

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

  // 153-12-7-13-10-3-5-3-2단계:
  // 상품 ID 및 구매 옵션 ID 기준 변경 안내 관리
  final Map<String, CartPriceChange> _pendingPriceChanges = {};

  // 153-12-7-13-10-3-5-4-5단계:
  // 구매 옵션 변경 안내 확인 및 저장 진행 상태
  bool _isConfirmingCartChanges = false;

  // 153-12-7-13-10-3-5-4-6단계:
  // 변경 안내 확인 작업 종료 대기
  Completer<void>? _cartChangeConfirmationCompletion;

  bool get isConfirmingCartChanges => _isConfirmingCartChanges;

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

  // 153-12-7-13-10-3-5-3-5단계:
  // 고객 변경 안내 확인 및 최신 구매 옵션 정보 저장
  Future<void> dismissCartChangeNotice() async {
    if (!canModifyCart) return;

    if (!hasPendingCartChanges) return;

    final key = _activeCartStorageKey;

    if (key == null) return;

    final sessionVersion = _cartSessionVersion;

    // 저장 실패 시 복구할 변경 내역 보관
    final previousChanges = Map<String, CartPriceChange>.of(
      _pendingPriceChanges,
    );

    final previousRemovedItems = List<CartItem>.of(_pendingRemovedItems);

    // 변경 안내 확인 작업 종료 대기 객체 생성
    final confirmationCompletion = Completer<void>();

    _cartChangeConfirmationCompletion = confirmationCompletion;

    // 변경 안내 확인 중 중복 조작 방지
    _isConfirmingCartChanges = true;

    // 고객 확인 처리
    _pendingPriceChanges.clear();
    _pendingRemovedItems.clear();

    notifyListeners();

    try {
      // 고객이 확인한 최신 가격 및 내용량 저장
      await _saveCart(storageKey: key);

      if (_cartSessionVersion != sessionVersion ||
          _activeCartStorageKey != key) {
        return;
      }

      notifyListeners();
    } catch (e) {
      if (_cartSessionVersion != sessionVersion ||
          _activeCartStorageKey != key) {
        return;
      }

      // 저장 실패 시 기존 변경 안내 복구
      for (final entry in previousChanges.entries) {
        _pendingPriceChanges.putIfAbsent(entry.key, () => entry.value);
      }

      _pendingRemovedItems.insertAll(0, previousRemovedItems);

      _syncPendingPriceChanges();

      // 실패한 저장 재시도 데이터도 미확인 상태로 갱신
      try {
        await _saveCart(storageKey: key);
      } catch (_) {
        // 기존 회원별 저장 재시도 구조에서 처리
      }

      if (_cartSessionVersion != sessionVersion ||
          _activeCartStorageKey != key) {
        return;
      }

      debugPrint('장바구니 변경 확인 저장 실패: $e');

      notifyListeners();
    } finally {
      // 현재 변경 안내 확인 작업 종료 처리
      if (identical(
        _cartChangeConfirmationCompletion,
        confirmationCompletion,
      )) {
        _cartChangeConfirmationCompletion = null;
        _isConfirmingCartChanges = false;
      }

      // 로그아웃 등에서 대기 중인 작업 해제
      if (!confirmationCompletion.isCompleted) {
        confirmationCompletion.complete();
      }

      notifyListeners();
    }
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
      _pendingLogoutRecoveryMemberId == null &&
      !_isRefreshingCart &&
      !_isPlacingOrder &&
      !_isRestoringCart &&
      !_isLoggingOut &&
      !_isConfirmingCartChanges;

  // 153-15-5-6-5-10-4-6-5-2-4단계:
  // FCM 화면 이동 시 로그아웃 진행 및 복구 상태 확인
  bool get isLogoutInProgressOrRecoveryPending =>
      _isLoggingOut || _pendingLogoutRecoveryMemberId != null;

  bool _isLoggingOut = false;

  // 5-7-4-7-2-3-2-3단계:
  // 인증정보 삭제 실패 후 로그아웃 복구 대상 보관
  String? _pendingLogoutRecoveryMemberId;
  int? _pendingLogoutRecoverySessionVersion;
  String? _pendingLogoutRecoveryToken;

  // 5-7-4-7-2-3-4-1단계:
  // 로그아웃 복구 대기 정보 공통 초기화
  void _clearPendingLogoutRecovery() {
    _pendingLogoutRecoveryMemberId = null;
    _pendingLogoutRecoverySessionVersion = null;
    _pendingLogoutRecoveryToken = null;
  }

  final Map<String, Future<void>> _pendingCartSaves = {};
  static final _storageKeyPattern = RegExp(r"^cart_member_[1-9][0-9]*$");

  // 장바구니 저장 실패 시 회원별 재시도 데이터 보관
  final Map<String, String> _failedCartSaves = {};

  Future<String?> _cartStorageKey() async {
    final prefs = await SharedPreferences.getInstance();

    final memberId = prefs.getString('member_id');

    if (memberId == null) {
      return null;
    }

    final key = 'cart_member_$memberId';
    return _storageKeyPattern.hasMatch(key) ? key : null;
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
  Future<void> _saveCart({
    String? storageKey,
    List<CartItem>? itemsToSave,
    Map<String, CartPriceChange>? changesToPreserve,
  }) {
    // 저장 요청 시점의 장바구니 데이터 복사
    final sourceItems = itemsToSave ?? _items;

    // 153-12-7-13-10-3-5-3-5단계:
    // 고객이 확인하지 않은 최초 가격 및 내용량 보호
    final pendingChanges = changesToPreserve ?? _pendingPriceChanges;

    final cartData = sourceItems.map((item) {
      final pendingChange = pendingChanges[item.itemKey];

      return <String, dynamic>{
        'productId': item.productId,
        'productName': item.banchan.name,
        'optionId': item.optionId,
        'quantity': item.quantity,

        // 고객 확인 전까지 최초 가격 유지
        'regularPrice': pendingChange?.oldPrice ?? item.unitPrice,

        // 고객 확인 전까지 최초 내용량 유지
        'netWeight': pendingChange?.oldNetWeight ?? item.netWeight,

        'itemMemo': item.itemMemo,
      };
    }).toList();

    final encodedData = jsonEncode(cartData);

    // 저장 요청 시점의 회원 저장 공간 고정
    final key = storageKey ?? _activeCartStorageKey;
    if (key == null || !_storageKeyPattern.hasMatch(key)) {
      throw StateError('장바구니 회원 저장 공간을 확인할 수 없습니다.');
    }

    return _queueCartSave(key, () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final saved = await prefs.setString(key, encodedData);
        if (!saved) {
          throw StateError('장바구니 저장에 실패했습니다.');
        }
        _failedCartSaves.remove(key);
      } catch (error) {
        _failedCartSaves[key] = encodedData;
        rethrow;
      }
    });
  }

  Future<void> _queueCartSave(
    String storageKey,
    Future<void> Function() operation,
  ) {
    final previous = _pendingCartSaves[storageKey] ?? Future<void>.value();
    final task = previous.then((_) => operation());
    // 호출자에게는 이 작업의 오류를 전달하고, 다음 작업은 계속 진행한다.
    final tail = task.then<void>(
      (_) {},
      onError: (Object error) {
        debugPrint('장바구니 저장 작업 실패: ${error.runtimeType}');
      },
    );
    _pendingCartSaves[storageKey] = tail;
    unawaited(
      tail.then((_) {
        if (identical(_pendingCartSaves[storageKey], tail)) {
          _pendingCartSaves.remove(storageKey);
        }
      }),
    );
    return task;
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

  Future<void> waitForCartSave({required String storageKey}) async {
    if (!_storageKeyPattern.hasMatch(storageKey)) {
      throw ArgumentError('장바구니 회원 저장 공간 형식 오류');
    }
    await _queueCartSave(storageKey, () => _retryFailedCartSaves(storageKey));
  }

  // 5-7-4-7-2-3-4-2단계:
  // 공통 인증 대기열을 이용한 로그아웃 복구 재시도
  Future<bool> _retryPendingLogoutRecovery({
    required int sessionVersion,
  }) async {
    final memberId = _pendingLogoutRecoveryMemberId;
    final recoverySessionVersion = _pendingLogoutRecoverySessionVersion;
    final recoveryToken = _pendingLogoutRecoveryToken;

    if (memberId == null ||
        recoveryToken == null ||
        recoverySessionVersion != sessionVersion ||
        _cartSessionVersion != sessionVersion) {
      return false;
    }

    final storageKey = 'cart_member_$memberId';

    // 기존 회원의 장바구니 저장 완료 확인
    await waitForCartSave(storageKey: storageKey);

    if (_cartSessionVersion != sessionVersion) {
      return false;
    }

    // 인증정보 재조회 및 복구를 공통 대기열에서 처리
    final recovered = await AuthService().recoverPendingLogout(
      expectedMemberId: memberId,
      expectedToken: recoveryToken,
      isSessionCurrent: () => _cartSessionVersion == sessionVersion,
    );

    if (!recovered || _cartSessionVersion != sessionVersion) {
      return false;
    }

    // 새로운 로그인 인증정보 존재 여부 확인
    final prefs = await SharedPreferences.getInstance();

    if (prefs.getString('jwt_token') != null ||
        prefs.getString('member_id') != null ||
        _cartSessionVersion != sessionVersion) {
      return false;
    }

    // 메모리 장바구니 및 복구 대기 정보 초기화
    clearCartForAccountChange();

    // 5-7-4-7-3-6-2-3-5-5-5-3단계:
    // 로그아웃 재시도 복구 성공 후 FCM 복구 대기 잠금 해제
    NotificationService.setFcmLogoutRecoveryPending(false);

    debugPrint('✅ 로그아웃 인증정보 재시도 복구 완료');

    return true;
  }

  // ==========================================
  // 153-15-6-4-5-7-5-3-1단계:
  // 재로그인 필요 세션의 알림 복구 차단
  //
  // 비밀번호 변경 성공
  // JWT 인증 만료
  // 비밀번호 변경 결과 확인 불가
  //
  // 위 상황에서 기존 FCM 및 관리자 알림
  // 세션을 다시 활성화하지 않도록 보호
  // ==========================================

  bool _isPasswordSessionRecoveryBlocked({
    required String? expectedMemberId,
    required String? expectedToken,
  }) {
    if (expectedMemberId == null || expectedToken == null) {
      return false;
    }

    return AuthService().requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    );
  }

  // ==========================================
  // 153-15-4-1-5-4-1단계:
  // 로그아웃 실패 후 웹 관리자 알림 복구
  //
  // 기존 기준점 및 알림 대기열 유지
  // 동일 관리자 인증 세션만 복구 허용
  // ==========================================

  Future<void> _restoreAdminPollingAfterFailedLogout({
    required String? expectedMemberId,
    required String? expectedToken,
    required int sessionVersion,
  }) async {
    // ==========================================
    // 153-15-6-4-5-7-5-3-2단계:
    // 재로그인 필요 세션의 Polling 복구 차단
    // ==========================================

    if (_isPasswordSessionRecoveryBlocked(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    )) {
      debugPrint('ℹ️ 재로그인 필요 세션: 관리자 알림 복구 차단');

      return;
    }

    // 기존 장바구니 세션 및 복구 대기 상태 확인
    if (_cartSessionVersion != sessionVersion ||
        _pendingLogoutRecoveryMemberId != null ||
        NotificationService.isFcmLogoutRecoveryPending) {
      return;
    }

    final pollingService = AdminNotificationPollingService.instance;

    // 기존 Polling 일시 중단 상태 확인
    if (pollingService.status != AdminNotificationPollingStatus.paused) {
      return;
    }

    try {
      // 기존 관리자 세션 검증 및 Polling 복구
      final resumed = await pollingService.resume(
        memberId: expectedMemberId,
        token: expectedToken,
      );

      // 복구 도중 장바구니 세션 변경 확인
      if (_cartSessionVersion != sessionVersion) {
        return;
      }

      if (resumed) {
        debugPrint('✅ 로그아웃 실패 후 관리자 알림 Polling 복구 완료');
      } else {
        debugPrint('ℹ️ 관리자 알림 Polling 복구 미실행');
      }
    } catch (error) {
      // Polling 복구 실패가 기존 로그아웃 처리를
      // 방해하지 않도록 독립적으로 예외 처리
      debugPrint(
        '⚠️ 관리자 알림 Polling 복구 오류: '
        '${error.runtimeType}',
      );
    }
  }

  // ==========================================
  // 153-15-6-4-5-7-5-5-1단계:
  // 비밀번호 변경 및 인증 만료 전용 로그아웃
  //
  // 재로그인 필요 세션만 종료 허용
  // 다른 회원 및 새로운 JWT 보호
  // 기존 회원별 장바구니 저장 기능 재사용
  // 기존 FCM 로그아웃 기능 재사용
  // 인증정보 일부 삭제 실패 복구 지원
  // ==========================================

  Future<bool> logoutForPasswordReLogin({
    required String expectedMemberId,
    required String expectedToken,
  }) async {
    final authService = AuthService();

    // 1. 중복 로그아웃 방지
    if (_isLoggingOut) {
      return false;
    }

    // 2. 재로그인 필요 세션 확인
    if (!authService.requiresPasswordReLogin(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,
    )) {
      return false;
    }

    // 3. 인증정보 일부 삭제 실패 복구 대상 확인
    final isMatchingPendingRecovery =
        _pendingLogoutRecoveryMemberId == expectedMemberId &&
        _pendingLogoutRecoveryToken == expectedToken &&
        _pendingLogoutRecoverySessionVersion == _cartSessionVersion;

    // 4. 정상 로그아웃 대상 세션 확인
    //
    // 일부 인증정보 삭제 실패 복구인 경우에는
    // 기존 JWT가 이미 삭제되었을 수 있으므로
    // 기존 복구 기능에서 최종 검증

    if (!isMatchingPendingRecovery) {
      final isSessionCurrent = await authService
          .isPasswordReLoginSessionCurrent(
            expectedMemberId: expectedMemberId,
            expectedToken: expectedToken,
          );

      if (!isSessionCurrent) {
        return false;
      }
    }

    // 5. 기존 장바구니 저장 및 로그아웃 기능 재사용
    return await logoutWithCartSaved(
      expectedMemberId: expectedMemberId,
      expectedToken: expectedToken,

      beforeLogout: (memberId, jwtToken) async {
        // 6. 로그아웃 대상 세션 재확인
        if (memberId != expectedMemberId || jwtToken != expectedToken) {
          throw StateError('비밀번호 변경 로그아웃 대상 세션 불일치');
        }

        // 7. 기존 FCM 연결 해제 및 기기 토큰 삭제
        //
        // 서버에서 JWT가 이미 무효화되었을 수 있음
        // FCM 서버 연결 해제 실패 결과만으로
        // 기존 인증정보 삭제를 중단하지 않음

        final fcmReleased = await NotificationService.unregisterAndDeleteToken(
          expectedMemberId: memberId,
          expectedToken: jwtToken,
        );

        if (!fcmReleased) {
          debugPrint(
            'ℹ️ 재로그인 처리 중 FCM 연결 해제 '
            '또는 기기 토큰 삭제 미완료',
          );
        }
      },
    );
  }

  // 5-7-4-5단계:
  // 회원별 장바구니 저장 및 로그아웃 인증정보 보호
  Future<bool> logoutWithCartSaved({
    required Future<void> Function(String memberId, String jwtToken)
    beforeLogout,

    // ==========================================
    // 153-15-6-4-5-7-5-1-1단계:
    // 비밀번호 변경 후 로그아웃 대상 세션 지정
    //
    // 일반 로그아웃은 기존 방식 유지
    // 비밀번호 변경 후 로그아웃은
    // 요청 시작 회원 및 JWT를 명시적으로 지정
    // ==========================================
    String? expectedMemberId,
    String? expectedToken,
  }) async {
    // 중복 로그아웃 방지
    if (_isLoggingOut) return false;

    // 지정된 로그아웃 대상 인증정보 검증
    // 회원번호와 JWT는 반드시 함께 전달

    if ((expectedMemberId == null) != (expectedToken == null)) {
      return false;
    }

    if (expectedMemberId != null && expectedToken != null) {
      if (!RegExp(r'^[1-9][0-9]*$').hasMatch(expectedMemberId) ||
          expectedToken.trim().isEmpty ||
          AuthService.extractMemberIdFromJwt(expectedToken) !=
              expectedMemberId) {
        return false;
      }
    }

    // ==========================================
    // 153-15-6-4-5-7-5-1-3단계:
    // 로그아웃 잠금 활성화 전 지정 세션 확인
    //
    // 다른 회원 및 새로운 JWT의
    // FCM·관리자 알림 세션 보호
    // ==========================================

    if (expectedMemberId != null && expectedToken != null) {
      // ==========================================
      // 153-15-6-4-5-7-5-2-2단계:
      // 인증정보 일부 삭제 실패 복구 보호
      //
      // JWT가 이미 삭제된 경우에도
      // 동일 세션의 기존 복구 기능 사용 허용
      // ==========================================

      final isMatchingPendingRecovery =
          _pendingLogoutRecoveryMemberId == expectedMemberId &&
          _pendingLogoutRecoveryToken == expectedToken &&
          _pendingLogoutRecoverySessionVersion == _cartSessionVersion;

      if (!isMatchingPendingRecovery) {
        final currentMemberId = await AuthService.captureOrderMemberId();

        if (currentMemberId != expectedMemberId) {
          return false;
        }

        final currentToken = await AuthService.captureOrderToken(
          expectedMemberId: expectedMemberId,
        );

        if (currentToken != expectedToken) {
          return false;
        }
      }
    }

    // 비동기 세션 확인 도중 다른 로그아웃이
    // 시작되었는지 다시 확인
    if (_isLoggingOut) {
      return false;
    }

    // 5-7-4-7-3-6-2-3-5-3-2단계:
    // 로그아웃 시작 시 FCM 등록 잠금 활성화
    if (!NotificationService.beginFcmLogout()) {
      debugPrint('⚠️ FCM 로그아웃 작업이 이미 진행 중입니다.');
      return false;
    }

    final sessionVersion = _cartSessionVersion;

    // 5-7-4-7-3-6-2-3-5-5-6-4-1단계:
    // 로그아웃 실패 후 FCM 등록 복구 대상 정보 보관
    String? fcmRecoveryMemberId;
    String? fcmRecoveryToken;

    // 인증정보 삭제 작업 시작 여부
    bool hasAuthLogoutStarted = false;

    // ==========================================
    // 153-15-6-4-5-7-5-4-1단계:
    // 로그아웃 실패 후 알림 복구 가능 여부
    //
    // 지정된 로그아웃 대상 또는
    // 실제 확보한 로그아웃 세션 기준으로 확인
    //
    // 일반 로그아웃 복구 기능 유지
    // 재로그인 필요 세션 복구 차단
    // ==========================================

    bool isNotificationRecoveryBlocked() {
      return _isPasswordSessionRecoveryBlocked(
        expectedMemberId: expectedMemberId ?? fcmRecoveryMemberId,
        expectedToken: expectedToken ?? fcmRecoveryToken,
      );
    }

    _isLoggingOut = true;

    try {
      // 153-15-4-1-5-2단계:
      // 로그아웃 시작 즉시 관리자 알림 조회 일시 중단
      // 진행 중인 이전 응답 무효화
      // 기존 기준점 및 알림 대기열은 실패 복구를 위해 유지
      AdminNotificationPollingService.instance.pause();

      notifyListeners();

      // 인증정보 일부 삭제 실패 후 복구 재시도
      if (_pendingLogoutRecoveryMemberId != null &&
          _pendingLogoutRecoverySessionVersion == sessionVersion) {
        // ==========================================
        // 153-15-6-4-5-7-5-2-1단계:
        // 지정된 로그아웃 복구 대상 세션 보호
        //
        // 다른 회원 또는 다른 JWT의
        // 인증정보 삭제 복구 실행 금지
        // 일반 로그아웃 복구 기능 유지
        // ==========================================

        if (expectedMemberId != null && expectedToken != null) {
          if (_pendingLogoutRecoveryMemberId != expectedMemberId ||
              _pendingLogoutRecoveryToken != expectedToken) {
            debugPrint('⚠️ 지정된 로그아웃 복구 세션 불일치');

            return false;
          }
        }

        return await _retryPendingLogoutRecovery(
          sessionVersion: sessionVersion,
        );
      }

      // 로그아웃 시작 회원번호 확보
      final memberId = await AuthService.captureOrderMemberId();

      if (memberId == null || _cartSessionVersion != sessionVersion) {
        return false;
      }

      // 로그아웃 시작 JWT 확보
      final logoutToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (logoutToken == null || _cartSessionVersion != sessionVersion) {
        return false;
      }

      // ==========================================
      // 153-15-6-4-5-7-5-1-2단계:
      // 지정된 로그아웃 대상 세션 일치 확인
      //
      // 비밀번호 변경 요청 이후
      // 다른 회원 또는 새로운 JWT가 생성된 경우
      // 기존 요청으로 새로운 세션을 종료하지 않음
      // ==========================================

      if (expectedMemberId != null && expectedToken != null) {
        if (memberId != expectedMemberId || logoutToken != expectedToken) {
          debugPrint('⚠️ 지정된 로그아웃 대상 세션 불일치');

          return false;
        }
      }

      // 5-7-4-7-3-6-2-3-5-5-6-4-2단계:
      // 로그아웃 실패 시 FCM 복구에 사용할 회원번호 및 JWT 보관
      fcmRecoveryMemberId = memberId;
      fcmRecoveryToken = logoutToken;

      // 로그아웃 대상 장바구니 저장 공간 확보
      final storageKey = await _cartStorageKey();

      if (storageKey == null ||
          storageKey != 'cart_member_$memberId' ||
          _cartSessionVersion != sessionVersion) {
        return false;
      }

      // 진행 중인 주문 및 장바구니 작업 완료 대기
      await _waitForOrderCompletion();
      await _restoreCompletion?.future;
      // 153-12-7-13-10-3-5-4-6단계:
      // 구매 옵션 변경 안내 확인 및 저장 복구 종료 대기
      await _cartChangeConfirmationCompletion?.future;

      // 대기 중 로그인 세션 변경 확인
      if (_cartSessionVersion != sessionVersion) {
        return false;
      }
      await _activeCartRefresh;

      // 해당 회원의 장바구니 저장 완료 대기
      await waitForCartSave(storageKey: storageKey);

      // 저장 완료 후 회원 및 JWT 재확인
      final currentToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (currentToken != logoutToken ||
          await _cartStorageKey() != storageKey ||
          _cartSessionVersion != sessionVersion) {
        debugPrint('⚠️ 로그아웃 대기 중 인증정보 변경');
        return false;
      }

      // 로그아웃 시작 시 확보한 회원 및 JWT로 FCM 처리
      await beforeLogout(memberId, logoutToken);

      // FCM 처리 완료 후 회원 및 JWT 재확인
      final finalToken = await AuthService.captureOrderToken(
        expectedMemberId: memberId,
      );

      if (finalToken != logoutToken ||
          await _cartStorageKey() != storageKey ||
          _cartSessionVersion != sessionVersion) {
        debugPrint('⚠️ 로그아웃 완료 전 인증정보 변경');
        return false;
      }

      // 5-7-4-7-2-3-2-1단계:
      // 인증정보 삭제 및 일부 삭제 실패 복구
      final authService = AuthService();

      bool loggedOut = false;

      try {
        // 5-7-4-7-3-6-2-3-5-5-6-4-4단계:
        // 인증정보 삭제 작업 시작 여부 기록
        hasAuthLogoutStarted = true;

        // 인증정보 변경 대기열 내부에서 최종 검증 및 삭제
        loggedOut = await authService.logoutIfSessionMatches(
          expectedMemberId: memberId,
          expectedToken: logoutToken,
        );
      } catch (error) {
        debugPrint('⚠️ 로그아웃 인증정보 삭제 실패: ${error.runtimeType}');

        // 장바구니 세션 변경 시 복구 중단
        if (_cartSessionVersion != sessionVersion) {
          return false;
        }

        // 인증정보 재조회 전에 복구 대상 회원 및 세션 보관
        _pendingLogoutRecoveryMemberId = memberId;
        _pendingLogoutRecoverySessionVersion = sessionVersion;
        _pendingLogoutRecoveryToken = logoutToken;

        // 5-7-4-7-3-6-2-3-5-5-5-1단계:
        // 인증정보 복구 완료까지 FCM 등록 및 세션 활성화 차단
        NotificationService.setFcmLogoutRecoveryPending(true);

        // 공통 인증 대기열 내부에서 인증정보 재조회 및 복구
        loggedOut = await authService.recoverPendingLogout(
          expectedMemberId: memberId,
          expectedToken: logoutToken,
          isSessionCurrent: () => _cartSessionVersion == sessionVersion,
        );

        if (!loggedOut) {
          debugPrint('⚠️ 로그아웃 인증정보 복구 중단');

          return false;
        }

        debugPrint('✅ 로그아웃 인증정보 복구 완료');
      }

      if (!loggedOut || _cartSessionVersion != sessionVersion) {
        return false;
      }

      // 새로운 로그인 정보가 생성되었는지 확인
      final prefs = await SharedPreferences.getInstance();

      if (prefs.getString('jwt_token') != null ||
          prefs.getString('member_id') != null ||
          _cartSessionVersion != sessionVersion) {
        debugPrint('⚠️ 로그아웃 후 새로운 인증정보 감지');
        return false;
      }

      // 메모리 장바구니 및 복구 대기 정보 초기화
      clearCartForAccountChange();

      // 5-7-4-7-3-6-2-3-5-5-5-2단계:
      // 정상 로그아웃 및 인증정보 복구 완료 후 FCM 복구 대기 잠금 해제
      NotificationService.setFcmLogoutRecoveryPending(false);

      debugPrint('✅ 회원별 장바구니 저장 및 로그아웃 완료');

      return true;
    } finally {
      // 5-7-4-7-3-6-2-3-5-3-3단계:
      // 성공·실패·예외와 관계없이 FCM 진행 잠금 해제
      NotificationService.finishFcmLogout();

      try {
        // 5-7-4-7-3-6-2-3-5-5-6-4-5단계:
        // 인증정보 삭제 전 로그아웃이 중단된 경우에만
        // 기존 로그인 회원의 FCM 등록 복구 시도
        // 5-7-4-7-3-6-2-4-2-4-4단계:
        // FCM 연결 해제 시작 여부와 관계없이
        // 인증정보 삭제 전 중단된 기존 회원 세션 복구
        // 5-7-4-7-3-6-2-4-3-3단계:
        // 인증정보 확보 전 로그아웃이 중단된 경우에도
        // 기존 활성 FCM 세션을 이용한 복구 허용
        // ==========================================
        // 153-15-6-4-5-7-5-4-2단계:
        // 재로그인 필요 세션의 FCM 복구 차단
        // ==========================================

        if (!hasAuthLogoutStarted &&
            !isNotificationRecoveryBlocked() &&
            _cartSessionVersion == sessionVersion &&
            _pendingLogoutRecoveryMemberId == null &&
            !NotificationService.isFcmLogoutRecoveryPending) {
          await NotificationService.restoreFcmAfterFailedLogout(
            expectedMemberId: fcmRecoveryMemberId,
            expectedToken: fcmRecoveryToken,
            isCartSessionCurrent: () =>
                _cartSessionVersion == sessionVersion &&
                !isNotificationRecoveryBlocked(),
          );
        }
      } catch (error) {
        debugPrint(
          '⚠️ 로그아웃 실패 후 FCM 복구 처리 오류: '
          '${error.runtimeType}',
        );
      } finally {
        // 5-7-4-7-3-6-2-4-2-4-4단계:
        // 로그아웃 및 FCM 복구 종료 후 임시 세션 정보 제거
        NotificationService.clearPreviousFcmLogoutSession();

        try {
          // 153-15-4-1-5-4-4단계:
          // 인증정보 삭제 시작 전 로그아웃 실패 시
          // 기존 관리자 알림 Polling 복구
          // ==========================================
          // 153-15-6-4-5-7-5-4-3단계:
          // 재로그인 필요 세션의 관리자 알림 복구 차단
          // ==========================================

          if (!hasAuthLogoutStarted &&
              !isNotificationRecoveryBlocked() &&
              _cartSessionVersion == sessionVersion &&
              _pendingLogoutRecoveryMemberId == null &&
              !NotificationService.isFcmLogoutRecoveryPending) {
            await _restoreAdminPollingAfterFailedLogout(
              expectedMemberId: fcmRecoveryMemberId,
              expectedToken: fcmRecoveryToken,
              sessionVersion: sessionVersion,
            );
          }
        } catch (error) {
          debugPrint(
            '⚠️ 로그아웃 실패 후 Polling 복구 처리 오류: '
            '${error.runtimeType}',
          );
        } finally {
          // FCM 및 Polling 복구 성공·실패·예외와 관계없이
          // 장바구니 로그아웃 잠금 해제
          _isLoggingOut = false;
          notifyListeners();
        }
      }
    }
  }

  // 153-12-7-13-9-4-7-7-4-10-2-7단계:
  // 정상 빈 장바구니와 저장 데이터 읽기 오류 구분
  // 153-12-7-13-10-3-5-2-2단계:
  // 구매 옵션별 장바구니 저장 데이터 읽기
  // 기존 상품 ID 및 수량만 저장된 데이터도 호환
  Future<List<Map<String, dynamic>>?> _loadSavedCart(String key) async {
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

      final List<Map<String, dynamic>> result = [];
      final Set<String> savedItemKeys = {};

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

        // 기존 장바구니는 구매 옵션 ID가 없을 수 있음
        final rawOptionId = item['optionId'];

        final int? optionId = rawOptionId == null
            ? null
            : int.tryParse(rawOptionId.toString());

        if (rawOptionId != null && (optionId == null || optionId <= 0)) {
          debugPrint('장바구니 구매 옵션 ID 오류');
          return null;
        }

        // 저장 당시 가격 및 내용량
        final rawPrice = item['regularPrice'];

        final int? regularPrice = rawPrice == null
            ? null
            : int.tryParse(rawPrice.toString());

        final netWeight = item['netWeight'];
        final productName = item['productName'];
        final itemMemo = item['itemMemo'];

        // 신규 구매 옵션 데이터 검증
        if (optionId != null &&
            (regularPrice == null ||
                regularPrice <= 0 ||
                netWeight is! String ||
                netWeight.trim().isEmpty)) {
          debugPrint('장바구니 구매 옵션 저장 정보 오류');
          return null;
        }

        // 문자열 데이터 형식 검증
        if ((productName != null && productName is! String) ||
            (netWeight != null && netWeight is! String) ||
            (itemMemo != null && itemMemo is! String)) {
          debugPrint('장바구니 저장 문자열 형식 오류');
          return null;
        }

        // 동일 상품 및 구매 옵션 중복 저장 방지
        final itemKey = '$productId:${optionId ?? 0}';

        if (!savedItemKeys.add(itemKey)) {
          debugPrint('장바구니 중복 저장 품목 오류');
          return null;
        }

        result.add({
          'productId': productId,
          'productName': productName ?? '',
          'optionId': optionId,
          'quantity': quantity,
          'regularPrice': regularPrice,
          'netWeight': netWeight ?? '',
          'itemMemo': itemMemo ?? '',
        });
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
    // 로그아웃, 인증정보 복구 및 변경 안내 저장 중 복원 차단
    if (_isLoggingOut ||
        _pendingLogoutRecoveryMemberId != null ||
        _isConfirmingCartChanges) {
      return false;
    }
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

    // 복원 시작 전 로그인 세션 및 저장 진행 상태 확인
    if (_isLoggingOut ||
        _pendingLogoutRecoveryMemberId != null ||
        _isConfirmingCartChanges ||
        _cartSessionVersion != sessionVersion) {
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

      // 153-12-7-13-10-3-5-3-1단계:
      // 복원 대상 상품의 구매 옵션 일괄 조회
      final restoreProductIds = savedItems
          .map((saved) => saved['productId'] as int)
          .where((productId) {
            final product = latestProducts[productId];

            return product != null && product.isVisible;
          })
          .toSet();

      // 판매중지 옵션까지 포함한 최신 구매 옵션 조회
      final cartOptions = await _productOptionService.fetchCartOptions(
        restoreProductIds,
      );

      // 구매 옵션 조회 중 로그인 계정 및 세션 변경 확인
      final keyAfterOptionLoad = await _cartStorageKey();

      if (keyAfterOptionLoad != key || _cartSessionVersion != sessionVersion) {
        debugPrint('장바구니 복원 취소: 구매 옵션 조회 중 계정 변경');

        return false;
      }

      // 상품 ID와 구매 옵션 ID 기준 최신 옵션 정보 구성
      final latestOptions = <String, ProductOption>{
        for (final option in cartOptions)
          '${option.productId}:${option.id}': option,
      };

      // 153-12-7-13-10-3-5-3-3단계:
      // 구매 옵션별 장바구니 복원 및 변경 정보 확인
      final restoredItems = <CartItem>[];
      final restoredPriceChanges = <CartPriceChange>[];

      int removedCount = 0;

      for (final saved in savedItems) {
        final productId = saved['productId'] as int;
        final optionId = saved['optionId'] as int?;
        final quantity = saved['quantity'] as int;
        final itemMemo = saved['itemMemo'] as String;

        final product = latestProducts[productId];

        // 숨김 또는 삭제된 상품 제외
        if (product == null || !product.isVisible) {
          removedCount++;

          continue;
        }

        // 기존 구매 옵션 미지정 장바구니 품목
        // 임의로 기본 구매 옵션을 지정하지 않음
        if (optionId == null) {
          restoredItems.add(
            CartItem(banchan: product, quantity: quantity, itemMemo: itemMemo),
          );

          continue;
        }

        // 저장된 상품 ID 및 구매 옵션 ID 기준 조회
        final itemKey = '$productId:$optionId';
        final latestOption = latestOptions[itemKey];

        // 삭제된 구매 옵션만 개별 제거
        if (latestOption == null) {
          removedCount++;

          continue;
        }

        // 저장 당시 구매 옵션 정보
        final savedPrice = saved['regularPrice'] as int;
        final savedNetWeight = saved['netWeight'] as String;

        // 가격 또는 내용량 변경 확인
        if (savedPrice != latestOption.regularPrice ||
            savedNetWeight != latestOption.netWeight) {
          restoredPriceChanges.add(
            CartPriceChange(
              productId: productId,
              optionId: optionId,
              productName: product.name,
              oldPrice: savedPrice,
              newPrice: latestOption.regularPrice,
              oldNetWeight: savedNetWeight,
              newNetWeight: latestOption.netWeight,
              quantity: quantity,
            ),
          );
        }

        // 판매중지 상품 및 구매 옵션도 그대로 복원
        restoredItems.add(
          CartItem(
            banchan: product,
            option: latestOption,
            quantity: quantity,
            itemMemo: itemMemo,
          ),
        );
      }

      // 숨김·삭제 상품 또는 삭제된 구매 옵션이 제거된 경우
      // 미확인 가격 및 내용량 변경 정보를 유지하면서 저장
      if (removedCount > 0) {
        await _saveCart(
          storageKey: key,
          itemsToSave: restoredItems,
          changesToPreserve: {
            for (final change in restoredPriceChanges) change.itemKey: change,
          },
        );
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

      // 153-12-7-13-10-3-5-3-3단계:
      // 복원 과정에서 발견한 구매 옵션 변경 내역 반영
      _accumulateCartChanges(
        removedItems: const <CartItem>[],
        priceChanges: restoredPriceChanges,
      );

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

  // 153-12-7-13-10-3-5-3-2단계:
  // 현재 장바구니 기준 구매 옵션별 변경 안내 정리
  void _syncPendingPriceChanges() {
    if (_pendingPriceChanges.isEmpty) return;

    final currentItems = <String, CartItem>{
      for (final item in _items) item.itemKey: item,
    };

    // 장바구니에서 제거된 구매 옵션의 변경 안내 제거
    _pendingPriceChanges.removeWhere(
      (itemKey, change) => !currentItems.containsKey(itemKey),
    );

    // 현재 구매 옵션의 수량 및 상품명 반영
    _pendingPriceChanges.updateAll((itemKey, change) {
      final item = currentItems[itemKey]!;

      return CartPriceChange(
        productId: item.productId,
        optionId: item.optionId,
        productName: item.banchan.name,
        oldPrice: change.oldPrice,
        newPrice: change.newPrice,
        oldNetWeight: change.oldNetWeight,
        newNetWeight: change.newNetWeight,
        quantity: item.quantity,
      );
    });
  }

  // 153-12-7-13-10-3-5-3-2단계:
  // 고객이 확인하지 않은 구매 옵션 변경 내역 누적
  void _accumulateCartChanges({
    required List<CartItem> removedItems,
    required List<CartPriceChange> priceChanges,
  }) {
    // 숨김·삭제 상품 및 삭제된 구매 옵션 제거 내역 누적
    for (final item in removedItems) {
      _pendingRemovedItems.add(
        CartItem(
          banchan: item.banchan,
          option: item.option,
          quantity: item.quantity,
          itemMemo: item.itemMemo,
        ),
      );

      // 제거된 구매 옵션의 변경 안내 제외
      _pendingPriceChanges.remove(item.itemKey);
    }

    // 구매 옵션별 가격 및 내용량 변경 내역 누적
    for (final change in priceChanges) {
      final itemKey = change.itemKey;

      final previousChange = _pendingPriceChanges[itemKey];

      // 고객이 아직 확인하지 않았다면 최초 정보 유지
      final originalPrice = previousChange?.oldPrice ?? change.oldPrice;

      final originalNetWeight =
          previousChange?.oldNetWeight ?? change.oldNetWeight;

      // 가격과 내용량이 모두 최초 정보로 돌아온 경우
      if (originalPrice == change.newPrice &&
          originalNetWeight == change.newNetWeight) {
        _pendingPriceChanges.remove(itemKey);

        continue;
      }

      // 최초 정보와 최신 정보를 기준으로 변경 안내 갱신
      _pendingPriceChanges[itemKey] = CartPriceChange(
        productId: change.productId,
        optionId: change.optionId,
        productName: change.productName,
        oldPrice: originalPrice,
        newPrice: change.newPrice,
        oldNetWeight: originalNetWeight,
        newNetWeight: change.newNetWeight,
        quantity: change.quantity,
      );
    }

    // 현재 장바구니 기준 변경 안내 정리
    _syncPendingPriceChanges();
  }

  // 153-12-7-13-9-6-3-3단계:
  // 장바구니 최신 상품 정보 갱신 및 중복 요청 보호

  Future<CartRefreshResult> refreshCartProducts() async {
    // 변경 안내 확인 저장 중에는 최신 정보 갱신 보류
    if (_isConfirmingCartChanges) {
      return CartRefreshResult(
        success: false,
        errorMessage: '변경된 구매 옵션 정보를 저장하고 있어요.',
      );
    }

    // 인증정보 복구 대기 중 상품 정보 갱신 차단
    if (_pendingLogoutRecoveryMemberId != null) {
      return const CartRefreshResult(
        success: false,
        errorMessage: '로그아웃을 다시 진행해 주세요.',
      );
    }

    if (_isLoggingOut) {
      return const CartRefreshResult(
        success: false,
        errorMessage: "로그아웃을 처리하고 있어요.",
      );
    }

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

      await waitForCartSave(storageKey: key);
      if (await _cartStorageKey() != key ||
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

      // 153-12-7-13-10-3-5-3-4단계:
      // 현재 장바구니 구매 옵션 일괄 조회
      final refreshProductIds = _items.map((item) => item.productId).where((
        productId,
      ) {
        final product = latestProducts[productId];

        return product != null && product.isVisible;
      }).toSet();

      final cartOptions = await _productOptionService.fetchCartOptions(
        refreshProductIds,
      );

      // 구매 옵션 조회 중 계정 변경 확인
      final keyAfterOptionLoad = await _cartStorageKey();

      if (_cartSessionVersion != sessionVersion ||
          keyAfterOptionLoad != key ||
          _activeCartStorageKey != key) {
        return accountChangedResult;
      }

      // 상품 ID 및 구매 옵션 ID 기준 최신 정보 구성
      final latestOptions = <String, ProductOption>{
        for (final option in cartOptions)
          '${option.productId}:${option.id}': option,
      };

      final updatedItems = <CartItem>[];
      final removedItems = <CartItem>[];
      final stoppedItems = <CartItem>[];
      final priceChanges = <CartPriceChange>[];

      for (final item in _items) {
        final latestProduct = latestProducts[item.productId];

        // 숨김 또는 삭제된 상품 제외
        if (latestProduct == null || !latestProduct.isVisible) {
          removedItems.add(
            CartItem(
              banchan: item.banchan,
              option: item.option,
              quantity: item.quantity,
              itemMemo: item.itemMemo,
            ),
          );

          continue;
        }

        // 기존 구매 옵션 미지정 품목은 유지
        // 임의로 기본 구매 옵션을 지정하지 않음
        if (!item.hasPurchaseOption) {
          final updatedItem = CartItem(
            banchan: latestProduct,
            quantity: item.quantity,
            itemMemo: item.itemMemo,
          );

          updatedItems.add(updatedItem);

          if (!latestProduct.isSaleEnabled) {
            stoppedItems.add(updatedItem);
          }

          continue;
        }

        // 기존에 선택한 구매 옵션의 최신 정보 조회
        final latestOption = latestOptions[item.itemKey];

        // 삭제된 구매 옵션만 개별 제거
        if (latestOption == null) {
          removedItems.add(
            CartItem(
              banchan: item.banchan,
              option: item.option,
              quantity: item.quantity,
              itemMemo: item.itemMemo,
            ),
          );

          continue;
        }

        // 구매 옵션별 가격 및 내용량 변경 기록
        if (item.unitPrice != latestOption.regularPrice ||
            item.netWeight != latestOption.netWeight) {
          priceChanges.add(
            CartPriceChange(
              productId: item.productId,
              optionId: item.optionId,
              productName: latestProduct.name,
              oldPrice: item.unitPrice,
              newPrice: latestOption.regularPrice,
              oldNetWeight: item.netWeight,
              newNetWeight: latestOption.netWeight,
              quantity: item.quantity,
            ),
          );
        }

        // 기존 수량 및 개별 요청사항 유지
        final updatedItem = CartItem(
          banchan: latestProduct,
          option: latestOption,
          quantity: item.quantity,
          itemMemo: item.itemMemo,
        );

        updatedItems.add(updatedItem);

        // 상품 또는 구매 옵션 판매중지 상태 확인
        if (!updatedItem.isSaleEnabled) {
          stoppedItems.add(updatedItem);
        }
      }

      // 현재 장바구니와 저장 재시도가 같은 상품 목록을 사용하도록 반영한다.
      _items.clear();
      _items.addAll(updatedItems);

      // 153-12-7-13-9-6-3-6-3-2단계:
      // 고객 확인 전까지 변경 안내 유지
      _accumulateCartChanges(
        removedItems: removedItems,
        priceChanges: priceChanges,
      );

      if (removedItems.isNotEmpty) {
        await _saveCart(storageKey: key, itemsToSave: updatedItems);
      }

      final keyAfterSave = await _cartStorageKey();
      if (_cartSessionVersion != sessionVersion || keyAfterSave != key) {
        return accountChangedResult;
      }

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

  // 153-12-7-13-10-3-5-4-3단계:
  // 상품 및 구매 옵션 판매중지 상태 확인
  List<CartItem> get stoppedCartItems => List.unmodifiable(
    _items.where(
      (item) =>
          !item.banchan.isSaleEnabled || item.option?.isSaleEnabled == false,
    ),
  );

  // 판매중지 상품 또는 구매 옵션 존재 여부
  bool get hasStoppedCartItems => stoppedCartItems.isNotEmpty;

  // 구매 옵션 재선택이 필요한 품목
  bool get hasUnselectedPurchaseOptions =>
      _items.any((item) => !item.hasValidPurchaseOption);

  // 현재 장바구니 판매중지 상품 품목 수
  int get stoppedCartItemCount => stoppedCartItems.length;

  // 153-12-7-13-10-3-5-1단계:
  // 구매 옵션 주문 API 연동 완료 전 임시 주문 차단
  static const bool _purchaseOptionOrderReady = true;

  // 153-12-7-13-9-6-4-5단계:
  // 장바구니 주문 차단 사유 통합 관리

  String? get cartOrderBlockReason {
    if (_isConfirmingCartChanges) {
      return '변경된 구매 옵션 정보를 저장하고 있어요.';
    }

    if (_pendingLogoutRecoveryMemberId != null) {
      return '로그아웃을 다시 진행해 주세요.';
    }
    if (_isLoggingOut) return "로그아웃을 처리하고 있어요.";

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

    // 153-12-7-13-10-3-5-4-4-4단계:
    // 구매 옵션 미지정 또는 유효하지 않은 품목 주문 차단
    if (hasUnselectedPurchaseOptions) {
      return '구매 옵션을 다시 선택해야 하는 반찬이 있어요.';
    }
    // 판매중지 상품 보호
    if (hasStoppedCartItems) {
      return '판매 준비중인 품목이 있어요.';
    }

    // 상품별 주문 수량 보호
    if (_items.any((item) => item.quantity < 1 || item.quantity > 99)) {
      return '반찬 주문 수량을 확인해 주세요.';
    }

    // 구매 옵션 주문 API 연동 전 임시 보호
    if (!_purchaseOptionOrderReady) {
      return '구매 옵션 주문 기능을 준비하고 있어요.';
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

    // 153-15-4-1-5-3단계:
    // 로그아웃 성공 및 계정 변경 시
    // 이전 관리자 알림 세션 완전 종료
    // 기준점, 대기열, Timer 및 이전 응답 정리
    AdminNotificationPollingService.instance.stop();

    // 이전 회원의 로그아웃 복구 대기 정보 초기화
    _clearPendingLogoutRecovery();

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

  // 153-12-7-13-10-3-5-4-1단계:
  // 고객이 선택한 구매 옵션별 장바구니 담기
  // 성공 시 null, 실패 시 안내 메시지 반환
  String? addPurchaseOption({
    required Banchan banchan,
    required ProductOption option,
    int quantity = 1,
  }) {
    if (!canModifyCart) {
      return '현재 장바구니를 변경할 수 없어요.';
    }

    // 상품 판매 상태 및 노출 상태 확인
    if (!banchan.isVisible || !banchan.isSaleEnabled) {
      return '현재 주문할 수 없는 반찬이에요.';
    }

    // 구매 옵션 정보 검증
    if (option.id <= 0 ||
        option.productId != banchan.id ||
        option.regularPrice <= 0 ||
        option.netWeight.trim().isEmpty) {
      return '구매 옵션을 다시 확인해 주세요.';
    }

    if (!option.isSaleEnabled) {
      return '현재 판매 준비 중인 구매 옵션이에요.';
    }

    // 구매 옵션별 주문 수량 검증
    if (quantity < 1 || quantity > 99) {
      return '구매 수량은 1개부터 99개까지 선택할 수 있어요.';
    }

    // 상품 ID 및 구매 옵션 ID 기준 기존 품목 확인
    final itemKey = '${banchan.id}:${option.id}';

    final index = _items.indexWhere((item) => item.itemKey == itemKey);

    if (index >= 0) {
      final existingItem = _items[index];

      // 기존 장바구니 품목 상태 확인
      if (!existingItem.isVisible ||
          !existingItem.isSaleEnabled ||
          !existingItem.hasValidPurchaseOption) {
        return '장바구니의 구매 옵션 정보를 다시 확인해 주세요.';
      }

      // 고객이 확인한 구매 옵션 정보가 다른 경우
      if (existingItem.unitPrice != option.regularPrice ||
          existingItem.netWeight != option.netWeight) {
        return '구매 옵션 정보가 변경되었어요. '
            '장바구니를 확인해 주세요.';
      }

      // 미확인 변경 안내가 있는 구매 옵션
      if (_pendingPriceChanges.containsKey(itemKey)) {
        return '변경된 구매 옵션 정보를 먼저 확인해 주세요.';
      }

      // 구매 옵션별 최대 수량 보호
      if (existingItem.quantity + quantity > 99) {
        return '동일한 구매 옵션은 최대 99개까지 담을 수 있어요.';
      }

      // 동일 구매 옵션이면 기존 수량에 추가
      existingItem.quantity += quantity;
    } else {
      // 다른 구매 옵션이면 독립 품목으로 추가
      _items.add(
        CartItem(banchan: banchan, option: option, quantity: quantity),
      );
    }

    // 현재 수량 기준 변경 안내 갱신
    _syncPendingPriceChanges();

    // 기존 회원별 저장 보호 구조 사용
    _saveCart().catchError((Object error) {
      debugPrint('구매 옵션 장바구니 저장 실패: $error');
    });

    notifyListeners();

    return null;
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

  // 153-12-7-13-10-3-5-4-2단계:
  // 구매 옵션별 수량 증가 및 판매 상태 보호
  void increaseQuantity(int index) {
    if (!canModifyCart) return;

    if (index < 0 || index >= _items.length) return;

    final item = _items[index];

    // 구매 옵션 미지정 또는 유효하지 않은 품목 차단
    if (!item.hasValidPurchaseOption) {
      return;
    }

    // 상품 및 구매 옵션 판매 상태 확인
    if (!item.isVisible || !item.isSaleEnabled) {
      return;
    }

    // 미확인 구매 옵션 변경 내역 보호
    if (_pendingPriceChanges.containsKey(item.itemKey)) {
      return;
    }

    // 구매 옵션별 최대 수량 보호
    if (item.quantity >= 99) {
      return;
    }

    item.quantity++;

    _syncPendingPriceChanges();

    _saveCart().catchError((Object error) {
      debugPrint('장바구니 수량 저장 실패: $error');
    });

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

  // 153-12-7-13-10-3-5-4-4-1단계:
  // 상품 및 구매 옵션 식별값 기준 장바구니 품목 삭제
  Future<bool> removeCartItemsByKeys(Set<String> itemKeys) async {
    if (!canModifyCart || itemKeys.isEmpty) {
      return false;
    }

    final key = _activeCartStorageKey;

    if (key == null) return false;

    final sessionVersion = _cartSessionVersion;

    final previousCount = _items.length;

    _items.removeWhere((item) => itemKeys.contains(item.itemKey));

    // 삭제할 품목이 없는 경우
    if (_items.length == previousCount) {
      return false;
    }

    // 삭제된 구매 옵션의 변경 안내 정리
    _syncPendingPriceChanges();

    final saveFuture = _saveCart(storageKey: key);

    notifyListeners();

    try {
      await saveFuture;

      return _cartSessionVersion == sessionVersion &&
          _activeCartStorageKey == key;
    } catch (e) {
      debugPrint('장바구니 품목 삭제 저장 실패: $e');

      return false;
    }
  }

  // 구매 옵션 한 개만 개별 삭제
  Future<bool> removeCartItem(String itemKey) {
    return removeCartItemsByKeys({itemKey});
  }

  // 153-12-7-13-10-3-5-4-4-2단계:
  // 구매 옵션별 개별 요청사항 수정 및 저장
  Future<String?> updateItemMemo({
    required String itemKey,
    required String itemMemo,
  }) async {
    if (!canModifyCart) {
      return '현재 장바구니를 변경할 수 없어요.';
    }

    final key = _activeCartStorageKey;

    if (key == null) {
      return '로그인 정보를 다시 확인해 주세요.';
    }

    final sessionVersion = _cartSessionVersion;

    final index = _items.indexWhere((item) => item.itemKey == itemKey);

    if (index < 0) {
      return '장바구니 품목을 찾을 수 없어요.';
    }

    final memo = itemMemo.trim();

    // 개별 요청사항 최대 200자 제한
    if (memo.length > 200) {
      return '요청사항은 200자 이내로 입력해 주세요.';
    }

    final item = _items[index];

    // 기존 요청사항과 동일하면 추가 저장 생략
    if (item.itemMemo == memo) {
      return null;
    }

    item.itemMemo = memo;

    final saveFuture = _saveCart(storageKey: key);

    notifyListeners();

    try {
      await saveFuture;

      if (_cartSessionVersion != sessionVersion ||
          _activeCartStorageKey != key) {
        return '로그인 정보가 변경되었어요.';
      }

      return null;
    } catch (e) {
      debugPrint('개별 요청사항 저장 실패: $e');

      return '요청사항을 저장하지 못했어요. 다시 확인해 주세요.';
    }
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

  // 153-12-7-13-11-6-3-2단계:
  // 고객이 최종 확인한 구매 옵션별 주문정보 고정
  List<OrderItemRequest> captureConfirmedOrderItems() {
    return List<OrderItemRequest>.unmodifiable(
      _items.map((item) {
        if (!item.hasValidPurchaseOption) {
          throw StateError('구매 옵션을 다시 선택해 주세요.');
        }

        return OrderItemRequest(
          id: item.productId,
          optionId: item.optionId!,
          quantity: item.quantity,
          expectedPrice: item.unitPrice,
          expectedNetWeight: item.netWeight,
          itemMemo: item.itemMemo.trim(),
        );
      }),
    );
  }

  // 153-12-7-13-11-6-3-2단계:
  // 고객 확인 주문정보와 현재 구매 옵션별 장바구니 비교
  bool matchesConfirmedOrderItems(List<OrderItemRequest> confirmedItems) {
    if (_items.isEmpty || _items.length != confirmedItems.length) {
      return false;
    }

    // 상품 ID 및 구매 옵션 ID 기준 비교
    final confirmedByKey = <String, OrderItemRequest>{
      for (final item in confirmedItems) item.itemKey: item,
    };

    // 고객 확인 주문 품목 중복 보호
    if (confirmedByKey.length != confirmedItems.length) {
      return false;
    }

    final currentKeys = <String>{};

    for (final item in _items) {
      // 정상 주문 가능 품목인지 재확인
      if (!item.hasValidPurchaseOption ||
          !item.isVisible ||
          !item.isSaleEnabled ||
          item.quantity < 1 ||
          item.quantity > 99 ||
          item.netWeight.length > 100 ||
          item.itemMemo.trim().length > 200) {
        return false;
      }

      // 현재 장바구니 구매 옵션 중복 보호
      if (!currentKeys.add(item.itemKey)) {
        return false;
      }

      final confirmed = confirmedByKey[item.itemKey];

      // 고객이 확인한 구매 옵션 정보와 비교
      if (confirmed == null ||
          confirmed.id != item.productId ||
          confirmed.optionId != item.optionId ||
          confirmed.quantity != item.quantity ||
          confirmed.expectedPrice != item.unitPrice ||
          confirmed.expectedNetWeight != item.netWeight ||
          confirmed.itemMemo != item.itemMemo.trim()) {
        return false;
      }
    }

    return true;
  }

  // 153-12-7-13-10-3-5-4-4-3단계:
  // 고객이 선택한 구매 옵션 기준 상품 합계
  int get totalPrice => _items.fold<int>(0, (sum, item) => sum + item.subtotal);

  // 153-12-7-13-11-6-3-2단계:
  // 전체 상품금액
  int get productTotalPrice => totalPrice;

  // 계좌이체 주문 배송비
  int get deliveryFee => OrderPricing.calculateDeliveryFee(productTotalPrice);

  // 배송비가 포함된 최종 결제금액
  int get finalTotalPrice =>
      OrderPricing.calculateTotalPrice(productTotalPrice);

  // 무료배송 적용 여부
  bool get isFreeDelivery =>
      productTotalPrice >= OrderPricing.freeDeliveryThreshold;

  // 무료배송까지 남은 상품금액
  int get remainingForFreeDelivery => isFreeDelivery
      ? 0
      : OrderPricing.freeDeliveryThreshold - productTotalPrice;

  // 149-7-41-10단계: 장바구니 주문 실패 메시지 전달
  String? get lastOrderError => _orderService.lastOrderError;

  // 실제 주문 접수 여부 불명확 상태 전달
  bool get isOrderSubmissionUnknown => _orderService.isOrderSubmissionUnknown;

  Future<bool> placeOrderFromCartWithDetails({
    required String address,

    // 주소검색 기반 신규 배송주소 정보
    required String postalCode,
    required String baseAddress,
    required String detailAddress,

    required String depositor,
    required String recipientName,
    required String recipientPhone,
    String orderMemo = '',

    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-1단계:
    // CartScreen에서 확보한 주문 회원번호 및 JWT 전달
    required String expectedMemberId,
    required String expectedOrderToken,
    required List<OrderItemRequest> confirmedItems,

    // 153-12-7-13-11-6-3-3단계:
    // 고객이 최종 확인한 주문금액
    required int expectedProductTotalPrice,
    required int expectedDeliveryFee,
    required int expectedTotalPrice,
  }) async {
    // 이미 진행 중인 주문의 상태를 초기화하지 않도록 보호
    if (_isPlacingOrder) return false;

    // 이전 주문 결과 초기화
    _orderService.resetSubmissionState();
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

      // 실제 주문 요청 직전 고객 확인 주문 데이터 검증
      if (!matchesConfirmedOrderItems(confirmedItems)) {
        debugPrint('장바구니 주문 차단: 고객 확인 주문 데이터 변경');
        return false;
      }

      // 153-12-7-13-11-6-3-3단계:
      // 고객 확인 주문 품목 기준 상품금액 재계산
      final confirmedProductTotalPrice = confirmedItems.fold<int>(
        0,
        (sum, item) => sum + item.subtotal,
      );

      // 고객 확인 상품금액 기준 배송비 재계산
      final confirmedDeliveryFee = OrderPricing.calculateDeliveryFee(
        confirmedProductTotalPrice,
      );

      // 최종 결제금액 재계산
      final confirmedTotalPrice =
          confirmedProductTotalPrice + confirmedDeliveryFee;

      // 고객이 확인한 금액과 실제 주문 품목의 금액 일치 검증
      if (confirmedProductTotalPrice <= 0 ||
          expectedProductTotalPrice != confirmedProductTotalPrice ||
          expectedDeliveryFee != confirmedDeliveryFee ||
          expectedTotalPrice != confirmedTotalPrice ||
          productTotalPrice != expectedProductTotalPrice ||
          deliveryFee != expectedDeliveryFee ||
          finalTotalPrice != expectedTotalPrice) {
        debugPrint('장바구니 주문 차단: 고객 확인 주문금액 변경');

        return false;
      }

      // 153-12-7-13-11-6-3-3단계:
      // 구매 옵션 및 고객 확인 주문금액을 포함한 주문 요청
      final request = OrderRequest(
        deliveryAddress: address.trim(),

        // 주소검색 기반 배송주소 전달
        postalCode: postalCode.trim(),
        baseAddress: baseAddress.trim(),
        detailAddress: detailAddress.trim(),

        depositorName: depositor.trim(),
        recipientName: recipientName.trim(),
        recipientPhone: recipientPhone.trim(),

        // 전체 주문 요청사항
        orderMemo: orderMemo.trim(),

        // 고객이 최종 확인한 전체 상품금액
        expectedProductTotalPrice: expectedProductTotalPrice,

        // 고객이 최종 확인한 배송비
        expectedDeliveryFee: expectedDeliveryFee,

        // 고객이 최종 확인한 결제금액
        expectedTotalPrice: expectedTotalPrice,

        // 구매 옵션별 주문 품목 및 개별 요청사항
        items: List<OrderItemRequest>.unmodifiable(confirmedItems),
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

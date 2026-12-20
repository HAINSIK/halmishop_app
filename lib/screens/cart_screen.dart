import 'dart:convert';

// lib/screens/cart_screen.dart 전체 교체
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cart_provider.dart';
import '../utils/image_url_helper.dart';
import '../services/auth_service.dart';
import '../models/delivery_address_model.dart';
import '../models/order_model.dart';
import '../widgets/delivery_address_fields.dart';

// 회원별 마지막 배송정보 불러오기
Future<Map<String, String>> loadLastDeliveryInfo() async {
  final prefs = await SharedPreferences.getInstance();
  final memberId = prefs.getString('member_id');

  if (memberId == null || memberId.isEmpty) {
    return {};
  }

  final key = 'delivery_info_member_$memberId';

  // 신규 배송정보 JSON 조회
  final savedJson = prefs.getString('${key}_json');

  if (savedJson != null && savedJson.isNotEmpty) {
    try {
      final decoded = jsonDecode(savedJson);

      if (decoded is Map<String, dynamic>) {
        return {
          'depositor': (decoded['depositor'] ?? '').toString(),
          'recipientName': (decoded['recipientName'] ?? '').toString(),
          'recipientPhone': (decoded['recipientPhone'] ?? '').toString(),
          'address': (decoded['address'] ?? '').toString(),
          'postalCode': (decoded['postalCode'] ?? '').toString(),
          'baseAddress': (decoded['baseAddress'] ?? '').toString(),
          'detailAddress': (decoded['detailAddress'] ?? '').toString(),
        };
      }
    } catch (_) {
      // 신규 저장정보를 읽지 못하면 기존 저장정보 사용
    }
  }

  // 기존 고객의 배송정보 호환 처리
  return {
    'depositor': prefs.getString('${key}_depositor') ?? '',
    'recipientName': prefs.getString('${key}_recipientName') ?? '',
    'recipientPhone': prefs.getString('${key}_recipientPhone') ?? '',
    'address': prefs.getString('${key}_address') ?? '',
    'postalCode': '',
    'baseAddress': '',
    'detailAddress': '',
  };
}

// 주문 성공 시 회원별 마지막 배송정보 저장
Future<void> saveLastDeliveryInfo({
  required String depositor,
  required String recipientName,
  required String recipientPhone,
  required String address,

  String postalCode = '',
  String baseAddress = '',
  String detailAddress = '',

  // 주문을 시작한 회원번호 직접 전달
  String? orderMemberId,
}) async {
  final prefs = await SharedPreferences.getInstance();

  final memberId = orderMemberId ?? prefs.getString('member_id');

  // 정상적인 회원번호 형식 확인
  if (memberId == null || !RegExp(r'^[1-9][0-9]*$').hasMatch(memberId)) {
    throw StateError('배송정보 저장 회원번호를 확인할 수 없습니다.');
  }

  final key = 'delivery_info_member_$memberId';

  // 배송정보 전체를 하나의 JSON으로 구성
  final deliveryInfo = {
    'depositor': depositor.trim(),
    'recipientName': recipientName.trim(),
    'recipientPhone': recipientPhone.trim(),
    'address': address.trim(),
    'postalCode': postalCode.trim(),
    'baseAddress': baseAddress.trim(),
    'detailAddress': detailAddress.trim(),
  };

  // 배송정보 통합 저장
  final saved = await prefs.setString('${key}_json', jsonEncode(deliveryInfo));

  if (!saved) {
    throw StateError('마지막 배송정보 저장에 실패했습니다.');
  }
}

class CartScreen extends StatefulWidget {
  final VoidCallback? onViewAllProducts;
  final VoidCallback? onOrderCompleted;

  const CartScreen({super.key, this.onViewAllProducts, this.onOrderCompleted});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  // 153-12-7-13-9-6-5-7-4단계:
  // 주문 진행 및 중복 팝업 진입 보호
  bool _isOrderFlowActive = false;

  // 153-12-7-13-9-6-5-2-1단계:
  // 장바구니 통합 변경 안내 펼침 상태
  bool _isCartChangeNoticeExpanded = true;

  // 마지막으로 표시한 변경 안내 정보
  String? _lastCartChangeNoticeSignature;

  // 153-12-7-13-9-6-5-8-3-1단계:
  // 실제 주문 접수 직전 최신 상품 정보 검증 상태
  bool _isFinalOrderValidating = false;

  // 153-12-7-13-9-6-5-8-3-4-4-1단계:
  // 최종 주문 검증 실패 및 주문 차단 안내 메시지

  String? _finalOrderValidationError;

  // 153-12-7-13-9-6-5-2-5-2단계:
  // 배송정보 입력창 주문 불가 안내 전용 팝업
  Future<void> _showOrderValidationErrorDialog(
    BuildContext deliveryContext,
    String message,
  ) async {
    // 배송정보 입력창이 종료되었으면 표시하지 않음
    if (!mounted ||
        !deliveryContext.mounted ||
        ModalRoute.of(deliveryContext)?.isCurrent != true) {
      return;
    }

    // 입력 중인 키보드 닫기
    FocusScope.of(deliveryContext).unfocus();

    // 153-12-7-13-9-6-5-2-5-11단계:
    // 주문 불가 안내 팝업 Route 생명주기 관리
    final errorDialogRoute = DialogRoute<void>(
      context: deliveryContext,
      barrierDismissible: false,
      builder: (errorDialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: Color(0xFFF47B08),
                size: 28,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  '주문 확인 안내',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF244C3A),
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE9C79D)),
                  ),
                  child: Text(
                    message,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF80501F),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '입력하신 배송정보는 그대로 유지됩니다.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFF607568),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  // 안내 팝업이 현재 표시 중인 경우에만 종료
                  if (!errorDialogContext.mounted ||
                      ModalRoute.of(errorDialogContext)?.isCurrent != true) {
                    return;
                  }

                  Navigator.pop(errorDialogContext);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF244C3A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  '확인했어요',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    // 주문 불가 안내 팝업 실행
    await Navigator.of(
      deliveryContext,
      rootNavigator: true,
    ).push<void>(errorDialogRoute);

    // 팝업 종료 애니메이션 및 Route 제거 완료 대기
    await errorDialogRoute.completed;
  }

  // 153-12-7-13-9-6-5-8-3-4-5-2-4-1단계:
  // 정상 주문 접수 완료 팝업 전용 함수
  Future<void> _showOrderSuccessDialog(int total) async {
    if (!mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (successDialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            '🎉 주문 접수 완료!',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: Text(
            '총 $total원의 주문이 정상 접수되었구만유!\n'
            '주문 내역에서 확인해 보셔유.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(successDialogContext);
              },
              child: const Text(
                '확인 완료',
                style: TextStyle(
                  color: Color(0xFF244C3A),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    // 주문 완료 팝업 종료 후 주문내역 탭 이동
    widget.onOrderCompleted?.call();
  }

  // 153-12-7-13-9-6-5-2-2단계:
  // 장바구니 안내용 가격 천 단위 구분
  String _formatCartNoticePrice(int price) {
    return price.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
  }

  // 153-12-7-13-11-7-2단계:
  // 상품금액 및 배송비 공통 표시 행
  Widget _buildOrderAmountRow(
    String label,
    String amount, {
    bool emphasized = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: emphasized ? 16 : 13,
              fontWeight: emphasized ? FontWeight.bold : FontWeight.w500,
              color: const Color(0xFF244C3A),
            ),
          ),
        ),
        const SizedBox(width: 8),

        // 금액 표시 영역을 확장하여 우측 끝 정렬
        Expanded(
          child: Text(
            amount,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: emphasized ? 20 : 14,
              fontWeight: FontWeight.bold,
              color: emphasized
                  ? const Color(0xFFF47B08)
                  : const Color(0xFF244C3A),
            ),
          ),
        ),
      ],
    );
  }

  // 장바구니 및 주문 확인창 공통 금액 표시
  Widget _buildOrderAmountSummary({
    required int productTotalPrice,
    required int deliveryFee,
    required int totalPrice,
    bool showFreeDeliveryGuide = false,
    bool isUnconfirmed = false,
  }) {
    final remaining = OrderPricing.freeDeliveryThreshold - productTotalPrice;

    final progress = (productTotalPrice / OrderPricing.freeDeliveryThreshold)
        .clamp(0.0, 1.0)
        .toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildOrderAmountRow(
          '전체 상품금액',
          isUnconfirmed
              ? '금액 미확정'
              : '${_formatCartNoticePrice(productTotalPrice)}원',
        ),
        const SizedBox(height: 6),

        _buildOrderAmountRow(
          '배송비',
          isUnconfirmed
              ? '미확정'
              : deliveryFee == 0
              ? '무료배송'
              : '${_formatCartNoticePrice(deliveryFee)}원',
        ),

        // 무료배송 안내
        if (showFreeDeliveryGuide &&
            !isUnconfirmed &&
            productTotalPrice > 0) ...[
          const SizedBox(height: 10),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F6F0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.local_shipping_outlined,
                      size: 20,
                      color: Color(0xFF244C3A),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        remaining <= 0
                            ? '무료배송이 적용되었어요!'
                            : '${_formatCartNoticePrice(remaining)}원 '
                                  '더 주문하면 무료배송!',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF244C3A),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: const Color(0xFFDCE6D9),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF244C3A),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const Divider(height: 20),

        _buildOrderAmountRow(
          '최종 입금금액',
          isUnconfirmed ? '금액 미확정' : '${_formatCartNoticePrice(totalPrice)}원',
          emphasized: true,
        ),
      ],
    );
  }

  // 153-12-7-13-9-6-5-2-2단계:
  // 가격 변경·판매중지·상품 제외 통합 안내
  Widget _buildCartChangeNotice(CartProvider cartProvider) {
    final removedItems = cartProvider.pendingRemovedItems;
    final priceChanges = cartProvider.pendingPriceChanges;
    final stoppedItems = cartProvider.stoppedCartItems;
    // 153-12-7-13-10-3-9-2-3단계:
    // 로그인 복원 중 자동 제외된 품목 안내 통합
    final restoredRemovedCount = cartProvider.removedItemsDuringRestore;

    // 153-12-7-13-10-3-7-3-4단계:
    // 변경 안내 확인 저장 진행 상태
    if (cartProvider.isConfirmingCartChanges) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Color(0xFF244C3A),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                '변경된 구매 옵션 정보를 저장하고 있어요.',
                style: TextStyle(fontSize: 13, color: Color(0xFF244C3A)),
              ),
            ),
          ],
        ),
      );
    }

    // 안내할 내용이 없는 경우
    if (removedItems.isEmpty &&
        priceChanges.isEmpty &&
        stoppedItems.isEmpty &&
        restoredRemovedCount == 0) {
      _lastCartChangeNoticeSignature = null;
      _isCartChangeNoticeExpanded = true;

      return const SizedBox.shrink();
    }

    // 동일 상품에 여러 변경 사항이 발생해도
    // 전체 안내 상품 수는 중복 집계하지 않음
    final affectedProductIds = <int>{
      ...removedItems.map((item) => item.banchan.id),
      ...priceChanges.map((change) => change.productId),
      ...stoppedItems.map((item) => item.banchan.id),
    };

    // 153-12-7-13-10-3-7-3-1단계:
    // 구매 옵션별 변경 안내 비교 기준
    final signatureParts = <String>[
      if (restoredRemovedCount > 0) 'restoreRemoved:$restoredRemovedCount',

      ...removedItems.map((item) => 'removed:${item.itemKey}:${item.quantity}'),
      ...priceChanges.map(
        (change) =>
            'changed:${change.itemKey}:'
            '${change.oldPrice}:${change.newPrice}:'
            '${change.oldNetWeight}:${change.newNetWeight}',
      ),
      ...stoppedItems.map((item) => 'stopped:${item.itemKey}'),
    ]..sort();

    final currentSignature = signatureParts.join('|');

    // 새로운 변경 내용 발생 시 안내 자동 펼치기
    if (_lastCartChangeNoticeSignature != currentSignature) {
      _lastCartChangeNoticeSignature = currentSignature;
      _isCartChangeNoticeExpanded = true;
    }

    const noticeTextColor = Color(0xFF80501F);
    const noticeBorderColor = Color(0xFFE9C79D);
    const greenColor = Color(0xFF244C3A);
    const orangeColor = Color(0xFFF47B08);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: noticeBorderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 통합 안내 제목 및 접기·펼치기
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              setState(() {
                _isCartChangeNoticeExpanded = !_isCartChangeNoticeExpanded;
              });
            },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: orangeColor,
                  size: 25,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '장바구니 상품 변경 안내',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: noticeTextColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        restoredRemovedCount > 0
                            ? '변경된 장바구니 정보를 확인해 주세요.'
                            : '반찬 ${affectedProductIds.length}종의 '
                                  '주문 정보를 확인해 주세요.',
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: noticeTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _isCartChangeNoticeExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: noticeTextColor,
                  size: 26,
                ),
              ],
            ),
          ),

          // 상세 변경 안내
          if (_isCartChangeNoticeExpanded) ...[
            // 로그인 복원 중 자동 제외된 품목
            if (restoredRemovedCount > 0) ...[
              const Divider(height: 24, color: noticeBorderColor),
              Row(
                children: [
                  const Icon(
                    Icons.remove_shopping_cart_outlined,
                    size: 19,
                    color: noticeTextColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '복원 중 장바구니 제외 · '
                      '$restoredRemovedCount건',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: noticeTextColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                '장바구니를 불러오는 과정에서 '
                '현재 주문할 수 없는 품목을 제외했어요.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: noticeTextColor,
                ),
              ),
            ],
            // 1. 가격 변경 상품
            if (priceChanges.isNotEmpty) ...[
              const Divider(height: 24, color: noticeBorderColor),
              Row(
                children: [
                  const Icon(
                    Icons.currency_exchange_rounded,
                    size: 19,
                    color: orangeColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '구매 옵션 변경 · ${priceChanges.length}건',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: noticeTextColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 153-12-7-13-10-3-7-3-2단계:
              // 구매 옵션별 가격 및 내용량 변경 안내
              ...priceChanges.map((change) {
                final isPriceIncreased = change.newPrice > change.oldPrice;

                final priceColor = isPriceIncreased
                    ? const Color(0xFFC2410C)
                    : greenColor;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: noticeBorderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${change.productName} '
                          '(${change.quantity}개)',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: noticeTextColor,
                          ),
                        ),

                        const SizedBox(height: 8),

                        // 변경 전 구매 옵션
                        Text(
                          '변경 전: '
                          '${_formatCartNoticePrice(change.oldPrice)}원'
                          ' / ${change.oldNetWeight}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.grey,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),

                        const SizedBox(height: 5),

                        // 변경 후 구매 옵션
                        Text(
                          '변경 후: '
                          '${_formatCartNoticePrice(change.newPrice)}원'
                          ' / ${change.newNetWeight}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: change.hasPriceChanged
                                ? priceColor
                                : greenColor,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (change.hasPriceChanged)
                              Text(
                                isPriceIncreased ? '가격 인상' : '가격 인하',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: priceColor,
                                ),
                              ),

                            if (change.hasNetWeightChanged)
                              const Text(
                                '내용량 변경',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: noticeTextColor,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],

            // 2. 판매 준비중 상품
            if (stoppedItems.isNotEmpty) ...[
              const Divider(height: 24, color: noticeBorderColor),
              Row(
                children: [
                  const Icon(
                    Icons.schedule_rounded,
                    size: 19,
                    color: Color(0xFFD47818),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '판매 준비중 · ${stoppedItems.length}건',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: noticeTextColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              ...stoppedItems.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '• ${item.banchan.name}\n'
                    '  ${_cartOptionLabel(item)}'
                    ' / ${item.quantity}개',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: noticeTextColor,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 6),
              const Text(
                '판매가 재개되면 다시 주문할 수 있어요.\n'
                '지금 주문하시려면 해당 품목을 '
                '장바구니에서 제외해 주세요.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: noticeTextColor,
                ),
              ),
            ],

            // 3. 숨김·삭제로 장바구니에서 제외된 상품
            if (removedItems.isNotEmpty) ...[
              const Divider(height: 24, color: noticeBorderColor),
              Row(
                children: [
                  const Icon(
                    Icons.remove_shopping_cart_outlined,
                    size: 19,
                    color: noticeTextColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '장바구니 제외 · ${removedItems.length}건',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: noticeTextColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              ...removedItems.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '• ${item.banchan.name}\n'
                    '  ${_cartOptionLabel(item)}'
                    ' / ${item.quantity}개',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: noticeTextColor,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 6),
              const Text(
                '현재 주문할 수 없는 품목은 '
                '장바구니에서 제외했어요.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: noticeTextColor,
                ),
              ),
            ],
          ],

          // 가격 변경 및 자동 제외 내역 고객 확인
          // 판매중지 안내는 확인 여부와 관계없이 유지
          if (cartProvider.hasPendingCartChanges ||
              restoredRemovedCount > 0) ...[
            const Divider(height: 24, color: noticeBorderColor),
            const Text(
              '변경된 장바구니 내용을 확인해 주세요.',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: noticeTextColor,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed:
                    !cartProvider.canModifyCart || !_isCartChangeNoticeExpanded
                    ? null
                    : () async {
                        if (cartProvider.hasPendingCartChanges) {
                          await cartProvider.dismissCartChangeNotice();
                        }

                        if (!mounted) return;

                        if (cartProvider.hasPendingCartChanges) {
                          _showCartActionMessage(
                            '변경 내용을 저장하지 못했어요. '
                            '다시 확인해 주세요.',
                            isError: true,
                          );

                          return;
                        }

                        cartProvider.dismissRestoreNotice();
                      },
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: greenColor,
                  disabledForegroundColor: Colors.white70,
                  disabledBackgroundColor: Colors.grey,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  '변경 내용을 확인했어요',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // 153-12-7-13-9-6-5-6-2단계:
  // 장바구니 최신 정보 갱신 및 통신 실패 고객 안내
  Widget _buildCartRefreshNotice(CartProvider cartProvider) {
    final isRefreshing = cartProvider.isRefreshingCart;
    final refreshError = cartProvider.cartRefreshError;

    // 153-12-7-13-9-6-5-6-3단계:
    // 정상 상태에서는 수동 새로고침 버튼 표시
    if (!isRefreshing && refreshError == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: cartProvider.isConfirmingCartChanges
                ? null
                : () async {
                    await cartProvider.refreshCartProducts();
                  },
            icon: const Icon(Icons.refresh_rounded, size: 19),
            label: const Text(
              '새로고침',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF244C3A),
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE9C79D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 갱신 중에는 로딩 표시
          if (isRefreshing)
            const SizedBox(
              width: 25,
              height: 25,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Color(0xFFF47B08),
              ),
            )
          else
            const Icon(
              Icons.wifi_off_rounded,
              color: Color(0xFFF47B08),
              size: 25,
            ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isRefreshing ? '최신 반찬 정보를 확인하고 있어요.' : '반찬 정보를 확인하지 못했어요.',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF80501F),
                  ),
                ),

                const SizedBox(height: 6),

                Text(
                  isRefreshing
                      ? '잠시만 기다려 주세요.'
                      : '기존 장바구니는 그대로 유지했어요.\n'
                            '인터넷 연결을 확인한 후 다시 시도해 주세요.',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFF80501F),
                  ),
                ),

                // 153-12-7-13-9-6-5-6-3단계:
                // 통신 실패 시 최신 상품 정보 다시 조회
                if (!isRefreshing && refreshError != null) ...[
                  const SizedBox(height: 12),

                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      onPressed: cartProvider.isConfirmingCartChanges
                          ? null
                          : () async {
                              await cartProvider.refreshCartProducts();
                            },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text(
                        '다시 시도',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF244C3A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 153-12-7-13-10-3-7-2-1단계:
  // 장바구니 반찬 대표사진
  Widget _buildCartProductImage(CartItem item) {
    final imageUrl = getImageUrl(item.banchan.imageUrl);
    final imageUri = Uri.tryParse(imageUrl);

    final hasValidImage =
        imageUrl.isNotEmpty &&
        imageUri != null &&
        imageUri.path.startsWith('/images/products/');

    Widget fallbackImage() {
      return Container(
        width: 70,
        height: 70,
        color: Colors.orange.shade50,
        child: const Icon(Icons.fastfood, color: Colors.orange),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: hasValidImage
          ? Image.network(
              imageUrl,
              width: 70,
              height: 70,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => fallbackImage(),
            )
          : fallbackImage(),
    );
  }

  // 구매 옵션 표시용 가격 및 내용량
  String _cartOptionLabel(CartItem item) {
    if (!item.hasValidPurchaseOption) {
      return '구매 옵션 재선택 필요';
    }

    return '${_formatCartNoticePrice(item.unitPrice)}원'
        ' / ${item.netWeight}';
  }

  // 장바구니 조작 결과 안내
  void _showCartActionMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);

    messenger.hideCurrentSnackBar();

    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? const Color(0xFF80501F)
            : const Color(0xFF244C3A),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // 구매 옵션 식별값 기준 현재 품목 수량 변경
  void _changeCartItemQuantity(
    CartProvider cartProvider,
    String itemKey, {
    required bool increase,
  }) {
    if (!cartProvider.canModifyCart) return;

    final index = cartProvider.items.indexWhere(
      (item) => item.itemKey == itemKey,
    );

    if (index < 0) return;

    if (increase) {
      cartProvider.increaseQuantity(index);
    } else {
      // 수량 1개에서는 개별 삭제 버튼 사용
      if (cartProvider.items[index].quantity <= 1) {
        return;
      }

      cartProvider.decreaseQuantity(index);
    }
  }

  // 구매 옵션별 장바구니 표시
  Widget _buildCartPurchaseOption(CartProvider cartProvider, CartItem item) {
    final isStopped =
        !item.banchan.isSaleEnabled || item.option?.isSaleEnabled == false;

    final needsSelection = !item.hasValidPurchaseOption;

    final hasPendingChange = cartProvider.pendingPriceChanges.any(
      (change) => change.itemKey == item.itemKey,
    );

    final canModify = cartProvider.canModifyCart;

    final canIncrease =
        canModify &&
        !isStopped &&
        !needsSelection &&
        !hasPendingChange &&
        item.isVisible &&
        item.quantity < 99;

    return Container(
      key: ValueKey(item.itemKey),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isStopped || needsSelection
            ? const Color(0xFFF0F0ED)
            : const Color(0xFFFFFBF5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8DF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 구매 옵션 가격 및 내용량
          Row(
            children: [
              Expanded(
                child: Text(
                  _cartOptionLabel(item),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF244C3A),
                  ),
                ),
              ),

              // 구매 옵션 개별 삭제
              IconButton(
                tooltip: '구매 옵션 삭제',
                icon: const Icon(Icons.delete_outline_rounded, size: 22),
                color: const Color(0xFF80501F),
                onPressed: canModify
                    ? () => _deleteCartPurchaseOption(cartProvider, item)
                    : null,
              ),
            ],
          ),

          if (isStopped)
            const Text(
              '현재 판매 준비중',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFFD47818),
              ),
            ),

          if (needsSelection)
            const Text(
              '상품 상세화면에서 구매 옵션을 다시 담은 후 '
              '기존 품목을 삭제해 주세요.',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Color(0xFF80501F),
              ),
            ),

          if (hasPendingChange)
            const Text(
              '변경된 구매 옵션 정보를 확인해 주세요.',
              style: TextStyle(fontSize: 12, color: Color(0xFF80501F)),
            ),

          // 구매 옵션별 수량 및 소계
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '수량 감소',
                    icon: const Icon(Icons.remove_circle_outline),
                    color: const Color(0xFF244C3A),
                    onPressed: canModify && item.quantity > 1
                        ? () => _changeCartItemQuantity(
                            cartProvider,
                            item.itemKey,
                            increase: false,
                          )
                        : null,
                  ),
                  Text(
                    '${item.quantity}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    tooltip: '수량 증가',
                    icon: const Icon(Icons.add_circle_outline),
                    color: const Color(0xFF244C3A),
                    onPressed: canIncrease
                        ? () => _changeCartItemQuantity(
                            cartProvider,
                            item.itemKey,
                            increase: true,
                          )
                        : null,
                  ),
                ],
              ),
              // 153-12-7-13-10-3-9-2-1단계:
              // 구매 옵션별 소계 오른쪽 정렬
              Expanded(
                child: Text(
                  needsSelection
                      ? '금액 미확정'
                      : '${_formatCartNoticePrice(item.subtotal)}원',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFF47B08),
                  ),
                ),
              ),
            ],
          ),

          const Divider(height: 16),

          // 구매 옵션별 개별 요청사항
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: canModify && !needsSelection
                ? () => _editCartItemMemo(cartProvider, item)
                : null,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8DF)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.edit_note_rounded,
                    color: Color(0xFF607568),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.itemMemo.isEmpty ? '개별 요청사항 입력' : item.itemMemo,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: item.itemMemo.isEmpty
                            ? Colors.grey
                            : const Color(0xFF244C3A),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF607568),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 동일 반찬의 구매 옵션을 하나의 카드로 표시
  Widget _buildCartProductCard(
    CartProvider cartProvider,
    List<CartItem> productItems,
  ) {
    final firstItem = productItems.first;

    final productTotal = productItems.fold<int>(
      0,
      (sum, item) => sum + item.subtotal,
    );

    final totalQuantity = productItems.fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );

    final memoCount = productItems
        .where((item) => item.itemMemo.isNotEmpty)
        .length;

    final needsSelection = productItems.any(
      (item) => !item.hasValidPurchaseOption,
    );

    final hasStoppedItem = productItems.any(
      (item) =>
          !item.banchan.isSaleEnabled || item.option?.isSaleEnabled == false,
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey<String>('cart_product_${firstItem.productId}'),
        initiallyExpanded: true,
        maintainState: true,
        tilePadding: const EdgeInsets.all(12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
        iconColor: const Color(0xFF244C3A),
        collapsedIconColor: const Color(0xFF244C3A),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: _buildCartProductImage(firstItem),
        title: Text(
          firstItem.banchan.name,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF244C3A),
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 5),
            Text(
              '품목 ${productItems.length}종 · '
              '총 $totalQuantity개',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 4),
            Text(
              needsSelection
                  ? '구매 옵션 확인 필요'
                  : '${_formatCartNoticePrice(productTotal)}원',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Color(0xFFF47B08),
              ),
            ),
            if (memoCount > 0)
              Text(
                '개별 요청사항 $memoCount건',
                style: const TextStyle(fontSize: 12, color: Color(0xFF607568)),
              ),
            if (hasStoppedItem)
              const Text(
                '판매 준비중 품목 포함',
                style: TextStyle(fontSize: 12, color: Color(0xFFD47818)),
              ),
          ],
        ),
        children: [
          const Divider(height: 18),

          ...productItems.map(
            (item) => _buildCartPurchaseOption(cartProvider, item),
          ),

          Row(
            children: [
              const Expanded(
                child: Text(
                  '반찬 합계',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF244C3A),
                  ),
                ),
              ),
              Text(
                needsSelection
                    ? '금액 미확정'
                    : '${_formatCartNoticePrice(productTotal)}원',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFF47B08),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 153-12-7-13-10-3-7-2-2단계:
  // 구매 옵션별 개별 삭제 확인
  Future<void> _deleteCartPurchaseOption(
    CartProvider cartProvider,
    CartItem item,
  ) async {
    if (!cartProvider.canModifyCart) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('장바구니 품목 삭제'),
        content: Text(
          '${item.banchan.name}\n'
          '${_cartOptionLabel(item)}\n'
          '수량 ${item.quantity}개\n\n'
          '해당 품목을 삭제하시겠어요?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true || !cartProvider.canModifyCart) {
      return;
    }

    // 팝업 표시 중 품목이 변경되었으면 삭제하지 않음
    if (!cartProvider.items.any((current) => identical(current, item))) {
      _showCartActionMessage('장바구니 정보가 변경되었어요. 다시 확인해 주세요.', isError: true);
      return;
    }

    final removed = await cartProvider.removeCartItem(item.itemKey);

    if (!mounted) return;

    _showCartActionMessage(
      removed ? '장바구니 품목을 삭제했어요.' : '삭제 결과를 다시 확인해 주세요.',
      isError: !removed,
    );
  }

  // 구매 옵션별 개별 요청사항 입력 및 수정
  Future<void> _editCartItemMemo(
    CartProvider cartProvider,
    CartItem item,
  ) async {
    if (!cartProvider.canModifyCart) return;

    String draftMemo = item.itemMemo;

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          '개별 요청사항',
          style: TextStyle(
            color: Color(0xFF244C3A),
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.banchan.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(_cartOptionLabel(item)),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: item.itemMemo,
                minLines: 3,
                maxLines: 5,
                maxLength: 200,
                onChanged: (value) {
                  draftMemo = value;
                },
                decoration: InputDecoration(
                  hintText: '예: 맵지 않게 부탁드려요.',
                  filled: true,
                  fillColor: const Color(0xFFFFFBF5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const Text(
                '해당 구매 옵션에만 적용되는 요청사항이에요.',
                style: TextStyle(fontSize: 12, color: Color(0xFF607568)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF244C3A),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, draftMemo),
            child: const Text('저장'),
          ),
        ],
      ),
    );

    if (!mounted || result == null || !cartProvider.canModifyCart) {
      return;
    }

    // 입력창 표시 중 품목이 변경되었으면 저장하지 않음
    if (!cartProvider.items.any((current) => identical(current, item))) {
      _showCartActionMessage('장바구니 정보가 변경되었어요. 다시 확인해 주세요.', isError: true);
      return;
    }

    final errorMessage = await cartProvider.updateItemMemo(
      itemKey: item.itemKey,
      itemMemo: result,
    );

    if (!mounted) return;

    _showCartActionMessage(
      errorMessage ?? '개별 요청사항을 저장했어요.',
      isError: errorMessage != null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartProvider = context.watch<CartProvider>();
    final cartItems = cartProvider.items;

    // 153-12-7-13-10-3-7-2-3단계:
    // 동일 반찬의 구매 옵션별 장바구니 그룹 구성
    final groupedProducts = <int, List<CartItem>>{};

    for (final item in cartItems) {
      groupedProducts.putIfAbsent(item.productId, () => <CartItem>[]).add(item);
    }

    final productGroups = groupedProducts.values.toList();

    return Scaffold(
      body: cartItems.isEmpty
          ? CustomScrollView(
              // 153-12-7-13-9-6-5-6-5-3단계:
              // 빈 장바구니 안내 및 화면 통합 스크롤
              slivers: [
                // 최신 정보 갱신 및 통신 실패 안내
                SliverToBoxAdapter(
                  child: _buildCartRefreshNotice(cartProvider),
                ),

                // 상품 제거 및 가격 변경 안내
                SliverToBoxAdapter(child: _buildCartChangeNotice(cartProvider)),

                // 빈 장바구니 화면
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(
                          'assets/images/characters/halmi_login.png',
                          width: 150,
                          height: 150,
                          fit: BoxFit.contain,
                        ),

                        const SizedBox(height: 24),

                        const Text(
                          '장바구니가 비어있어요!',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF244C3A),
                          ),
                        ),

                        const SizedBox(height: 12),

                        const Text(
                          '젊은할미가 정성껏 준비한 반찬들,\n'
                          '장바구니에 담아보세요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.6,
                            color: Colors.grey,
                          ),
                        ),
                        const SizedBox(height: 28),

                        SizedBox(
                          width: 230,
                          height: 48,
                          child: ElevatedButton.icon(
                            onPressed: widget.onViewAllProducts,
                            icon: const Icon(
                              Icons.storefront_outlined,
                              size: 21,
                            ),
                            label: const Text(
                              '전체 반찬 구경하기',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF244C3A),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : Column(
              children: [
                // 153-12-7-13-9-6-5-6-5-2단계:
                // 장바구니 안내 및 상품 목록 통합 스크롤
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      // 최신 정보 갱신 및 통신 실패 안내
                      SliverToBoxAdapter(
                        child: _buildCartRefreshNotice(cartProvider),
                      ),

                      // 상품 제거 및 가격 변경 안내
                      SliverToBoxAdapter(
                        child: _buildCartChangeNotice(cartProvider),
                      ),

                      // 153-12-7-13-10-3-7-2-4단계:
                      // 반찬별 B 카드형 장바구니 목록
                      SliverPadding(
                        padding: const EdgeInsets.all(12),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final productItems = productGroups[index];

                            return KeyedSubtree(
                              key: ValueKey(productItems.first.productId),
                              child: _buildCartProductCard(
                                cartProvider,
                                productItems,
                              ),
                            );
                          }, childCount: productGroups.length),
                        ),
                      ),
                    ],
                  ),
                ),

                // 하단 실시간 총 결제 금액 계산 바
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.grey.withOpacity(0.2),
                        spreadRadius: 2,
                        blurRadius: 8,
                        offset: const Offset(0, -3),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 153-12-7-13-11-7-2단계:
                        // 장바구니 상품금액·배송비·최종 입금금액
                        _buildOrderAmountSummary(
                          productTotalPrice: cartProvider.productTotalPrice,
                          deliveryFee: cartProvider.deliveryFee,
                          totalPrice: cartProvider.finalTotalPrice,
                          showFreeDeliveryGuide:
                              cartProvider.cartOrderBlockReason == null,
                          isUnconfirmed:
                              cartProvider.hasUnselectedPurchaseOptions ||
                              cartProvider.cartOrderBlockReason != null,
                        ),
                        // 153-12-7-13-9-6-4-7단계:
                        // 현재 주문 차단 사유 고객 안내
                        if (cartProvider.cartOrderBlockReason != null) ...[
                          const SizedBox(height: 12),

                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF3E1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              cartProvider.cartOrderBlockReason!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF80501F),
                              ),
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF244C3A),
                            foregroundColor: Colors.white,

                            disabledBackgroundColor: const Color(0xFFA5ADA5),
                            disabledForegroundColor: Colors.white70,

                            elevation: 0,
                            minimumSize: const Size(double.infinity, 54),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 15,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed:
                              !cartProvider.canPlaceOrder || _isOrderFlowActive
                              ? null
                              : () async {
                                  // 153-12-7-13-9-6-5-7-3단계:
                                  // 주문하기 클릭 시 최신 장바구니 상품 정보 갱신

                                  // 이미 주문 중이거나 주문할 수 없는 상태라면 차단
                                  if (_isOrderFlowActive ||
                                      !cartProvider.canPlaceOrder) {
                                    return;
                                  }

                                  setState(() {
                                    _isOrderFlowActive = true;

                                    // 153-12-7-13-9-6-5-8-3-4-4-5단계:
                                    // 새로운 주문 절차 시작 시 이전 오류 초기화
                                    _finalOrderValidationError = null;
                                  });

                                  // 153-12-7-13-9-6-5-8-3-4-5-2-6-3-2단계:
                                  // 실제 주문 요청 시작 여부 관리
                                  bool hasOrderRequestStarted = false;

                                  try {
                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-2단계:
                                    // 장바구니 주문을 시작한 회원번호 확보
                                    final orderMemberId =
                                        await AuthService.captureOrderMemberId();

                                    // 비동기 회원번호 조회 이후 화면 상태 확인
                                    if (!context.mounted) {
                                      return;
                                    }

                                    // 회원번호 확보 실패 시 주문 진행 차단
                                    if (orderMemberId == null) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            '로그인 정보를 확인할 수 없어요. 다시 로그인해 주세요.',
                                          ),
                                          backgroundColor: Color(0xFF80501F),
                                          duration: Duration(seconds: 3),
                                        ),
                                      );

                                      return;
                                    }

                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-3단계:
                                    // 장바구니 주문 회원과 일치하는 JWT 인증정보 확보
                                    final orderToken =
                                        await AuthService.captureOrderToken(
                                          expectedMemberId: orderMemberId,
                                        );

                                    // 비동기 인증정보 조회 이후 화면 상태 확인
                                    if (!context.mounted) {
                                      return;
                                    }

                                    // JWT 인증정보 확보 실패 시 주문 진행 차단
                                    if (orderToken == null ||
                                        orderToken.trim().isEmpty) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            '로그인 인증정보를 확인할 수 없어요. 다시 로그인해 주세요.',
                                          ),
                                          backgroundColor: Color(0xFF80501F),
                                          duration: Duration(seconds: 3),
                                        ),
                                      );

                                      return;
                                    }

                                    debugPrint('🛒 주문 전 최신 장바구니 정보 확인 시작');

                                    // 기존 CartProvider 통합 갱신 기능 재사용
                                    final refreshResult = await cartProvider
                                        .refreshCartProducts();

                                    if (!context.mounted) return;

                                    // 통신 실패 또는 갱신 실패 시 주문 중단
                                    if (!refreshResult.success) {
                                      debugPrint(
                                        '⚠️ 주문 전 장바구니 갱신 실패: '
                                        '${refreshResult.errorMessage}',
                                      );

                                      return;
                                    }

                                    // 갱신된 장바구니 기준으로 주문 가능 여부 재검사
                                    if (!cartProvider.canPlaceOrder) {
                                      debugPrint(
                                        '⚠️ 주문 전 검증 차단: '
                                        '${cartProvider.cartOrderBlockReason}',
                                      );

                                      return;
                                    }

                                    debugPrint('✅ 주문 전 최신 장바구니 정보 확인 완료');

                                    // 149-7-43-4-3단계: 마지막 배송정보 자동 불러오기

                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-3-1단계:
                                    // 마지막 배송정보 불러오기 실패 시 직접 입력 허용
                                    Map<String, String> lastDeliveryInfo = {};

                                    try {
                                      lastDeliveryInfo =
                                          await loadLastDeliveryInfo();
                                    } catch (error) {
                                      debugPrint(
                                        '⚠️ 마지막 배송정보 불러오기 실패: '
                                        '${error.runtimeType}',
                                      );
                                    }

                                    if (!context.mounted) return;

                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-4단계:
                                    // 배송정보 조회 이후 회원 및 JWT 인증정보 재확인
                                    final currentOrderToken =
                                        await AuthService.captureOrderToken(
                                          expectedMemberId: orderMemberId,
                                        );

                                    // 비동기 인증정보 조회 이후 화면 상태 확인
                                    if (!context.mounted) {
                                      return;
                                    }

                                    // 주문 시작 이후 로그인 인증정보 변경 시 주문 차단
                                    if (currentOrderToken == null ||
                                        currentOrderToken != orderToken) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            '로그인 정보가 변경되었어요. 다시 주문해 주세요.',
                                          ),
                                          backgroundColor: Color(0xFF80501F),
                                          duration: Duration(seconds: 3),
                                        ),
                                      );

                                      return;
                                    }

                                    // 배송정보 조회 중 주문 조건이 변경되었는지 확인
                                    if (!cartProvider.canPlaceOrder) {
                                      return;
                                    }

                                    // 주문 확인 팝업 표시 직전 고객 확인 주문 데이터 확보
                                    final confirmedOrderItems = cartProvider
                                        .captureConfirmedOrderItems();

                                    // 고객 확인 상품명 고정
                                    final confirmedProductNames = {
                                      for (final item in cartProvider.items)
                                        item.banchan.id: item.banchan.name,
                                    };
                                    // 153-12-7-13-11-7-3단계:
                                    // 고객이 확인할 구매 옵션별 전체 상품금액 고정
                                    final confirmedProductTotalPrice =
                                        confirmedOrderItems.fold<int>(
                                          0,
                                          (sum, item) => sum + item.subtotal,
                                        );

                                    // 고객 확인 배송비 고정
                                    final confirmedDeliveryFee =
                                        OrderPricing.calculateDeliveryFee(
                                          confirmedProductTotalPrice,
                                        );

                                    // 고객 확인 최종 입금금액 고정
                                    final confirmedTotal =
                                        confirmedProductTotalPrice +
                                        confirmedDeliveryFee;

                                    // 149-7-43-2단계: 배송정보 입력 전 최종 주문 확인
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      barrierDismissible: false,
                                      builder: (dialogContext) => AlertDialog(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                        title: const Text(
                                          '🛒 주문하실 반찬을 확인해 주세요',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 18,
                                          ),
                                        ),
                                        content: SingleChildScrollView(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                '모든 상품이 주문 가능합니다.',
                                                style: TextStyle(
                                                  color: Color(0xFF244C3A),
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 16),

                                              // 구매 옵션별 최종 주문 확인
                                              ...confirmedOrderItems.map(
                                                (item) => Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 8,
                                                      ),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        confirmedProductNames[item
                                                                .id] ??
                                                            '반찬',
                                                        style: const TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(height: 5),

                                                      Row(
                                                        children: [
                                                          Expanded(
                                                            child: Text(
                                                              '${_formatCartNoticePrice(item.expectedPrice)}원'
                                                              ' / ${item.expectedNetWeight}'
                                                              ' × ${item.quantity}개',
                                                              style:
                                                                  const TextStyle(
                                                                    fontSize:
                                                                        13,
                                                                  ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Text(
                                                            '${_formatCartNoticePrice(item.subtotal)}원',
                                                            style:
                                                                const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  color: Color(
                                                                    0xFFF47B08,
                                                                  ),
                                                                ),
                                                          ),
                                                        ],
                                                      ),

                                                      if (item
                                                          .itemMemo
                                                          .isNotEmpty) ...[
                                                        const SizedBox(
                                                          height: 6,
                                                        ),
                                                        Text(
                                                          '개별 요청사항: ${item.itemMemo}',
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 12,
                                                                height: 1.5,
                                                                color: Color(
                                                                  0xFF607568,
                                                                ),
                                                              ),
                                                        ),
                                                      ],

                                                      const Divider(height: 18),
                                                    ],
                                                  ),
                                                ),
                                              ),

                                              const Divider(height: 24),

                                              _buildOrderAmountSummary(
                                                productTotalPrice:
                                                    confirmedProductTotalPrice,
                                                deliveryFee:
                                                    confirmedDeliveryFee,
                                                totalPrice: confirmedTotal,
                                              ),
                                            ],
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              false,
                                            ),
                                            child: const Text('취소'),
                                          ),
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF244C3A,
                                              ),
                                              foregroundColor: Colors.white,
                                            ),
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              true,
                                            ),
                                            child: const Text('배송정보 입력하기'),
                                          ),
                                        ],
                                      ),
                                    );

                                    // 취소를 누르면 배송정보 입력창을 열지 않음
                                    if (confirmed != true || !context.mounted) {
                                      return;
                                    }

                                    // 153-12-7-13-9-6-5-8-3-4-5-2-5-1단계:
                                    // 배송정보 입력 확정 이후 입력 컨트롤러 생성

                                    // 마지막 주문 배송정보로 입력창 초기화
                                    // 주소검색 기반 배송정보 컨트롤러
                                    final postalCodeController =
                                        TextEditingController(
                                          text:
                                              lastDeliveryInfo['postalCode'] ??
                                              '',
                                        );

                                    final baseAddressController =
                                        TextEditingController(
                                          text:
                                              lastDeliveryInfo['baseAddress'] ??
                                              '',
                                        );

                                    final detailAddressController =
                                        TextEditingController(
                                          text:
                                              lastDeliveryInfo['detailAddress'] ??
                                              '',
                                        );

                                    final TextEditingController
                                    depositorController = TextEditingController(
                                      text: lastDeliveryInfo['depositor'] ?? '',
                                    );

                                    final TextEditingController
                                    recipientNameController =
                                        TextEditingController(
                                          text:
                                              lastDeliveryInfo['recipientName'] ??
                                              '',
                                        );

                                    final TextEditingController
                                    recipientPhoneController =
                                        TextEditingController(
                                          text:
                                              lastDeliveryInfo['recipientPhone'] ??
                                              '',
                                        );

                                    // 149-7-44-9-17단계: 장바구니 주문 요청사항 컨트롤러
                                    final TextEditingController
                                    orderMemoController =
                                        TextEditingController();

                                    // 💡 2. 정보 입력용 다이얼로그 열기

                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-2단계:
                                    // Route 생성 이전부터 컨트롤러 해제 보호 적용
                                    int? completedOrderTotal;

                                    try {
                                      // 153-12-7-13-9-6-5-8-3-4-5-2-5-2단계:
                                      // 배송정보 팝업의 Route 생명주기 관리
                                      final deliveryDialogRoute = DialogRoute<int>(
                                        context: context,
                                        barrierDismissible: false,
                                        builder: (dialogContext) => StatefulBuilder(
                                          builder: (context, setDialogState) => PopScope(
                                            // 153-12-7-13-9-6-5-8-3-3-2단계:
                                            // 최종 주문 검증 및 처리 중 뒤로가기 방지
                                            canPop: !_isFinalOrderValidating,

                                            child: AlertDialog(
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                              ),

                                              // 149-7-43-5-1단계: 젊은할미 배송정보 헤더
                                              title: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 16,
                                                      vertical: 18,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFF244C3A,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: const Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .local_shipping_outlined,
                                                          color: Colors.white,
                                                          size: 26,
                                                        ),
                                                        SizedBox(width: 10),
                                                        Expanded(
                                                          child: Text(
                                                            '배송정보 입력',
                                                            style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 20,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    SizedBox(height: 8),
                                                    Text(
                                                      '젊은할미가 정성껏 준비해 보내드릴게요.',
                                                      style: TextStyle(
                                                        color: Color(
                                                          0xFFF1EBDD,
                                                        ),
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              content: SingleChildScrollView(
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Text(
                                                      '맛깔나는 반찬을 어디로 보내드릴까요?',
                                                    ),
                                                    const SizedBox(height: 16),

                                                    const Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        '입금자명',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    // 149-7-43-5-2단계: 입금자명 입력창 디자인
                                                    TextField(
                                                      controller:
                                                          depositorController,

                                                      // 153-12-7-13-9-6-5-8-3-3-3단계:
                                                      // 최종 주문 검증 및 처리 중 입력값 변경 방지
                                                      readOnly:
                                                          _isFinalOrderValidating,

                                                      decoration: InputDecoration(
                                                        hintText:
                                                            '입금자명을 입력해 주세요',
                                                        floatingLabelBehavior:
                                                            FloatingLabelBehavior
                                                                .never,
                                                        filled: true,
                                                        fillColor: const Color(
                                                          0xFFFFFBF5,
                                                        ),
                                                        prefixIcon: const Icon(
                                                          Icons
                                                              .account_balance_wallet_outlined,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                        labelStyle:
                                                            const TextStyle(
                                                              color: Color(
                                                                0xFF607568,
                                                              ),
                                                              fontSize: 14,
                                                            ),
                                                        contentPadding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 16,
                                                              vertical: 16,
                                                            ),
                                                        enabledBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFFE2E8DF,
                                                                    ),
                                                                  ),
                                                            ),
                                                        focusedBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFF244C3A,
                                                                    ),
                                                                    width: 1.5,
                                                                  ),
                                                            ),
                                                      ),
                                                    ),

                                                    const SizedBox(height: 12),

                                                    // 149-7-43-5-13단계: 받으시는 분 이름 제목
                                                    const Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        '받으시는 분 이름',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    // 149-7-43-5-3단계: 받으시는 분 입력창 디자인
                                                    TextField(
                                                      controller:
                                                          recipientNameController,
                                                      readOnly:
                                                          _isFinalOrderValidating,
                                                      decoration: InputDecoration(
                                                        hintText: '받으시는 분 이름을 입력해 주세요',
                                                        floatingLabelBehavior:
                                                            FloatingLabelBehavior
                                                                .never,
                                                        filled: true,
                                                        fillColor: const Color(
                                                          0xFFFFFBF5,
                                                        ),
                                                        prefixIcon: const Icon(
                                                          Icons.person_outline,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                        labelStyle:
                                                            const TextStyle(
                                                              color: Color(
                                                                0xFF607568,
                                                              ),
                                                              fontSize: 14,
                                                            ),
                                                        contentPadding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 16,
                                                              vertical: 16,
                                                            ),
                                                        enabledBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFFE2E8DF,
                                                                    ),
                                                                  ),
                                                            ),
                                                        focusedBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFF244C3A,
                                                                    ),
                                                                    width: 1.5,
                                                                  ),
                                                            ),
                                                      ),
                                                    ),

                                                    const SizedBox(height: 12),

                                                    // 149-7-43-5-14단계: 연락처 제목
                                                    const Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        '받으시는 분 연락처',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    // 149-7-43-5-4단계: 연락처 입력창 디자인
                                                    TextField(
                                                      controller:
                                                          recipientPhoneController,
                                                      readOnly:
                                                          _isFinalOrderValidating,
                                                      keyboardType:
                                                          TextInputType.phone,
                                                      decoration: InputDecoration(
                                                        hintText:
                                                            '휴대폰 번호를 입력해 주세요',
                                                        floatingLabelBehavior:
                                                            FloatingLabelBehavior
                                                                .never,
                                                        filled: true,
                                                        fillColor: const Color(
                                                          0xFFFFFBF5,
                                                        ),
                                                        prefixIcon: const Icon(
                                                          Icons.phone_outlined,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                        labelStyle:
                                                            const TextStyle(
                                                              color: Color(
                                                                0xFF607568,
                                                              ),
                                                              fontSize: 14,
                                                            ),
                                                        contentPadding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 16,
                                                              vertical: 16,
                                                            ),
                                                        enabledBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFFE2E8DF,
                                                                    ),
                                                                  ),
                                                            ),
                                                        focusedBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFF244C3A,
                                                                    ),
                                                                    width: 1.5,
                                                                  ),
                                                            ),
                                                      ),
                                                    ),

                                                    const SizedBox(height: 12),
                                                    // 공통 배송주소 검색 및 상세주소 입력
                                                    DeliveryAddressFields(
                                                      postalCodeController:
                                                          postalCodeController,
                                                      baseAddressController:
                                                          baseAddressController,
                                                      detailAddressController:
                                                          detailAddressController,
                                                      enabled:
                                                          !_isFinalOrderValidating,
                                                      legacyAddress:
                                                          lastDeliveryInfo['address'],
                                                    ),
                                                    // 149-7-44-9-18단계: 장바구니 주문 요청사항 입력창
                                                    const SizedBox(height: 16),

                                                    const Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        '주문 요청사항 (선택)',
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Color(
                                                            0xFF244C3A,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),

                                                    TextField(
                                                      controller:
                                                          orderMemoController,
                                                      readOnly:
                                                          _isFinalOrderValidating,
                                                      maxLines: 3,
                                                      minLines: 2,
                                                      maxLength: 200,
                                                      textInputAction:
                                                          TextInputAction
                                                              .newline,
                                                      decoration: InputDecoration(
                                                        hintText:
                                                            '배송이나 주문 관련 요청사항을 입력해 주세요.\n'
                                                            '예: 배송 전 연락 부탁드립니다.',
                                                        hintMaxLines: 2,
                                                        filled: true,
                                                        fillColor: const Color(
                                                          0xFFFFFBF5,
                                                        ),
                                                        contentPadding:
                                                            const EdgeInsets.all(
                                                              16,
                                                            ),
                                                        enabledBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFFE2E8DF,
                                                                    ),
                                                                  ),
                                                            ),
                                                        focusedBorder:
                                                            OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                              borderSide:
                                                                  const BorderSide(
                                                                    color: Color(
                                                                      0xFF244C3A,
                                                                    ),
                                                                    width: 1.5,
                                                                  ),
                                                            ),
                                                      ),
                                                    ),

                                                    // 149-7-43-5-6단계: 최종 주문금액 표시
                                                    const SizedBox(height: 20),

                                                    Container(
                                                      width: double.infinity,

                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 16,
                                                            vertical: 18,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0xFFF3F6F0,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              12,
                                                            ),
                                                        border: Border.all(
                                                          color: const Color(
                                                            0xFFDCE6D9,
                                                          ),
                                                        ),
                                                      ),
                                                      child: _buildOrderAmountSummary(
                                                        productTotalPrice:
                                                            confirmedProductTotalPrice,
                                                        deliveryFee:
                                                            confirmedDeliveryFee,
                                                        totalPrice:
                                                            confirmedTotal,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              actions: [
                                                // 149-7-43-5-7단계: 취소 버튼 디자인
                                                OutlinedButton(
                                                  // 153-12-7-13-9-6-5-8-3-4-5-1단계:
                                                  // 최종 주문 검증 및 처리 중 취소 버튼 보호
                                                  onPressed:
                                                      _isFinalOrderValidating
                                                      ? null
                                                      : () {
                                                          if (_isFinalOrderValidating) {
                                                            return;
                                                          }

                                                          Navigator.pop(
                                                            context,
                                                          );
                                                        },
                                                  style: OutlinedButton.styleFrom(
                                                    foregroundColor:
                                                        const Color(0xFF607568),
                                                    side: const BorderSide(
                                                      color: Color(0xFFDCE6D9),
                                                    ),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 24,
                                                          vertical: 14,
                                                        ),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                    ),
                                                  ),
                                                  child: const Text(
                                                    '취소',
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  // 149-7-43-5-8단계: 젊은할미 주문 접수 버튼 디자인

                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFF244C3A),
                                                    foregroundColor:
                                                        Colors.white,

                                                    // 최종 주문 검증 중 비활성화 디자인
                                                    disabledBackgroundColor:
                                                        const Color(0xFFA5ADA5),
                                                    disabledForegroundColor:
                                                        Colors.white70,

                                                    elevation: 0,

                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 20,
                                                          vertical: 14,
                                                        ),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                    ),
                                                  ),

                                                  // 153-12-7-13-9-6-5-8-3-3-5단계:
                                                  // 최종 주문 검증 및 처리 중 중복 클릭 방지
                                                  onPressed:
                                                      _isFinalOrderValidating
                                                      ? null
                                                      : () async {
                                                          if (_isFinalOrderValidating) {
                                                            return;
                                                          }

                                                          // 이전 주문의 접수 여부가 불명확하면
                                                          // 동일 배송정보 입력 팝업에서 재접수 차단
                                                          if (hasOrderRequestStarted &&
                                                              cartProvider
                                                                  .isOrderSubmissionUnknown) {
                                                            setDialogState(() {
                                                              _finalOrderValidationError =
                                                                  '이전 주문의 접수 여부를 확인하지 못했어요.\n\n'
                                                                  '현재 주문 창을 닫고 주문내역을 먼저 확인해 주세요.';
                                                            });

                                                            // 153-12-7-13-9-6-5-2-5-3단계:
                                                            // 이전 주문 접수 여부 불명확 안내 즉시 표시
                                                            await _showOrderValidationErrorDialog(
                                                              dialogContext,
                                                              _finalOrderValidationError!,
                                                            );

                                                            return;
                                                          }

                                                          // 필수 배송정보 입력 확인
                                                          if (depositorController
                                                                  .text
                                                                  .trim()
                                                                  .isEmpty ||
                                                              recipientNameController
                                                                  .text
                                                                  .trim()
                                                                  .isEmpty ||
                                                              recipientPhoneController
                                                                  .text
                                                                  .trim()
                                                                  .isEmpty) {
                                                            await _showOrderValidationErrorDialog(
                                                              dialogContext,
                                                              '입금자명, 받으시는 분, 연락처를 모두 입력해 주세요.',
                                                            );

                                                            return;
                                                          }

                                                          // 고객이 선택한 배송주소 확보
                                                          final selectedAddress =
                                                              DeliveryAddress(
                                                                postalCode:
                                                                    postalCodeController
                                                                        .text
                                                                        .trim(),
                                                                baseAddress:
                                                                    baseAddressController
                                                                        .text
                                                                        .trim(),
                                                                detailAddress:
                                                                    detailAddressController
                                                                        .text
                                                                        .trim(),
                                                              );

                                                          // 주소검색 및 배송주소 유효성 검증
                                                          if (!selectedAddress
                                                              .isValid) {
                                                            await _showOrderValidationErrorDialog(
                                                              dialogContext,
                                                              '주소검색을 통해 정확한 배송주소를 선택해 주세요.',
                                                            );

                                                            return;
                                                          }

                                                          final recipientPhone =
                                                              recipientPhoneController
                                                                  .text
                                                                  .replaceAll(
                                                                    RegExp(
                                                                      r'[^0-9]',
                                                                    ),
                                                                    '',
                                                                  );

                                                          if (!RegExp(
                                                            r'^01[016789]\d{7,8}$',
                                                          ).hasMatch(
                                                            recipientPhone,
                                                          )) {
                                                            // 153-12-7-13-9-6-5-2-5-13단계:
                                                            // 휴대폰 번호 형식 오류 안내 즉시 표시
                                                            await _showOrderValidationErrorDialog(
                                                              dialogContext,
                                                              '받으시는 분의 휴대폰 번호를 정확히 입력해 주세요.',
                                                            );

                                                            return;
                                                          }

                                                          // 153-12-7-13-9-6-5-8-3-4-2단계:
                                                          // 최종 주문 접수에 사용할 배송정보 입력값 확보
                                                          final orderDepositor =
                                                              depositorController
                                                                  .text
                                                                  .trim();

                                                          final orderRecipientName =
                                                              recipientNameController
                                                                  .text
                                                                  .trim();

                                                          // 최종 주문에 사용할 배송주소 고정
                                                          final orderAddress =
                                                              selectedAddress
                                                                  .deliveryAddress;
                                                          final orderPostalCode =
                                                              selectedAddress
                                                                  .postalCode;
                                                          final orderBaseAddress =
                                                              selectedAddress
                                                                  .baseAddress;
                                                          final orderDetailAddress =
                                                              selectedAddress
                                                                  .detailAddress;

                                                          final orderMemo =
                                                              orderMemoController
                                                                  .text
                                                                  .trim();

                                                          // 주문 접수 전 입력 키보드 닫기
                                                          FocusScope.of(context)
                                                              .unfocus();

                                                          // 153-12-7-13-9-6-5-8-3-4-1단계:
                                                          // 최종 주문 검증 및 처리 상태 활성화
                                                          setDialogState(() {
                                                            _isFinalOrderValidating =
                                                                true;

                                                            // 153-12-7-13-9-6-5-8-3-4-4-5단계:
                                                            // 새로운 최종 검증 시작 시 이전 오류 초기화
                                                            _finalOrderValidationError =
                                                                null;
                                                          });

                                                          try {
                                                            // 153-12-7-13-9-6-5-8-3-4-3단계:
                                                            // 실제 주문 접수 직전 최신 상품 정보 재검증
                                                            debugPrint(
                                                              '🛒 실제 주문 접수 직전 최신 상품 정보 확인 시작',
                                                            );

                                                            final finalRefreshResult =
                                                                await cartProvider
                                                                    .refreshCartProducts();

                                                            // 비동기 상품 조회 이후 팝업 상태 확인
                                                            if (!context
                                                                .mounted) {
                                                              return;
                                                            }

                                                            // 153-12-7-13-9-6-5-8-3-4-4-3단계:
                                                            // 최신 상품 정보 조회 실패 시 팝업 내부 안내
                                                            if (!finalRefreshResult
                                                                .success) {
                                                              debugPrint(
                                                                '⚠️ 최종 주문 상품 정보 갱신 실패: '
                                                                '${finalRefreshResult.errorMessage}',
                                                              );

                                                              setDialogState(() {
                                                                _finalOrderValidationError =
                                                                    '최신 반찬 정보를 확인하지 못했어요.\n'
                                                                    '잠시 후 다시 시도해 주세요.';
                                                              });

                                                              // 153-12-7-13-9-6-5-2-5-4단계:
                                                              // 최종 상품 정보 조회 실패 안내 즉시 표시
                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );

                                                              return;
                                                            }

                                                            // 153-12-7-13-9-6-5-8-3-4-4-4단계:
                                                            // 상품 변경 및 주문 불가능 상태 팝업 내부 안내
                                                            if (!cartProvider
                                                                .canPlaceOrder) {
                                                              debugPrint(
                                                                '⚠️ 최종 주문 검증 차단: '
                                                                '${cartProvider.cartOrderBlockReason}',
                                                              );

                                                              final validationMessages =
                                                                  <String>[];

                                                              // 숨김 또는 삭제된 상품 안내
                                                              if (cartProvider
                                                                  .pendingRemovedItems
                                                                  .isNotEmpty) {
                                                                validationMessages
                                                                    .add(
                                                                      '현재 주문할 수 없는 반찬이 '
                                                                      '장바구니에서 제외되었어요.',
                                                                    );
                                                              }

                                                              // 가격이 변경된 상품 안내
                                                              if (cartProvider
                                                                  .pendingPriceChanges
                                                                  .isNotEmpty) {
                                                                validationMessages
                                                                    .add(
                                                                      '일부 반찬의 판매가격이 변경되었어요.',
                                                                    );
                                                              }

                                                              // 판매 준비중인 상품 안내
                                                              if (cartProvider
                                                                  .hasStoppedCartItems) {
                                                                validationMessages
                                                                    .add(
                                                                      '판매 준비중인 반찬이 있어요.',
                                                                    );
                                                              }

                                                              // 장바구니 전체 상품 제외 안내
                                                              if (cartProvider
                                                                  .items
                                                                  .isEmpty) {
                                                                validationMessages
                                                                    .add(
                                                                      '장바구니에 주문 가능한 반찬이 없어요.',
                                                                    );
                                                              }

                                                              // 기타 주문 차단 사유 보호
                                                              if (validationMessages
                                                                  .isEmpty) {
                                                                validationMessages.add(
                                                                  cartProvider
                                                                          .cartOrderBlockReason ??
                                                                      '현재 주문을 진행할 수 없어요.',
                                                                );
                                                              }

                                                              validationMessages
                                                                  .add(
                                                                    '장바구니 내용을 다시 확인해 주세요.',
                                                                  );

                                                              setDialogState(() {
                                                                _finalOrderValidationError =
                                                                    validationMessages
                                                                        .join(
                                                                          '\n\n',
                                                                        );
                                                              });

                                                              // 153-12-7-13-9-6-5-2-5-5단계:
                                                              // 상품 변경 및 주문 불가 사유 통합 팝업 표시
                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );

                                                              return;
                                                            }

                                                            debugPrint(
                                                              '✅ 실제 주문 접수 직전 최신 상품 정보 확인 완료',
                                                            );

                                                            // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-4단계:
                                                            // 실제 주문 접수 직전 회원 및 JWT 인증정보 재확인
                                                            final finalOrderToken =
                                                                await AuthService.captureOrderToken(
                                                                  expectedMemberId:
                                                                      orderMemberId,
                                                                );

                                                            // 비동기 인증정보 조회 이후 화면 및 팝업 상태 확인
                                                            if (!context
                                                                    .mounted ||
                                                                !dialogContext
                                                                    .mounted) {
                                                              return;
                                                            }

                                                            // 주문 시작 이후 로그인 인증정보 변경 시 실제 주문 차단
                                                            if (finalOrderToken ==
                                                                    null ||
                                                                finalOrderToken !=
                                                                    orderToken) {
                                                              debugPrint(
                                                                '⚠️ 장바구니 주문 차단: 로그인 인증정보 변경',
                                                              );

                                                              setDialogState(() {
                                                                _finalOrderValidationError =
                                                                    '로그인 정보가 변경되었어요.\n'
                                                                    '현재 주문 창을 닫고 다시 주문해 주세요.';
                                                              });

                                                              // 153-12-7-13-9-6-5-2-5-6단계:
                                                              // 로그인 인증정보 변경 안내 즉시 표시
                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );

                                                              return;
                                                            }

                                                            // 인증정보 조회 중 장바구니 주문 조건 변경 여부 재확인
                                                            if (!cartProvider
                                                                .canPlaceOrder) {
                                                              setDialogState(() {
                                                                _finalOrderValidationError =
                                                                    cartProvider
                                                                        .cartOrderBlockReason ??
                                                                    '장바구니 정보를 다시 확인해 주세요.';
                                                              });

                                                              // 153-12-7-13-9-6-5-2-5-7단계:
                                                              // 장바구니 주문 가능 조건 변경 안내 즉시 표시
                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );

                                                              return;
                                                            }

                                                            // 고객 확인 이후 상품, 수량, 가격 변경 여부 확인
                                                            if (!cartProvider
                                                                .matchesConfirmedOrderItems(
                                                                  confirmedOrderItems,
                                                                )) {
                                                              setDialogState(() {
                                                                _finalOrderValidationError =
                                                                    '주문 상품 또는 구매 옵션, 수량, 가격, '
                                                                    '내용량, 개별 요청사항이 변경되었어요.\n'
                                                                    '현재 주문 창을 닫고 장바구니를 다시 확인해 주세요.';
                                                              });

                                                              // 153-12-7-13-9-6-5-2-5-8단계:
                                                              // 고객 확인 주문 정보 불일치 안내 즉시 표시
                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );

                                                              return;
                                                            }

                                                            // 153-12-7-13-11-7-4단계:
                                                            // 고객이 확인한 주문금액과 현재 장바구니 금액 비교
                                                            if (cartProvider
                                                                        .productTotalPrice !=
                                                                    confirmedProductTotalPrice ||
                                                                cartProvider
                                                                        .deliveryFee !=
                                                                    confirmedDeliveryFee ||
                                                                cartProvider
                                                                        .finalTotalPrice !=
                                                                    confirmedTotal) {
                                                              setDialogState(() {
                                                                _finalOrderValidationError =
                                                                    '주문금액 또는 배송비가 변경되었어요.\n'
                                                                    '현재 주문 창을 닫고 장바구니를 다시 확인해 주세요.';
                                                              });

                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );

                                                              return;
                                                            }

                                                            // 고객이 최종 확인한 배송비 포함 입금금액 사용
                                                            final total =
                                                                confirmedTotal;

                                                            // 💥 [버그 박멸] 주소와 입금자를 정확하게 아규먼트로 바인딩하여 함수를 호출합니다!

                                                            // 153-12-7-13-9-6-5-8-3-4-2단계:
                                                            // 확보된 배송정보를 실제 주문 요청에 전달

                                                            // 153-12-7-13-9-6-5-8-3-4-5-2-6-3-2단계:
                                                            // 실제 주문 요청 시작 상태 기록
                                                            hasOrderRequestStarted =
                                                                true;

                                                            // 153-12-7-13-9-6-5-8-3-4-5-2-1단계:
                                                            // 최종 상품 검증에 사용한 동일 CartProvider로 주문 요청

                                                            final bool
                                                            isSuccess = await cartProvider.placeOrderFromCartWithDetails(
                                                              address:
                                                                  orderAddress,
                                                              postalCode:
                                                                  orderPostalCode,
                                                              baseAddress:
                                                                  orderBaseAddress,
                                                              detailAddress:
                                                                  orderDetailAddress,
                                                              depositor:
                                                                  orderDepositor,
                                                              recipientName:
                                                                  orderRecipientName,
                                                              recipientPhone:
                                                                  recipientPhone,
                                                              // 149-7-44-9-20단계: 주문 요청사항 전달
                                                              orderMemo:
                                                                  orderMemo,

                                                              // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-3-5-5단계:
                                                              // 최종 검증을 통과한 주문 회원번호 및 JWT 전달
                                                              expectedMemberId:
                                                                  orderMemberId,
                                                              expectedOrderToken:
                                                                  finalOrderToken,
                                                              confirmedItems:
                                                                  confirmedOrderItems,

                                                              // 153-12-7-13-11-7-4단계:
                                                              // 고객이 최종 확인한 주문금액 전달
                                                              expectedProductTotalPrice:
                                                                  confirmedProductTotalPrice,
                                                              expectedDeliveryFee:
                                                                  confirmedDeliveryFee,
                                                              expectedTotalPrice:
                                                                  confirmedTotal,
                                                            );

                                                            // 비동기 주문 응답 이후 팝업 상태 확인
                                                            if (!context
                                                                .mounted) {
                                                              return;
                                                            }

                                                            if (isSuccess) {
                                                              // 149-7-43-4-4단계: 정상 주문 시 마지막 배송정보 저장
                                                              // 153-12-7-13-9-6-5-8-3-4-2단계:
                                                              // 실제 주문에 사용한 배송정보와 동일한 값 저장

                                                              // 153-12-7-13-9-6-5-8-3-4-5-2-3단계:
                                                              // 배송정보 저장 실패가 정상 주문 완료를 방해하지 않도록 보호
                                                              try {
                                                                await saveLastDeliveryInfo(
                                                                  depositor:
                                                                      orderDepositor,
                                                                  recipientName:
                                                                      orderRecipientName,
                                                                  recipientPhone:
                                                                      recipientPhone,
                                                                  address:
                                                                      orderAddress,
                                                                  postalCode:
                                                                      orderPostalCode,
                                                                  baseAddress:
                                                                      orderBaseAddress,
                                                                  detailAddress:
                                                                      orderDetailAddress,
                                                                  orderMemberId:
                                                                      orderMemberId,
                                                                );
                                                              } catch (error) {
                                                                debugPrint(
                                                                  '⚠️ 주문 접수 성공 후 마지막 배송정보 저장 실패: '
                                                                  '${error.runtimeType}',
                                                                );
                                                              }

                                                              if (!context
                                                                  .mounted) {
                                                                return;
                                                              }

                                                              // 153-12-7-13-9-6-5-8-3-4-5-2-4-4단계:
                                                              // 정상 주문 완료 시 팝업 종료 전 검증 상태 해제
                                                              _isFinalOrderValidating =
                                                                  false;

                                                              // 153-12-7-13-9-6-5-8-3-4-5-2-4-2단계:
                                                              // 정상 주문 접수 결과 및 최종 주문금액 반환
                                                              Navigator.pop<
                                                                int
                                                              >(
                                                                dialogContext,
                                                                total,
                                                              );

                                                              return;
                                                            } else {
                                                              // 153-12-7-13-9-6-5-8-3-4-5-2-1단계:
                                                              // 실제 주문을 요청한 동일 CartProvider에서 오류 확인
                                                              final errorMessage =
                                                                  cartProvider
                                                                      .lastOrderError ??
                                                                  '주문 처리 중 문제가 발생했습니다.';

                                                              // 153-12-7-13-9-6-5-8-3-4-5-2-2단계:
                                                              // 실제 주문 API 실패 시 팝업 내부 안내
                                                              debugPrint(
                                                                '⚠️ 실제 주문 접수 성공 여부 확인 실패: '
                                                                '$errorMessage',
                                                              );

                                                              setDialogState(() {
                                                                if (cartProvider
                                                                    .isOrderSubmissionUnknown) {
                                                                  _finalOrderValidationError =
                                                                      '주문 접수가 정상적으로 완료되었는지 '
                                                                      '확인하지 못했어요.\n\n'
                                                                      '중복 주문을 방지하기 위해 '
                                                                      '다시 주문하기 전에 주문내역을 확인해 주세요.';
                                                                } else {
                                                                  _finalOrderValidationError =
                                                                      cartProvider
                                                                          .lastOrderError ??
                                                                      '주문을 진행할 수 없어요.\n'
                                                                          '로그인 상태와 장바구니 내용을 다시 확인해 주세요.';
                                                                }
                                                              });

                                                              // 153-12-7-13-9-6-5-2-5-9단계:
                                                              // 실제 주문 요청 실패 및 접수 여부 불명확 안내
                                                              await _showOrderValidationErrorDialog(
                                                                dialogContext,
                                                                _finalOrderValidationError!,
                                                              );
                                                            }
                                                          } finally {
                                                            // 153-12-7-13-9-6-5-8-3-4-1단계:
                                                            // 최종 주문 검증 및 처리 상태 해제

                                                            // 153-12-7-13-9-6-5-8-3-4-5-2-4-4단계:
                                                            // 종료된 배송정보 팝업의 불필요한 상태 갱신 방지
                                                            if (_isFinalOrderValidating &&
                                                                context
                                                                    .mounted &&
                                                                dialogContext
                                                                    .mounted &&
                                                                ModalRoute.of(
                                                                      dialogContext,
                                                                    )?.isCurrent ==
                                                                    true) {
                                                              setDialogState(() {
                                                                _isFinalOrderValidating =
                                                                    false;
                                                              });
                                                            } else {
                                                              _isFinalOrderValidating =
                                                                  false;
                                                            }
                                                          }
                                                        },

                                                  // 최종 주문 검증 및 처리 중 로딩 표시
                                                  child: _isFinalOrderValidating
                                                      ? const Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            SizedBox(
                                                              width: 16,
                                                              height: 16,
                                                              child:
                                                                  CircularProgressIndicator(
                                                                    strokeWidth:
                                                                        2,
                                                                    color: Colors
                                                                        .white70,
                                                                  ),
                                                            ),
                                                            SizedBox(width: 8),
                                                            Text(
                                                              '주문 확인 중',
                                                              style: TextStyle(
                                                                fontSize: 15,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ],
                                                        )
                                                      : const Text(
                                                          '주문 접수하기',
                                                          style: TextStyle(
                                                            fontSize: 15,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );

                                      // 153-12-7-13-9-6-5-8-3-4-5-2-5-2단계:

                                      // 153-12-7-13-9-6-5-8-3-4-5-2-5-2단계:
                                      // 배송정보 팝업 실행 및 정상 주문금액 반환
                                      completedOrderTotal = await Navigator.of(
                                        context,
                                        rootNavigator: true,
                                      ).push<int>(deliveryDialogRoute);

                                      // 153-12-7-13-9-6-5-8-3-4-5-2-5-3단계:
                                      // 팝업 종료 애니메이션 및 Route 제거 완료 대기
                                      await deliveryDialogRoute.completed;
                                    } finally {
                                      postalCodeController.dispose();
                                      baseAddressController.dispose();
                                      detailAddressController.dispose();

                                      depositorController.dispose();
                                      recipientNameController.dispose();
                                      recipientPhoneController.dispose();
                                      orderMemoController.dispose();

                                      debugPrint('✅ 배송정보 입력 컨트롤러 7개 해제 완료');
                                    }

                                    // 153-12-7-13-9-6-5-8-3-4-5-2-4-3단계:
                                    // 배송정보 팝업 종료 후 정상 주문 결과 확인
                                    if (!mounted) {
                                      return;
                                    }

                                    if (completedOrderTotal != null) {
                                      await _showOrderSuccessDialog(
                                        completedOrderTotal,
                                      );
                                    }
                                  } catch (error) {
                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-3-2단계:
                                    // 전체 주문 진행 중 예상하지 못한 예외 보호
                                    debugPrint(
                                      '⚠️ 주문 진행 중 예외 발생: '
                                      '${error.runtimeType}',
                                    );

                                    if (mounted && context.mounted) {
                                      final message = hasOrderRequestStarted
                                          ? '주문 처리 결과를 확인해 주세요.\n'
                                                '다시 주문하기 전에 주문내역을 확인해 주세요.'
                                          : '주문 준비 중 문제가 발생했어요.\n'
                                                '잠시 후 다시 시도해 주세요.';

                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(message),
                                          backgroundColor: const Color(
                                            0xFF80501F,
                                          ),
                                          duration: const Duration(seconds: 5),
                                        ),
                                      );
                                    }
                                  } finally {
                                    // 153-12-7-13-9-6-5-8-3-4-5-2-6-3-3단계:
                                    // 전체 주문 절차 종료 시 주문 관련 상태 초기화
                                    if (mounted) {
                                      setState(() {
                                        _isOrderFlowActive = false;
                                        _isFinalOrderValidating = false;
                                        _finalOrderValidationError = null;
                                      });
                                    } else {
                                      _isOrderFlowActive = false;
                                      _isFinalOrderValidating = false;
                                      _finalOrderValidationError = null;
                                    }
                                  }
                                },
                          // 149-7-43-5-9단계: 장바구니 하단 주문 버튼 디자인

                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.shopping_bag_outlined, size: 21),

                              const SizedBox(width: 10),

                              Flexible(
                                child: Text(
                                  cartProvider.isRefreshingCart
                                      ? '반찬 정보 확인 중'
                                      : !cartProvider.canPlaceOrder
                                      ? '주문하기'
                                      : '${_formatCartNoticePrice(cartProvider.finalTotalPrice)}원 주문하기',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),

                              const Icon(Icons.arrow_forward_rounded, size: 19),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

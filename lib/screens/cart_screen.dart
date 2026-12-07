// lib/screens/cart_screen.dart 전체 교체
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cart_provider.dart';
import '../utils/image_url_helper.dart';
import '../services/auth_service.dart';

// 149-7-43-4단계: 회원별 마지막 배송정보 불러오기
Future<Map<String, String>> loadLastDeliveryInfo() async {
  final prefs = await SharedPreferences.getInstance();
  final memberId = prefs.getString('member_id');

  if (memberId == null || memberId.isEmpty) {
    return {};
  }

  final key = 'delivery_info_member_$memberId';

  return {
    'depositor': prefs.getString('${key}_depositor') ?? '',
    'recipientName': prefs.getString('${key}_recipientName') ?? '',
    'recipientPhone': prefs.getString('${key}_recipientPhone') ?? '',
    'address': prefs.getString('${key}_address') ?? '',
  };
}

// 149-7-43-4단계: 주문 성공 시 배송정보 저장
Future<void> saveLastDeliveryInfo({
  required String depositor,
  required String recipientName,
  required String recipientPhone,
  required String address,

  // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-2-1단계:
  // 주문을 시작한 회원번호 직접 전달
  String? orderMemberId,
}) async {
  final prefs = await SharedPreferences.getInstance();

  // 주문 회원번호가 전달되면 해당 회원의 저장 공간 사용
  // 기존 호출부 호환을 위한 현재 회원번호 조회는 임시 유지
  final memberId = orderMemberId ?? prefs.getString('member_id');

  // 정상적인 회원번호 형식 확인
  if (memberId == null || !RegExp(r'^[1-9][0-9]*$').hasMatch(memberId)) {
    throw StateError('배송정보 저장 회원번호를 확인할 수 없습니다.');
  }

  final key = 'delivery_info_member_$memberId';

  // 153-12-7-13-9-6-5-8-3-4-5-2-3단계:
  // 마지막 배송정보 저장 결과 확인
  final depositorSaved = await prefs.setString(
    '${key}_depositor',
    depositor.trim(),
  );

  final recipientNameSaved = await prefs.setString(
    '${key}_recipientName',
    recipientName.trim(),
  );

  final recipientPhoneSaved = await prefs.setString(
    '${key}_recipientPhone',
    recipientPhone.trim(),
  );

  final addressSaved = await prefs.setString('${key}_address', address.trim());

  // 배송정보 중 하나라도 저장에 실패하면 예외 전달
  if (!depositorSaved ||
      !recipientNameSaved ||
      !recipientPhoneSaved ||
      !addressSaved) {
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

  // 153-12-7-13-9-6-5-8-3-1단계:
  // 실제 주문 접수 직전 최신 상품 정보 검증 상태
  bool _isFinalOrderValidating = false;

  // 153-12-7-13-9-6-5-8-3-4-4-1단계:
  // 최종 주문 검증 실패 및 주문 차단 안내 메시지

  String? _finalOrderValidationError;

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

  // 153-12-7-13-9-6-4-6-2단계:
  // 상품 제거 및 가격 변경 고객 안내 복구
  Widget _buildCartChangeNotice(CartProvider cartProvider) {
    if (!cartProvider.hasPendingCartChanges) {
      return const SizedBox.shrink();
    }

    final removedItems = cartProvider.pendingRemovedItems;

    final priceChanges = cartProvider.pendingPriceChanges;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE9C79D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: Color(0xFFF47B08),
                size: 25,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  '장바구니 상품 변경 안내',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF80501F),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 숨김·삭제 상품 제거 안내
                  if (removedItems.isNotEmpty) ...[
                    const Text(
                      '현재 주문할 수 없는 반찬이 '
                      '장바구니에서 제외되었어요.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Color(0xFF80501F),
                      ),
                    ),

                    const SizedBox(height: 6),

                    ...removedItems.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• ${item.banchan.name} '
                          '(${item.quantity}개)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF80501F),
                          ),
                        ),
                      ),
                    ),
                  ],

                  if (removedItems.isNotEmpty && priceChanges.isNotEmpty)
                    const Divider(height: 24, color: Color(0xFFE9C79D)),

                  // 가격 변경 안내
                  if (priceChanges.isNotEmpty) ...[
                    const Text(
                      '반찬 가격이 변경되었어요.',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF80501F),
                      ),
                    ),

                    const SizedBox(height: 8),

                    ...priceChanges.map(
                      (change) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              change.productName,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF80501F),
                              ),
                            ),

                            const SizedBox(height: 4),

                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${change.oldPrice}원',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 16,
                                  color: Color(0xFF80501F),
                                ),
                                Text(
                                  '${change.newPrice}원',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFF47B08),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            '변경된 장바구니 내용을 확인해 주세요.',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Color(0xFF80501F),
            ),
          ),

          const SizedBox(height: 8),

          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: cartProvider.isRefreshingCart
                  ? null
                  : cartProvider.dismissCartChangeNotice,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: const Color(0xFF244C3A),
                disabledForegroundColor: Colors.white70,
                disabledBackgroundColor: Colors.grey,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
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
      ),
    );
  }

  // 153-12-7-13-9-6-4-6-3단계:
  // 판매중지 상품 장바구니 유지 및 고객 안내
  Widget _buildStoppedCartNotice(CartProvider cartProvider) {
    final stoppedCount = cartProvider.stoppedCartItemCount;

    if (stoppedCount == 0) {
      return const SizedBox.shrink();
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
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFFF47B08),
            size: 25,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '판매 준비중인 반찬 안내',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF80501F),
                  ),
                ),

                const SizedBox(height: 6),

                Text(
                  '현재 판매 준비중인 반찬이 '
                  '$stoppedCount종 있어요.',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF80501F),
                  ),
                ),

                const SizedBox(height: 6),

                const Text(
                  '판매가 재개되면 다시 주문할 수 있어요.\n'
                  '지금 주문하시려면 해당 반찬을 '
                  '제외해 주세요.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFF80501F),
                  ),
                ),
              ],
            ),
          ),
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
            onPressed: () async {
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
                      onPressed: () async {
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

  // 153-12-7-13-9-6-3-6-2단계:
  // 로그인 복원 중 제거된 상품 고객 안내
  Widget _buildRestoreNotice(CartProvider cartProvider) {
    final removedCount = cartProvider.removedItemsDuringRestore;

    if (removedCount == 0) {
      return const SizedBox.shrink();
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: Color(0xFFF47B08),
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
                        color: Color(0xFF80501F),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '현재 주문할 수 없는 반찬 '
                      '$removedCount종이 장바구니에서 '
                      '제외되었어요.',
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Color(0xFF80501F),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: cartProvider.dismissRestoreNotice,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: const Color(0xFF244C3A),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                '확인했어요',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartProvider = context.watch<CartProvider>();
    final cartItems = cartProvider.items;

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

                // 로그인 복원 중 상품 제거 안내
                SliverToBoxAdapter(child: _buildRestoreNotice(cartProvider)),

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

                      // 로그인 복원 중 상품 제거 안내
                      SliverToBoxAdapter(
                        child: _buildRestoreNotice(cartProvider),
                      ),

                      // 상품 제거 및 가격 변경 안내
                      SliverToBoxAdapter(
                        child: _buildCartChangeNotice(cartProvider),
                      ),

                      // 판매중지 상품 안내
                      SliverToBoxAdapter(
                        child: _buildStoppedCartNotice(cartProvider),
                      ),

                      // 장바구니 상품 목록
                      SliverPadding(
                        padding: const EdgeInsets.all(12),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final item = cartItems[index];

                            // 153-12-7-13-9-6-4-6-3단계:
                            // 상품별 판매중지 상태 확인
                            final bool isStopped = !item.banchan.isSaleEnabled;

                            // 153-12-7-13-9-6-4-7단계:
                            // 장바구니 상품별 수량 변경 가능 여부
                            final bool canDecrease = cartProvider.canModifyCart;

                            final bool canIncrease =
                                cartProvider.canModifyCart &&
                                !isStopped &&
                                item.banchan.isVisible &&
                                item.quantity < 99;

                            // 153-11-9-11-6-9-2단계: 장바구니 이미지 주소 검증
                            final imageUrl = getImageUrl(item.banchan.imageUrl);
                            final imageUri = Uri.tryParse(imageUrl);

                            final bool hasValidImage =
                                imageUrl.isNotEmpty &&
                                imageUri != null &&
                                imageUri.path.startsWith('/images/products/');

                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),

                              // 판매중지 상품 카드 배경색
                              color: isStopped
                                  ? const Color(0xFFF0F0ED)
                                  : Colors.white,

                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: isStopped
                                      ? const Color(0xFFD5D5D5)
                                      : Colors.transparent,
                                ),
                              ),

                              elevation: isStopped ? 0 : 2,
                              child: Padding(
                                padding: const EdgeInsets.all(10.0),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: hasValidImage
                                          ? Image.network(
                                              imageUrl,
                                              width: 70,
                                              height: 70,
                                              fit: BoxFit.cover,
                                              errorBuilder:
                                                  (
                                                    context,
                                                    error,
                                                    stackTrace,
                                                  ) => Container(
                                                    width: 70,
                                                    height: 70,
                                                    color:
                                                        Colors.orange.shade50,
                                                    child: const Icon(
                                                      Icons.fastfood,
                                                      color: Colors.orange,
                                                    ),
                                                  ),
                                            )
                                          : Container(
                                              width: 70,
                                              height: 70,
                                              color: Colors.orange.shade50,
                                              child: const Icon(
                                                Icons.fastfood,
                                                color: Colors.orange,
                                              ),
                                            ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.banchan.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                              color: isStopped
                                                  ? Colors.grey.shade700
                                                  : const Color(0xFF244C3A),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),

                                          // 판매중지 상품 상태 안내
                                          if (isStopped) ...[
                                            const SizedBox(height: 4),

                                            const Text(
                                              '현재 판매 준비중',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFFD47818),
                                              ),
                                            ),
                                          ],

                                          const SizedBox(height: 4),

                                          Text(
                                            '${item.banchan.price}원',
                                            style: TextStyle(
                                              color: isStopped
                                                  ? Colors.grey.shade600
                                                  : Colors.orange.shade800,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        IconButton(
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 22,
                                          ),
                                          color: const Color(0xFF244C3A),
                                          disabledColor: Colors.grey.shade400,
                                          onPressed: canDecrease
                                              ? () {
                                                  cartProvider.decreaseQuantity(
                                                    index,
                                                  );
                                                }
                                              : null,
                                        ),
                                        Text(
                                          '${item.quantity}',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 22,
                                          ),
                                          color: const Color(0xFF244C3A),
                                          disabledColor: Colors.grey.shade400,
                                          onPressed: canIncrease
                                              ? () {
                                                  cartProvider.increaseQuantity(
                                                    index,
                                                  );
                                                }
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }, childCount: cartItems.length),
                        ),
                      ),
                    ],
                  ),
                ),

                // 하단 실시간 총 결제 금액 계산 바
                Container(
                  padding: const EdgeInsets.all(20),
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
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '총 결제 금액',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${cartProvider.totalPrice}원',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Colors.redAccent,
                              ),
                            ),
                          ],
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

                                              ...cartProvider.items.map(
                                                (item) => Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 6,
                                                      ),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          '${item.banchan.name} × ${item.quantity}',
                                                        ),
                                                      ),
                                                      Text(
                                                        '${item.banchan.price * item.quantity}원',
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),

                                              const Divider(height: 24),

                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  const Text(
                                                    '총 주문금액',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${cartProvider.totalPrice}원',
                                                    style: const TextStyle(
                                                      color: Color(0xFF244C3A),
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ],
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
                                    final TextEditingController
                                    addressController = TextEditingController(
                                      text: lastDeliveryInfo['address'] ?? '',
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
                                                    // 149-7-43-5-15단계: 배송지 주소 제목
                                                    const Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        '받으실 배송지 주소',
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
                                                    // 149-7-43-5-5단계: 배송지 주소 입력창 디자인
                                                    TextField(
                                                      controller:
                                                          addressController,
                                                      readOnly:
                                                          _isFinalOrderValidating,
                                                      maxLines: 2,
                                                      minLines: 1,
                                                      keyboardType:
                                                          TextInputType
                                                              .streetAddress,
                                                      decoration: InputDecoration(
                                                        hintText: '도로명 주소와 상세주소를 입력해 주세요',
                                                        floatingLabelBehavior:
                                                            FloatingLabelBehavior
                                                                .never,
                                                        filled: true,
                                                        fillColor: const Color(
                                                          0xFFFFFBF5,
                                                        ),
                                                        prefixIcon: const Icon(
                                                          Icons
                                                              .location_on_outlined,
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

                                                    // 153-12-7-13-9-6-5-8-3-4-4-2단계:
                                                    // 최종 주문 검증 실패 및 주문 차단 안내
                                                    if (_finalOrderValidationError !=
                                                        null) ...[
                                                      const SizedBox(
                                                        height: 16,
                                                      ),

                                                      Container(
                                                        width: double.infinity,
                                                        padding:
                                                            const EdgeInsets.all(
                                                              14,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: const Color(
                                                            0xFFFFF3E1,
                                                          ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                12,
                                                              ),
                                                          border: Border.all(
                                                            color: const Color(
                                                              0xFFE9C79D,
                                                            ),
                                                          ),
                                                        ),
                                                        child: Row(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            const Icon(
                                                              Icons
                                                                  .info_outline,
                                                              color: Color(
                                                                0xFFD47818,
                                                              ),
                                                              size: 24,
                                                            ),

                                                            const SizedBox(
                                                              width: 10,
                                                            ),

                                                            Expanded(
                                                              child: Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .start,
                                                                children: [
                                                                  const Text(
                                                                    '주문 확인 안내',
                                                                    style: TextStyle(
                                                                      fontSize:
                                                                          14,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .bold,
                                                                      color: Color(
                                                                        0xFF80501F,
                                                                      ),
                                                                    ),
                                                                  ),

                                                                  const SizedBox(
                                                                    height: 6,
                                                                  ),

                                                                  Text(
                                                                    _finalOrderValidationError!,
                                                                    style: const TextStyle(
                                                                      fontSize:
                                                                          13,
                                                                      height:
                                                                          1.5,
                                                                      color: Color(
                                                                        0xFF80501F,
                                                                      ),
                                                                    ),
                                                                  ),

                                                                  const SizedBox(
                                                                    height: 8,
                                                                  ),

                                                                  const Text(
                                                                    '입력하신 배송정보는 그대로 유지됩니다.',
                                                                    style: TextStyle(
                                                                      fontSize:
                                                                          12,
                                                                      height:
                                                                          1.5,
                                                                      color: Color(
                                                                        0xFF80501F,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ],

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
                                                      child: Row(
                                                        children: [
                                                          const Expanded(
                                                            child: Text(
                                                              '최종 주문금액',
                                                              style: TextStyle(
                                                                fontSize: 14,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                                color: Color(
                                                                  0xFF607568,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          Text(
                                                            '${cartProvider.totalPrice}원',
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 20,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  color: Color(
                                                                    0xFF244C3A,
                                                                  ),
                                                                ),
                                                          ),
                                                        ],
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
                                                                  .isEmpty ||
                                                              addressController
                                                                  .text
                                                                  .trim()
                                                                  .isEmpty) {
                                                            ScaffoldMessenger.of(
                                                              context,
                                                            ).showSnackBar(
                                                              const SnackBar(
                                                                content: Text(
                                                                  '⚠️ 입금자명, 받으시는 분, 연락처, 배송 주소를 모두 입력해주세요.',
                                                                ),
                                                              ),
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
                                                            ScaffoldMessenger.of(
                                                              context,
                                                            ).showSnackBar(
                                                              const SnackBar(
                                                                content: Text(
                                                                  '⚠️ 받으시는 분의 휴대폰 번호를 정확히 입력해주세요.',
                                                                ),
                                                              ),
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

                                                          final orderAddress =
                                                              addressController
                                                                  .text
                                                                  .trim();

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

                                                              return;
                                                            }

                                                            final total =
                                                                cartProvider
                                                                    .totalPrice;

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
                                                                _finalOrderValidationError =
                                                                    '주문 접수가 정상적으로 완료되었는지 '
                                                                    '확인하지 못했어요.\n\n'
                                                                    '중복 주문을 방지하기 위해 '
                                                                    '다시 주문하기 전에 주문내역을 확인해 주세요.';
                                                              });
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
                                      addressController.dispose();
                                      depositorController.dispose();
                                      recipientNameController.dispose();
                                      recipientPhoneController.dispose();
                                      orderMemoController.dispose();

                                      debugPrint('✅ 배송정보 입력 컨트롤러 5개 해제 완료');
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

                              Text(
                                cartProvider.isRefreshingCart
                                    ? '반찬 정보 확인 중'
                                    : '주문하기',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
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

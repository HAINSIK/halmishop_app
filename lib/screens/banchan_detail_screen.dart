// lib/screens/banchan_detail_screen.dart 전체 교체
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cart_screen.dart';
import '../models/banchan_model.dart';
import '../cart_provider.dart';
import 'order_list_screen.dart'; // 👈 주문 완료 후 주문내역 이동을 위해 추가
import '../models/order_model.dart';
import '../services/order_service.dart';
import '../services/banchan_service.dart';
import '../services/api_config.dart';
import '../services/auth_service.dart';
import '../models/delivery_address_model.dart';
import '../widgets/delivery_address_fields.dart';
import '../models/product_option_model.dart';
import '../services/product_option_service.dart';

import 'package:halmishop_app/utils/image_url_helper.dart';

class BanchanDetailScreen extends StatefulWidget {
  final Banchan banchan;

  // 153-5-2-4단계: 메인 화면 탭 이동 요청
  final ValueChanged<int>? onNavigateToTab;

  const BanchanDetailScreen({
    super.key,
    required this.banchan,
    this.onNavigateToTab,
  });

  @override
  State<BanchanDetailScreen> createState() => _BanchanDetailScreenState();
}

class _BanchanDetailScreenState extends State<BanchanDetailScreen> {
  // 148-5-8-4단계: 상세사진 조회 결과 보관
  late Future<List<String>> _detailImagesFuture;

  // 153-12-7-13-10-2-1단계: 고객 구매 옵션 관리
  final ProductOptionService _productOptionService = ProductOptionService();

  // 구매 가능한 옵션 목록
  List<ProductOption> _availableOptions = [];

  // 고객이 선택한 구매 옵션
  ProductOption? _selectedOption;

  // 구매 수량
  int _selectedQuantity = 1;

  // 구매 옵션 조회 상태
  bool _isOptionsLoading = true;

  // 구매 옵션 조회 오류
  String? _optionsErrorMessage;

  // 153-12-7-13-9-6-3-4단계:
  // 바로주문 중복 실행 및 중복 접수 보호
  bool _isDirectOrderFlowActive = false;
  bool _isDirectOrderSubmitting = false;

  final OrderService _directOrderService = OrderService();

  final BanchanService _directOrderBanchanService = BanchanService();

  // 153-12-7-13-11-7-5-2단계:
  // 바로주문 직전 최신 상품 및 구매 옵션 검증
  Future<String?> _validateDirectOrderProduct(
    OrderItemRequest confirmedItem,
  ) async {
    try {
      final products = await _directOrderBanchanService.fetchBanchanList();

      if (_directOrderBanchanService.lastBanchanLoadError != null) {
        return '최신 반찬 정보를 확인하지 못했어요.\n'
            '잠시 후 다시 시도해 주세요.';
      }

      Banchan? latestProduct;

      for (final product in products) {
        if (product.id == confirmedItem.id) {
          latestProduct = product;
          break;
        }
      }

      // 삭제 또는 숨김 상품 보호
      if (latestProduct == null || !latestProduct.isVisible) {
        return '현재 주문할 수 없는 반찬이에요.\n'
            '상품 목록을 다시 확인해 주세요.';
      }

      // 판매중지 상품 보호
      if (!latestProduct.isSaleEnabled) {
        return '현재 판매 준비중인 반찬이에요.';
      }

      // 최신 구매 옵션 조회
      final options = await _productOptionService.fetchCartOptions([
        confirmedItem.id,
      ]);

      ProductOption? latestOption;

      for (final option in options) {
        if (option.id == confirmedItem.optionId &&
            option.productId == confirmedItem.id) {
          latestOption = option;
          break;
        }
      }

      // 삭제된 구매 옵션 보호
      if (latestOption == null) {
        return '선택하신 구매 옵션이 더 이상 제공되지 않아요.\n'
            '상품 정보를 다시 확인해 주세요.';
      }

      // 판매중지 구매 옵션 보호
      if (!latestOption.isSaleEnabled) {
        return '선택하신 구매 옵션은 현재 판매 준비중이에요.';
      }

      // 구매 옵션 가격 및 내용량 검증
      final priceChanged =
          latestOption.regularPrice != confirmedItem.expectedPrice;

      final netWeightChanged =
          latestOption.netWeight != confirmedItem.expectedNetWeight;

      if (priceChanged && netWeightChanged) {
        return '선택하신 구매 옵션의 판매가격과 내용량이 변경되었어요.\n'
            '상품 정보를 다시 확인해 주세요.';
      }

      if (priceChanged) {
        return '선택하신 구매 옵션의 판매가격이 변경되었어요.\n'
            '변경된 가격을 다시 확인해 주세요.';
      }

      if (netWeightChanged) {
        return '선택하신 구매 옵션의 내용량이 변경되었어요.\n'
            '상품 정보를 다시 확인해 주세요.';
      }

      return null;
    } catch (error) {
      debugPrint('바로주문 최신 구매 옵션 검증 실패: ${error.runtimeType}');

      return '최신 반찬 정보를 확인하지 못했어요.\n'
          '잠시 후 다시 시도해 주세요.';
    }
  }

  // 바로주문 배송정보 입력 중 오류 안내
  Future<void> _showDirectOrderErrorDialog(
    BuildContext deliveryContext,
    String message,
  ) async {
    if (!mounted || !deliveryContext.mounted) return;

    if (ModalRoute.of(deliveryContext)?.isCurrent != true) {
      return;
    }

    FocusScope.of(deliveryContext).unfocus();

    final navigator = Navigator.of(deliveryContext, rootNavigator: true);

    final route = DialogRoute<void>(
      context: deliveryContext,
      barrierDismissible: false,
      builder: (errorContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.info_outline, color: Color(0xFFF47B08)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '주문 안내',
                  style: TextStyle(
                    color: Color(0xFF244C3A),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            message,
            style: const TextStyle(
              color: Color(0xFF80501F),
              fontSize: 15,
              height: 1.6,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(errorContext).pop();
              },
              child: const Text(
                '확인',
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

    await navigator.push(route);
    await route.completed;
  }

  // 바로주문 완료 안내 및 주문내역 이동
  Future<void> _showDirectOrderSuccessDialog() async {
    if (!mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);

    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (successContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            '🎉 바로 주문 접수 완료!',
            style: TextStyle(
              color: Color(0xFF244C3A),
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            '${widget.banchan.name} 주문이 정상 접수되었어요!\n'
            '주문 내역을 확인해 보셔유.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(successContext).pop();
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

    await navigator.push(route);
    await route.completed;

    if (!mounted) return;

    // 기존 메인 화면 주문내역 탭으로 이동
    final navigateToTab = widget.onNavigateToTab;

    if (navigateToTab != null) {
      navigateToTab(3);
    } else {
      // 기존 탭 이동 기능이 없는 호출부 호환
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const OrderListScreen()),
      );
    }
  }

  // 153-12-7-13-10-3-6-2-1단계:
  // 고객 구매 옵션 장바구니 담기 가능 여부
  bool get _canAddPurchaseOption {
    final option = _selectedOption;

    return !_isOptionsLoading &&
        _optionsErrorMessage == null &&
        !_isDirectOrderFlowActive &&
        widget.banchan.isVisible &&
        widget.banchan.isSaleEnabled &&
        option != null &&
        option.id > 0 &&
        option.productId == widget.banchan.id &&
        option.isSaleEnabled &&
        option.regularPrice > 0 &&
        option.netWeight.trim().isNotEmpty &&
        _selectedQuantity >= 1 &&
        _selectedQuantity <= 99 &&
        _availableOptions.any((available) => available.id == option.id);
  }

  // 153-12-7-13-10-3-6-2-2단계:
  // 고객이 선택한 구매 옵션 및 수량 장바구니 담기
  void _addSelectedPurchaseOptionToCart() {
    if (!mounted || !_canAddPurchaseOption) {
      return;
    }

    final option = _selectedOption;

    if (option == null) return;

    final quantity = _selectedQuantity;

    final cartProvider = context.read<CartProvider>();

    // 선택한 구매 옵션 및 수량 전달
    final errorMessage = cartProvider.addPurchaseOption(
      banchan: widget.banchan,
      option: option,
      quantity: quantity,
    );

    final messenger = ScaffoldMessenger.of(context);

    // 기존 안내 메시지 중복 표시 방지
    messenger.hideCurrentSnackBar();

    // 장바구니 담기 실패 안내
    if (errorMessage != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(errorMessage),
          backgroundColor: const Color(0xFF80501F),
          duration: const Duration(seconds: 3),
        ),
      );

      return;
    }

    // 장바구니 담기 성공 안내
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '👵 ${widget.banchan.name}\n'
          '${_formatPrice(option.regularPrice)}원 / '
          '${option.netWeight} / $quantity개\n'
          '장바구니에 담겼구만유!',
        ),
        backgroundColor: const Color(0xFF244C3A),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // 153-12-7-13-10-2-2단계: 금액 표시
  String _formatPrice(int price) {
    return price.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
  }

  // 153-12-7-13-11-7-5-4단계:
  // 바로주문 금액 표시 공통 행
  Widget _buildDirectOrderAmountRow(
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
              fontSize: emphasized ? 15 : 13,
              fontWeight: emphasized ? FontWeight.bold : FontWeight.w500,
              color: const Color(0xFF244C3A),
            ),
          ),
        ),
        const SizedBox(width: 8),

        // 금액 표시 영역 우측 끝 정렬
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

  // 153-12-7-13-10-2-1단계: 고객 구매 옵션 조회
  Future<void> _loadPurchaseOptions() async {
    if (!mounted) return;

    setState(() {
      _isOptionsLoading = true;
      _optionsErrorMessage = null;
    });

    try {
      final options = await _productOptionService.fetchAvailableOptions(
        widget.banchan.id,
      );

      if (!mounted) return;

      // 현재 상품의 구매 가능한 정상 옵션만 사용
      final availableOptions = options.where((option) {
        return option.id > 0 &&
            option.productId == widget.banchan.id &&
            option.isSaleEnabled &&
            option.regularPrice > 0 &&
            option.netWeight.trim().isNotEmpty;
      }).toList();

      // 153-12-7-13-10-2-4단계:
      // 고객 구매 옵션은 낮은 가격부터 표시
      availableOptions.sort((a, b) {
        final priceCompare = a.regularPrice.compareTo(b.regularPrice);

        if (priceCompare != 0) {
          return priceCompare;
        }

        // 동일 가격이면 기본 옵션 우선 표시
        if (a.isDefault != b.isDefault) {
          return a.isDefault ? -1 : 1;
        }

        // 동일 가격이면 관리자 지정 정렬 순서 유지
        final sortCompare = a.sortOrder.compareTo(b.sortOrder);

        if (sortCompare != 0) {
          return sortCompare;
        }

        return a.id.compareTo(b.id);
      });

      ProductOption? selectedOption;

      // 기존 선택 옵션이 유효하면 유지
      final previousOptionId = _selectedOption?.id;

      for (final option in availableOptions) {
        if (option.id == previousOptionId) {
          selectedOption = option;
          break;
        }
      }

      // 기존 선택이 없으면 기본 옵션 자동 선택
      if (selectedOption == null) {
        for (final option in availableOptions) {
          if (option.isDefault) {
            selectedOption = option;
            break;
          }
        }
      }

      // 기본 옵션이 없는 경우 임의 선택하지 않음
      setState(() {
        _availableOptions = availableOptions;
        _selectedOption = selectedOption;
        _isOptionsLoading = false;

        if (previousOptionId != selectedOption?.id) {
          _selectedQuantity = 1;
        }
      });
    } on ProductOptionException catch (error) {
      if (!mounted) return;

      setState(() {
        _isOptionsLoading = false;
        _optionsErrorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isOptionsLoading = false;
        _optionsErrorMessage =
            '구매 옵션을 불러오지 못했어요.\n'
            '잠시 후 다시 시도해 주세요.';
      });
    }
  }

  // 153-12-7-13-10-2-2단계: 고객 구매 옵션 선택 UI
  Widget _buildPurchaseOptions() {
    final selectedOption = _selectedOption;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBF5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8DF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '구매 옵션 선택',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF244C3A),
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            '원하시는 금액과 내용량을 선택해 주세요.',
            style: TextStyle(fontSize: 13, color: Color(0xFF607568)),
          ),

          const SizedBox(height: 16),

          // 상품 자체가 판매중지 또는 숨김 상태
          if (!widget.banchan.isSaleEnabled || !widget.banchan.isVisible)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '현재 주문할 수 없는 반찬이에요.',
                style: TextStyle(
                  color: Color(0xFF80501F),
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          // 구매 옵션 조회 중
          else if (_isOptionsLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(color: Color(0xFF244C3A)),
              ),
            )
          // 구매 옵션 조회 실패
          else if (_optionsErrorMessage != null) ...[
            Text(
              _optionsErrorMessage!,
              style: const TextStyle(color: Color(0xFF80501F), height: 1.5),
            ),

            const SizedBox(height: 12),

            OutlinedButton.icon(
              onPressed: _loadPurchaseOptions,
              icon: const Icon(Icons.refresh),
              label: const Text('다시 불러오기'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF244C3A),
              ),
            ),
          ]
          // 구매 가능한 옵션 없음
          else if (_availableOptions.isEmpty) ...[
            const Text(
              '현재 구매 가능한 옵션이 없어요.',
              style: TextStyle(color: Color(0xFF80501F)),
            ),

            const SizedBox(height: 12),

            OutlinedButton.icon(
              onPressed: _loadPurchaseOptions,
              icon: const Icon(Icons.refresh),
              label: const Text('다시 불러오기'),
            ),
          ]
          // 구매 가능한 옵션 표시
          else ...[
            ..._availableOptions.map((option) {
              final isSelected = selectedOption?.id == option.id;

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: isSelected ? const Color(0xFFF8F4E9) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isSelected
                          ? const Color(0xFF244C3A)
                          : const Color(0xFFE2E8DF),
                      width: isSelected ? 1.8 : 1,
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _isDirectOrderFlowActive
                        ? null
                        : () {
                            setState(() {
                              _selectedOption = option;
                            });
                          },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            color: isSelected
                                ? const Color(0xFF244C3A)
                                : Colors.grey,
                          ),

                          const SizedBox(width: 12),

                          Expanded(
                            child: Text(
                              '${_formatPrice(option.regularPrice)}원',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF244C3A),
                              ),
                            ),
                          ),

                          const SizedBox(width: 8),

                          Expanded(
                            child: Text(
                              option.netWeight,
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                fontSize: 15,
                                color: Color(0xFF607568),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),

            // 구매 옵션 선택 이후 수량 및 합계 표시
            if (selectedOption != null) ...[
              const SizedBox(height: 8),

              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '구매 수량',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF244C3A),
                      ),
                    ),
                  ),

                  IconButton(
                    onPressed:
                        _selectedQuantity <= 1 || _isDirectOrderFlowActive
                        ? null
                        : () {
                            setState(() {
                              _selectedQuantity--;
                            });
                          },
                    icon: const Icon(Icons.remove_circle_outline),
                    color: const Color(0xFF244C3A),
                  ),

                  SizedBox(
                    width: 36,
                    child: Text(
                      '$_selectedQuantity',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                  IconButton(
                    onPressed:
                        _selectedQuantity >= 99 || _isDirectOrderFlowActive
                        ? null
                        : () {
                            setState(() {
                              _selectedQuantity++;
                            });
                          },
                    icon: const Icon(Icons.add_circle_outline),
                    color: const Color(0xFF244C3A),
                  ),
                ],
              ),

              const Divider(height: 24),

              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '상품 합계',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF244C3A),
                      ),
                    ),
                  ),

                  Expanded(
                    child: Text(
                      '${_formatPrice(selectedOption.regularPrice * _selectedQuantity)}원',
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFF47B08),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();

    _detailImagesFuture = _fetchDetailImages();

    // 고객 구매 옵션 조회
    _loadPurchaseOptions();
  }

  // 148-5-8-2단계: 상품 상세사진 목록 조회
  Future<List<String>> _fetchDetailImages() async {
    try {
      final url = Uri.parse(
        '${ApiConfig.baseUrl}/api/products/${widget.banchan.id}/images',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        return [];
      }

      final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));

      // 153-11-9-11-6-8-2단계: 상세사진 URL 공백 제거 및 유효 경로 검증
      return data
          .map((item) => item['imageUrl']?.toString().trim() ?? '')
          .where((imageUrl) {
            if (imageUrl.isEmpty) return false;

            final uri = Uri.tryParse(imageUrl);

            return uri != null && uri.path.startsWith('/images/products/');
          })
          .toList();
    } catch (e) {
      debugPrint('상세사진 조회 오류: $e');
      return [];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 149-7-44-8-1단계: 상품 상세화면 상단 디자인
      appBar: AppBar(
        title: Text(
          widget.banchan.name,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF244C3A),
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 반찬 대형 이미지

            // 148-3-17-31단계: 상품 상세 대표사진 경로 처리
            Builder(
              builder: (context) {
                final imagePath = widget.banchan.imageUrl.trim();
                final uri = Uri.tryParse(imagePath);

                // images/products 폴더의 사진만 표시
                final isProductImage =
                    uri != null && uri.path.startsWith('/images/products/');

                if (!isProductImage) {
                  return Container(
                    width: double.infinity,
                    height: 300,
                    color: Colors.grey.shade200,
                    child: const Center(
                      child: Icon(
                        Icons.fastfood,
                        color: Colors.orange,
                        size: 80,
                      ),
                    ),
                  );
                }

                // 전체 URL은 그대로 사용, 상대경로는 서버 주소 추가
                // 149-7-39단계: 공통 이미지 URL 처리
                final imageUrl = getImageUrl(imagePath);
                return Image.network(
                  imageUrl,
                  width: double.infinity,
                  height: 300,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    width: double.infinity,
                    height: 300,
                    color: Colors.grey.shade200,
                    child: const Center(
                      child: Icon(
                        Icons.fastfood,
                        color: Colors.orange,
                        size: 80,
                      ),
                    ),
                  ),
                );
              },
            ),

            // 반찬 텍스트 정보들
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F0E7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      widget.banchan.category,
                      style: TextStyle(
                        color: const Color(0xFF244C3A),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.banchan.name,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 상품 대표가격 표시
                  Text(
                    '${_formatPrice(widget.banchan.price)}원'
                    '${_availableOptions.length > 1 ? '~' : ''}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF244C3A),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 153-12-7-13-10-2-2단계: 구매 옵션 선택
                  _buildPurchaseOptions(),

                  const SizedBox(height: 16),
                  const Divider(thickness: 1),
                  const SizedBox(height: 16),

                  // 148-4-4단계: 상품별 상세 설명 표시

                  // 148-4-5단계: 젊은할미 상품 설명 디자인
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8ED),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFF2E5CF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '상품 설명',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1F4D3A),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          widget.banchan.description.trim().isNotEmpty
                              ? widget.banchan.description
                              : '등록된 상품 설명이 없습니다.',
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.7,
                            color: Colors.black87,
                          ),
                        ),
                        // 148-5-8-3단계: 상품 상세사진 세로 표시
                        FutureBuilder<List<String>>(
                          future: _detailImagesFuture,
                          builder: (context, snapshot) {
                            if (!snapshot.hasData || snapshot.data!.isEmpty) {
                              return const SizedBox.shrink();
                            }

                            final images = snapshot.data!;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 24),
                                const Text(
                                  '상품 상세사진',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1F4D3A),
                                  ),
                                ),
                                const SizedBox(height: 14),

                                ...images.map((imagePath) {
                                  final uri = Uri.tryParse(imagePath);

                                  if (uri == null ||
                                      !uri.path.startsWith(
                                        '/images/products/',
                                      )) {
                                    return const SizedBox.shrink();
                                  }

                                  // 153-11-9-11-6-8-3단계: 상세사진 공통 이미지 URL 처리
                                  final imageUrl = getImageUrl(imagePath);

                                  if (imageUrl.isEmpty) {
                                    return const SizedBox.shrink();
                                  }

                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Image.network(
                                      imageUrl,
                                      width: double.infinity,
                                      fit: BoxFit.fitWidth,
                                      errorBuilder:
                                          (context, error, stackTrace) {
                                            return const SizedBox.shrink();
                                          },
                                    ),
                                  );
                                }),
                              ],
                            );
                          },
                        ),

                        // 153-6-3단계: 표시정보가 있는 경우에만 제목 표시
                        if ([
                          widget.banchan.foodType,
                          widget.banchan.netWeight,
                          widget.banchan.originInfo,
                          widget.banchan.ingredients,
                          widget.banchan.shelfLife,
                          widget.banchan.storageMethod,
                          widget.banchan.allergenInfo,
                          widget.banchan.manufacturer,
                        ].any((value) => value.trim().isNotEmpty)) ...[
                          const SizedBox(height: 24),
                          const Text(
                            '상품정보 제공고시',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1F4D3A),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 153-5-3-4단계: 상품 표시정보 데이터 연결
                        ...{
                              '식품유형': widget.banchan.foodType,
                              '내용량': widget.banchan.netWeight,
                              '원산지': widget.banchan.originInfo,
                              '원재료명': widget.banchan.ingredients,
                              '소비기한': widget.banchan.shelfLife,
                              '보관방법': widget.banchan.storageMethod,
                              '알레르기 정보': widget.banchan.allergenInfo,
                              '제조원': widget.banchan.manufacturer,
                            }.entries
                            .where((entry) => entry.value.trim().isNotEmpty)
                            .map(
                              (entry) => Container(
                                decoration: const BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: Color(0xFFE2E8DF),
                                    ),
                                  ),
                                ),
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Container(
                                        width: 105,
                                        padding: const EdgeInsets.all(12),
                                        color: const Color(0xFFF8F4E9),
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          entry.key,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF244C3A),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.all(12),
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            entry.value,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              height: 1.5,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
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
        ),
      ),

      // 💡 하단 고정 버튼 영역

      // 148-5-10-1단계: 갤럭시 하단 시스템 바 가림 방지
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.only(
            left: 16.0,
            right: 16.0,
            top: 12.0,
            bottom: 12.0,
          ),
          // 153-5-2-8단계: 주문 버튼 + 하단 내비게이션 세로 배치
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 장바구니 담기 / 바로 주문하기 버튼 가로 배치
              Row(
                children: [
                  // (1) 장바구니 담기 버튼
                  Expanded(
                    child: OutlinedButton(
                      // 149-7-44-2단계: 장바구니 담기 버튼 디자인
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 54),
                        foregroundColor: const Color(0xFF244C3A),
                        backgroundColor: const Color(0xFFFFFBF5),
                        side: const BorderSide(
                          color: Color(0xFF244C3A),
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      // 153-12-7-13-10-3-6-2-3단계:
                      // 구매 옵션별 장바구니 담기 버튼 연결
                      onPressed:
                          _canAddPurchaseOption &&
                              context.watch<CartProvider>().canModifyCart
                          ? _addSelectedPurchaseOptionToCart
                          : null,
                      // 153-10-1-1단계: 장바구니 버튼 가로 오버플로우 방지
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.shopping_cart_outlined, size: 21),
                            SizedBox(width: 9),
                            Text(
                              '장바구니 담기',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 8),

                  // 153-5-1-3단계: 바로 주문하기 버튼 가로 너비 설정
                  Expanded(
                    child: ElevatedButton(
                      // 149-7-44-3단계: 바로 주문하기 버튼 디자인
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF244C3A),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 54),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed:
                          _canAddPurchaseOption &&
                              context.watch<CartProvider>().canModifyCart
                          ? () async {
                              if (!_canAddPurchaseOption ||
                                  !context.read<CartProvider>().canModifyCart) {
                                return;
                              }

                              final confirmedOption = _selectedOption;

                              if (confirmedOption == null) return;

                              // 고객이 선택한 구매 수량 고정
                              final confirmedQuantity = _selectedQuantity;

                              // 고객이 확인한 전체 상품금액
                              final confirmedProductTotalPrice =
                                  confirmedOption.regularPrice *
                                  confirmedQuantity;

                              // 배송비 계산
                              final confirmedDeliveryFee =
                                  OrderPricing.calculateDeliveryFee(
                                    confirmedProductTotalPrice,
                                  );

                              // 최종 입금금액 계산
                              final confirmedTotalPrice =
                                  confirmedProductTotalPrice +
                                  confirmedDeliveryFee;

                              setState(() {
                                _isDirectOrderFlowActive = true;
                              });

                              try {
                                if (!widget.banchan.isSaleEnabled ||
                                    !widget.banchan.isVisible) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        '현재 판매가 중지된 상품으로 주문할 수 없습니다.',
                                      ),
                                      backgroundColor: Colors.red,
                                    ),
                                  );
                                  return;
                                }

                                // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-2-2단계:
                                // 바로 주문을 시작한 회원번호 확보
                                final orderMemberId =
                                    await AuthService.captureOrderMemberId();

                                // 비동기 회원번호 조회 이후 화면 상태 확인
                                if (!mounted || !context.mounted) {
                                  return;
                                }

                                // 로그인 회원번호 확보 실패 시 주문 진행 차단
                                if (orderMemberId == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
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

                                // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-2-3단계:
                                // 바로 주문 회원과 일치하는 JWT 인증정보 확보
                                final orderToken =
                                    await AuthService.captureOrderToken(
                                      expectedMemberId: orderMemberId,
                                    );

                                // 비동기 인증정보 조회 이후 화면 상태 확인
                                if (!mounted || !context.mounted) {
                                  return;
                                }

                                // JWT 인증정보 확보 실패 시 바로 주문 차단
                                if (orderToken == null ||
                                    orderToken.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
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

                                // 149-7-44-4-3단계: 마지막 주문 배송정보 불러오기
                                final lastDeliveryInfo =
                                    await loadLastDeliveryInfo();

                                if (!mounted || !context.mounted) return;

                                // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-3단계:
                                // 배송정보 조회 이후 회원 및 JWT 인증정보 재확인
                                final currentOrderToken =
                                    await AuthService.captureOrderToken(
                                      expectedMemberId: orderMemberId,
                                    );

                                // 비동기 인증정보 조회 이후 화면 상태 확인
                                if (!mounted || !context.mounted) {
                                  return;
                                }

                                // 배송정보 조회 중 로그인 인증정보 변경 시 주문 차단
                                if (currentOrderToken == null ||
                                    currentOrderToken != orderToken) {
                                  ScaffoldMessenger.of(context).showSnackBar(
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

                                // 149-7-44-4-4단계: 바로 주문하기 배송정보 자동 입력
                                final postalCodeController =
                                    TextEditingController(
                                      text:
                                          lastDeliveryInfo['postalCode'] ?? '',
                                    );

                                final baseAddressController =
                                    TextEditingController(
                                      text:
                                          lastDeliveryInfo['baseAddress'] ?? '',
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
                                recipientNameController = TextEditingController(
                                  text: lastDeliveryInfo['recipientName'] ?? '',
                                );

                                final TextEditingController
                                recipientPhoneController =
                                    TextEditingController(
                                      text:
                                          lastDeliveryInfo['recipientPhone'] ??
                                          '',
                                    );

                                // 149-7-44-9-2단계: 주문 요청사항 입력 컨트롤러
                                final TextEditingController
                                orderRequestController =
                                    TextEditingController();

                                // 153-12-7-13-11-7-5-3단계:
                                // 구매 옵션별 개별 요청사항
                                final itemMemoController =
                                    TextEditingController();

                                // 💡 2. 정보 입력용 다이얼로그 팝업 열기
                                // 배송정보 입력 팝업
                                final rootNavigator = Navigator.of(
                                  context,
                                  rootNavigator: true,
                                );

                                final deliveryRoute = DialogRoute<bool>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (routeContext) => StatefulBuilder(
                                    builder: (dialogContext, setDialogState) => PopScope(
                                      canPop: !_isDirectOrderSubmitting,
                                      child: AlertDialog(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                        // 149-7-44-5-1단계: 바로 주문 배송정보 헤더
                                        title: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 18,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF244C3A),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: const Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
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
                                                        color: Colors.white,
                                                        fontSize: 20,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              SizedBox(height: 8),
                                              Text(
                                                '젊은할미가 정성껏 준비해 보내드릴게요.',
                                                style: TextStyle(
                                                  color: Color(0xFFF1EBDD),
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        content: SingleChildScrollView(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '"${widget.banchan.name}"을(를)\n어디로 보내드릴까유?',
                                              ),
                                              const SizedBox(height: 16),
                                              // 149-7-44-5-2단계: 바로 주문 입금자명 입력창
                                              const Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  '입금자명',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),

                                              TextField(
                                                controller: depositorController,
                                                readOnly:
                                                    _isDirectOrderSubmitting,
                                                decoration: InputDecoration(
                                                  hintText: '입금자명을 입력해 주세요',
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
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                  labelStyle: const TextStyle(
                                                    color: Color(0xFF607568),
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

                                              // 149-7-44-5-3단계: 바로 주문 받으시는 분 이름 입력창
                                              const Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  '받으시는 분 이름',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),

                                              TextField(
                                                controller:
                                                    recipientNameController,
                                                readOnly:
                                                    _isDirectOrderSubmitting,
                                                decoration: InputDecoration(
                                                  hintText:
                                                      '받으시는 분 이름을 입력해 주세요',
                                                  floatingLabelBehavior:
                                                      FloatingLabelBehavior
                                                          .never,
                                                  filled: true,
                                                  fillColor: const Color(
                                                    0xFFFFFBF5,
                                                  ),
                                                  prefixIcon: const Icon(
                                                    Icons.person_outline,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                  labelStyle: const TextStyle(
                                                    color: Color(0xFF607568),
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

                                              // 149-7-44-5-4단계: 바로 주문 연락처 입력창
                                              const Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  '받으시는 분 연락처',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),

                                              TextField(
                                                controller:
                                                    recipientPhoneController,
                                                readOnly:
                                                    _isDirectOrderSubmitting,
                                                keyboardType:
                                                    TextInputType.phone,
                                                decoration: InputDecoration(
                                                  hintText: '휴대폰 번호를 입력해 주세요',
                                                  floatingLabelBehavior:
                                                      FloatingLabelBehavior
                                                          .never,
                                                  filled: true,
                                                  fillColor: const Color(
                                                    0xFFFFFBF5,
                                                  ),
                                                  prefixIcon: const Icon(
                                                    Icons.phone_outlined,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                  labelStyle: const TextStyle(
                                                    color: Color(0xFF607568),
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
                                                    !_isDirectOrderSubmitting,
                                                legacyAddress:
                                                    lastDeliveryInfo['address'],
                                              ),

                                              // 153-12-7-13-11-7-5-4단계:
                                              // 구매 옵션별 개별 요청사항 입력
                                              const SizedBox(height: 16),

                                              const Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  '반찬 개별 요청사항 (선택)',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                ),
                                              ),

                                              const SizedBox(height: 8),

                                              TextField(
                                                controller: itemMemoController,
                                                readOnly:
                                                    _isDirectOrderSubmitting,
                                                minLines: 2,
                                                maxLines: 3,
                                                maxLength: 200,
                                                textInputAction:
                                                    TextInputAction.newline,
                                                decoration: InputDecoration(
                                                  hintText:
                                                      '예: 맵지 않게, 봉투 포장 부탁드려요.',
                                                  hintMaxLines: 2,
                                                  filled: true,
                                                  fillColor: const Color(
                                                    0xFFFFFBF5,
                                                  ),
                                                  contentPadding:
                                                      const EdgeInsets.all(16),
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

                                              // 149-7-44-9-3단계: 주문 요청사항 입력창
                                              const SizedBox(height: 16),

                                              const Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  '전체 주문 요청사항 (선택)',
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF244C3A),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),

                                              TextField(
                                                controller:
                                                    orderRequestController,
                                                readOnly:
                                                    _isDirectOrderSubmitting,
                                                maxLines: 3,
                                                minLines: 2,
                                                maxLength: 200,
                                                textInputAction:
                                                    TextInputAction.newline,
                                                decoration: InputDecoration(
                                                  hintText: '배송이나 주문 관련 요청사항을 입력해 주세요.\n예: 배송 전 연락 부탁드립니다.',
                                                  hintMaxLines: 2,
                                                  filled: true,
                                                  fillColor: const Color(
                                                    0xFFFFFBF5,
                                                  ),
                                                  contentPadding:
                                                      const EdgeInsets.all(16),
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
                                              // 153-12-7-13-11-7-5-4단계:
                                              // 바로주문 구매 옵션 및 최종 입금금액 표시
                                              const SizedBox(height: 20),

                                              Container(
                                                width: double.infinity,
                                                padding: const EdgeInsets.all(
                                                  16,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFFF3F6F0,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color: const Color(
                                                      0xFFDCE6D9,
                                                    ),
                                                  ),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    const Text(
                                                      '주문 상품',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: Color(
                                                          0xFF607568,
                                                        ),
                                                      ),
                                                    ),

                                                    const SizedBox(height: 10),

                                                    Text(
                                                      widget.banchan.name,
                                                      style: const TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: Color(
                                                          0xFF244C3A,
                                                        ),
                                                      ),
                                                    ),

                                                    const SizedBox(height: 8),

                                                    Text(
                                                      '${_formatPrice(confirmedOption.regularPrice)}원'
                                                      ' / ${confirmedOption.netWeight}'
                                                      ' × $confirmedQuantity개',
                                                      style: const TextStyle(
                                                        fontSize: 14,
                                                        color: Color(
                                                          0xFF607568,
                                                        ),
                                                      ),
                                                    ),

                                                    const Divider(height: 24),

                                                    _buildDirectOrderAmountRow(
                                                      '전체 상품금액',
                                                      '${_formatPrice(confirmedProductTotalPrice)}원',
                                                    ),

                                                    const SizedBox(height: 8),

                                                    _buildDirectOrderAmountRow(
                                                      '배송비',
                                                      confirmedDeliveryFee == 0
                                                          ? '무료배송'
                                                          : '${_formatPrice(confirmedDeliveryFee)}원',
                                                    ),

                                                    const SizedBox(height: 10),

                                                    Text(
                                                      confirmedDeliveryFee == 0
                                                          ? '무료배송이 적용되었어요!'
                                                          : '10만원 이상 주문 시 무료배송',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Color(
                                                          0xFF607568,
                                                        ),
                                                      ),
                                                    ),

                                                    const Divider(height: 24),

                                                    _buildDirectOrderAmountRow(
                                                      '최종 입금금액',
                                                      '${_formatPrice(confirmedTotalPrice)}원',
                                                      emphasized: true,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        actions: [
                                          // 149-7-44-5-7단계: 바로 주문 취소 버튼
                                          OutlinedButton(
                                            onPressed: _isDirectOrderSubmitting
                                                ? null
                                                : () {
                                                    Navigator.pop(
                                                      dialogContext,
                                                    );
                                                  },
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFF244C3A,
                                              ),
                                              side: const BorderSide(
                                                color: Color(0xFFB9CDBD),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 13,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            child: const Text(
                                              '취소',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          // 149-7-44-5-8단계: 바로 주문하기 버튼 디자인
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF244C3A,
                                              ),
                                              foregroundColor: Colors.white,
                                              elevation: 0,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 13,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            onPressed: _isDirectOrderSubmitting
                                                ? null
                                                : () async {
                                                    if (_isDirectOrderSubmitting) {
                                                      return;
                                                    }

                                                    // 153-12-7-13-9-6-3-7단계:
                                                    // 이전 주문의 접수 여부가 불명확하면 재주문 차단
                                                    if (_directOrderService
                                                        .isOrderSubmissionUnknown) {
                                                      await _showDirectOrderErrorDialog(
                                                        dialogContext,
                                                        '이전 주문의 접수 여부를 확인하지 못했어요.\n'
                                                        '주문 창을 닫고 주문내역을 먼저 확인해 주세요.',
                                                      );

                                                      return;
                                                    }

                                                    // 필수 배송정보 확인
                                                    if (depositorController.text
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
                                                      await _showDirectOrderErrorDialog(
                                                        dialogContext,
                                                        '입금자명, 받으시는 분, 연락처를 모두 입력해 주세요.',
                                                      );

                                                      return;
                                                    }

                                                    // 주소검색으로 선택한 배송주소 확보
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

                                                    if (!selectedAddress
                                                        .isValid) {
                                                      await _showDirectOrderErrorDialog(
                                                        dialogContext,
                                                        '주소검색을 통해 정확한 배송주소를 선택해 주세요.',
                                                      );

                                                      return;
                                                    }

                                                    // 휴대폰 번호 정규화 및 검증
                                                    final recipientPhone =
                                                        recipientPhoneController
                                                            .text
                                                            .replaceAll(
                                                              RegExp(r'[^0-9]'),
                                                              '',
                                                            );

                                                    if (!RegExp(
                                                      r'^01[016789]\d{7,8}$',
                                                    ).hasMatch(
                                                      recipientPhone,
                                                    )) {
                                                      await _showDirectOrderErrorDialog(
                                                        dialogContext,
                                                        '받으시는 분의 휴대폰 번호를 정확히 입력해 주세요.',
                                                      );

                                                      return;
                                                    }

                                                    // 구매 옵션별 개별 요청사항 길이 검증
                                                    if (itemMemoController.text
                                                            .trim()
                                                            .length >
                                                        200) {
                                                      await _showDirectOrderErrorDialog(
                                                        dialogContext,
                                                        '반찬 개별 요청사항은 200자 이내로 입력해 주세요.',
                                                      );

                                                      return;
                                                    }

                                                    // 전체 주문 요청사항 길이 검증
                                                    if (orderRequestController
                                                            .text
                                                            .trim()
                                                            .length >
                                                        200) {
                                                      await _showDirectOrderErrorDialog(
                                                        dialogContext,
                                                        '전체 주문 요청사항은 200자 이내로 입력해 주세요.',
                                                      );

                                                      return;
                                                    }

                                                    FocusScope.of(dialogContext)
                                                        .unfocus();

                                                    // 실제 주문 처리 시작 및 중복 접수 차단
                                                    setDialogState(() {
                                                      _isDirectOrderSubmitting =
                                                          true;
                                                    });

                                                    try {
                                                      // 현재 상세 화면에서 선택한 상품만 주문합니다.
                                                      // 기존 장바구니에 담긴 상품은 변경하지 않습니다.
                                                      // 149-7-44-9-6단계: 바로 주문 요청사항 연결
                                                      // 153-12-7-13-11-7-5-5단계:
                                                      // 고객이 확인한 구매 옵션 및 주문금액 전달
                                                      final request = OrderRequest(
                                                        deliveryAddress:
                                                            selectedAddress
                                                                .deliveryAddress,
                                                        postalCode:
                                                            selectedAddress
                                                                .postalCode,
                                                        baseAddress:
                                                            selectedAddress
                                                                .baseAddress,
                                                        detailAddress:
                                                            selectedAddress
                                                                .detailAddress,
                                                        depositorName:
                                                            depositorController
                                                                .text
                                                                .trim(),
                                                        recipientName:
                                                            recipientNameController
                                                                .text
                                                                .trim(),
                                                        recipientPhone:
                                                            recipientPhone,
                                                        orderMemo:
                                                            orderRequestController
                                                                .text
                                                                .trim(),

                                                        // 고객이 확인한 주문금액
                                                        expectedProductTotalPrice:
                                                            confirmedProductTotalPrice,
                                                        expectedDeliveryFee:
                                                            confirmedDeliveryFee,
                                                        expectedTotalPrice:
                                                            confirmedTotalPrice,

                                                        // 고객이 선택한 구매 옵션
                                                        items: [
                                                          OrderItemRequest(
                                                            id: widget
                                                                .banchan
                                                                .id,
                                                            optionId:
                                                                confirmedOption
                                                                    .id,
                                                            quantity:
                                                                confirmedQuantity,
                                                            expectedPrice:
                                                                confirmedOption
                                                                    .regularPrice,
                                                            expectedNetWeight:
                                                                confirmedOption
                                                                    .netWeight,
                                                            itemMemo:
                                                                itemMemoController
                                                                    .text
                                                                    .trim(),
                                                          ),
                                                        ],
                                                      );

                                                      // 실제 주문 접수 직전 최신 구매 옵션 검증
                                                      final validationError =
                                                          await _validateDirectOrderProduct(
                                                            request
                                                                .items
                                                                .single,
                                                          );

                                                      if (!mounted ||
                                                          !dialogContext
                                                              .mounted) {
                                                        return;
                                                      }

                                                      if (ModalRoute.of(
                                                            dialogContext,
                                                          )?.isCurrent !=
                                                          true) {
                                                        return;
                                                      }

                                                      if (validationError !=
                                                          null) {
                                                        await _showDirectOrderErrorDialog(
                                                          dialogContext,
                                                          validationError,
                                                        );

                                                        return;
                                                      }
                                                      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-4단계:
                                                      // 실제 바로 주문 요청 직전 회원 및 JWT 재확인
                                                      final finalOrderToken =
                                                          await AuthService.captureOrderToken(
                                                            expectedMemberId:
                                                                orderMemberId,
                                                          );

                                                      // 비동기 인증정보 조회 이후 화면 및 팝업 상태 확인
                                                      if (!mounted ||
                                                          !dialogContext
                                                              .mounted) {
                                                        return;
                                                      }

                                                      if (ModalRoute.of(
                                                            dialogContext,
                                                          )?.isCurrent !=
                                                          true) {
                                                        return;
                                                      }

                                                      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-6단계:
                                                      // 주문 시작 시점과 현재 인증정보가 다르면 주문 차단
                                                      if (finalOrderToken ==
                                                              null ||
                                                          finalOrderToken !=
                                                              orderToken) {
                                                        // 현재 배송정보 입력 팝업만 안전하게 닫기
                                                        if (ModalRoute.of(
                                                              dialogContext,
                                                            )?.isCurrent ==
                                                            true) {
                                                          Navigator.of(
                                                            dialogContext,
                                                          ).pop();
                                                        }

                                                        // 로그인 인증정보 변경 안내
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          const SnackBar(
                                                            content: Text(
                                                              '로그인 정보가 변경되었어요. 다시 주문해 주세요.',
                                                            ),
                                                            backgroundColor:
                                                                Color(
                                                                  0xFF80501F,
                                                                ),
                                                            duration: Duration(
                                                              seconds: 3,
                                                            ),
                                                          ),
                                                        );

                                                        return;
                                                      }

                                                      final orderService =
                                                          _directOrderService;

                                                      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-5단계:
                                                      // 검증된 JWT를 직접 전달하여 바로 주문 요청

                                                      final bool isSuccess =
                                                          await orderService
                                                              .createOrder(
                                                                request,
                                                                orderToken:
                                                                    finalOrderToken,
                                                              );

                                                      // 153-12-7-13-9-6-5-8-3-4-5-2-6-4-4-5-3-4-7-7-1단계:
                                                      // 주문 응답 이후 회원 및 JWT 인증정보 재확인
                                                      final responseOrderToken =
                                                          await AuthService.captureOrderToken(
                                                            expectedMemberId:
                                                                orderMemberId,
                                                          );

                                                      // 비동기 처리 이후 화면 및 팝업 상태 확인
                                                      if (!mounted ||
                                                          !dialogContext
                                                              .mounted) {
                                                        return;
                                                      }

                                                      // 주문 응답 대기 중 로그인 인증정보 변경 여부 확인
                                                      if (responseOrderToken ==
                                                              null ||
                                                          responseOrderToken !=
                                                              orderToken) {
                                                        debugPrint(
                                                          '⚠️ 바로 주문 응답 처리 중단: 로그인 인증정보 변경',
                                                        );

                                                        // 기존 주문 팝업만 안전하게 닫기
                                                        if (ModalRoute.of(
                                                              dialogContext,
                                                            )?.isCurrent ==
                                                            true) {
                                                          Navigator.of(
                                                            dialogContext,
                                                          ).pop();
                                                        }

                                                        return;
                                                      }

                                                      if (isSuccess) {
                                                        try {
                                                          // 실제 주문에 사용한 배송정보 저장
                                                          await saveLastDeliveryInfo(
                                                            orderMemberId:
                                                                orderMemberId,
                                                            depositor: request
                                                                .depositorName,
                                                            recipientName: request
                                                                .recipientName,
                                                            recipientPhone: request
                                                                .recipientPhone,
                                                            address: request
                                                                .deliveryAddress,
                                                            postalCode: request
                                                                .postalCode,
                                                            baseAddress: request
                                                                .baseAddress,
                                                            detailAddress: request
                                                                .detailAddress,
                                                          );
                                                        } catch (e) {
                                                          debugPrint(
                                                            '바로 주문 배송정보 저장 실패: $e',
                                                          );
                                                        }

                                                        if (!mounted ||
                                                            !dialogContext
                                                                .mounted) {
                                                          return;
                                                        }

                                                        if (ModalRoute.of(
                                                              dialogContext,
                                                            )?.isCurrent !=
                                                            true) {
                                                          return;
                                                        }

                                                        // 주문 성공 결과를 전달하며 배송정보 팝업 닫기
                                                        Navigator.of(
                                                          dialogContext,
                                                        ).pop(true);
                                                      } else {
                                                        await _showDirectOrderErrorDialog(
                                                          dialogContext,
                                                          orderService
                                                                  .lastOrderError ??
                                                              '주문 처리 중 문제가 발생했습니다.',
                                                        );
                                                      }
                                                    } finally {
                                                      if (mounted &&
                                                          dialogContext
                                                              .mounted &&
                                                          ModalRoute.of(
                                                                dialogContext,
                                                              )?.isCurrent ==
                                                              true) {
                                                        setDialogState(() {
                                                          _isDirectOrderSubmitting =
                                                              false;
                                                        });
                                                      } else {
                                                        _isDirectOrderSubmitting =
                                                            false;
                                                      }
                                                    }
                                                  },
                                            child: Text(
                                              _isDirectOrderSubmitting
                                                  ? '주문 접수 중...'
                                                  : '주문 접수하기',
                                              style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );

                                // 배송정보 팝업 실행 및 종료 대기
                                bool? orderSucceeded;

                                try {
                                  orderSucceeded = await rootNavigator.push(
                                    deliveryRoute,
                                  );
                                  await deliveryRoute.completed;
                                } finally {
                                  // 배송정보 입력 컨트롤러 안전하게 해제
                                  postalCodeController.dispose();
                                  baseAddressController.dispose();
                                  detailAddressController.dispose();

                                  depositorController.dispose();
                                  recipientNameController.dispose();
                                  recipientPhoneController.dispose();
                                  orderRequestController.dispose();
                                  itemMemoController.dispose();

                                  debugPrint('✅ 바로주문 입력 컨트롤러 8개 해제 완료');
                                }

                                // 실제 주문 성공 시에만 완료 안내 표시
                                if (orderSucceeded == true && mounted) {
                                  await _showDirectOrderSuccessDialog();
                                } else if (mounted) {
                                  // 주문 취소 또는 실패 후 최신 구매 옵션 갱신
                                  await _loadPurchaseOptions();
                                }
                              } finally {
                                if (mounted) {
                                  setState(() {
                                    _isDirectOrderFlowActive = false;
                                  });
                                } else {
                                  _isDirectOrderFlowActive = false;
                                }
                              }
                            }
                          : null,
                      // 153-10-1-2단계: 바로 주문하기 버튼 가로 오버플로우 방지
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.shopping_bag_outlined, size: 21),
                            SizedBox(width: 9),
                            Text(
                              '바로 주문하기',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(width: 9),
                            Icon(Icons.arrow_forward_rounded, size: 19),
                          ],
                        ),
                      ),
                    ),
                  ),
                ], // 가로 버튼 Row 종료
              ),

              const SizedBox(height: 8),

              // 153-5-2-7단계: 상품 상세화면 하단 내비게이션
              BottomNavigationBar(
                currentIndex: 0,
                type: BottomNavigationBarType.fixed,
                selectedItemColor: const Color(0xFFF47B08),
                unselectedItemColor: Colors.grey,
                backgroundColor: Colors.white,
                elevation: 0,
                onTap: (index) {
                  widget.onNavigateToTab?.call(index);
                },
                items: const [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.home_outlined),
                    activeIcon: Icon(Icons.home),
                    label: '홈',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.grid_view_outlined),
                    activeIcon: Icon(Icons.grid_view),
                    label: '카테고리',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.shopping_cart_outlined),
                    activeIcon: Icon(Icons.shopping_cart),
                    label: '장바구니',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.receipt_long_outlined),
                    activeIcon: Icon(Icons.receipt_long),
                    label: '주문내역',
                  ),
                ],
              ),
            ], // 전체 Column 종료
          ),
        ),
      ),
    );
  }
}

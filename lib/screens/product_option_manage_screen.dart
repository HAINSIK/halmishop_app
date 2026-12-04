import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// 153-12-5-3-1단계: 판매 옵션 모델 및 서비스 연결
import '../models/product_option_model.dart';
import '../services/product_option_service.dart';

// 153-12-5-2-1단계: 관리자 판매 옵션 관리 화면
class ProductOptionManageScreen extends StatefulWidget {
  final int productId;
  final String productName;

  const ProductOptionManageScreen({
    super.key,
    required this.productId,
    required this.productName,
  });

  @override
  State<ProductOptionManageScreen> createState() =>
      _ProductOptionManageScreenState();
}

class _ProductOptionManageScreenState extends State<ProductOptionManageScreen> {
  // 153-12-5-3-1단계: 판매 옵션 API 서비스
  final ProductOptionService _productOptionService = ProductOptionService();

  // 전체 판매 옵션 목록
  List<ProductOption> _options = [];

  // 판매 옵션 조회 중 여부
  bool _isLoading = true;

  // 판매 옵션 조회 오류 메시지
  String? _errorMessage;

  // 153-12-5-3-3단계: 화면 진입 시 판매 옵션 자동 조회
  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  // 153-12-5-3-2단계: 관리자 전체 판매 옵션 조회
  Future<void> _loadOptions() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final options = await _productOptionService.fetchAllOptions(
        widget.productId,
      );

      if (!mounted) return;

      setState(() {
        _options = options;
        _isLoading = false;
        _errorMessage = null;
      });
    } on ProductOptionException catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = '판매 옵션을 불러오는 중 오류가 발생했습니다.';
      });
    }
  }

  // 153-12-5-6-1단계: 서버에서 지정한 기본 옵션 확인
  ProductOption? _getDefaultOption() {
    final defaultOptions = _options
        .where((option) => option.isDefault && option.isSaleEnabled)
        .toList();

    if (defaultOptions.length != 1) {
      return null;
    }

    return defaultOptions.single;
  }

  // 153-12-5-5-1단계: 판매가격 천 단위 쉼표 표시
  String _formatPrice(int price) {
    return price.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
  }

  // 153-12-5-6-1단계: 상품 대표정보 요약 카드
  Widget _buildProductSummary() {
    final defaultOption = _getDefaultOption();

    // 기본 옵션 정보가 정상적이지 않은 경우
    if (defaultOption == null) {
      return Card(
        color: Colors.orange.shade50,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 16),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            '기본 판매 옵션 정보를 확인할 수 없습니다.\n'
            '상품의 판매 옵션 상태를 확인해주세요.',
            style: TextStyle(fontSize: 14, color: Colors.deepOrange),
          ),
        ),
      );
    }

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF1F4D3A)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.assignment_outlined,
                  color: Color(0xFF1F4D3A),
                  size: 22,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '상품 대표정보',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1F4D3A),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // 대표가격 및 대표 내용량
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '대표 판매가격',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_formatPrice(defaultOption.regularPrice)}원',
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1F4D3A),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '대표 내용량',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        defaultOption.netWeight,
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1F4D3A),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 4),

            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 18, color: Colors.grey),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '판매 가능한 옵션 중 최저가격으로 자동 설정됩니다.',
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // 153-12-6-7-5~7단계: 판매 옵션 수정 및 목록 자동 갱신
  Future<void> _showEditOptionDialog(ProductOption option) async {
    final formKey = GlobalKey<FormState>();

    String regularPriceInput = option.regularPrice.toString();
    String netWeightInput = option.netWeight;

    // 중복 요청 방지 및 서버 오류 관리
    bool isSubmitting = false;
    bool requiresRefresh = false;
    String? submitError;
    String? noticeMessage;

    final bool? updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return PopScope(
              canPop: !isSubmitting,
              child: AlertDialog(
                backgroundColor: const Color(0xFFFFFAF2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                title: const Text(
                  '판매 옵션 수정',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1F4D3A),
                  ),
                ),
                content: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 상품명
                        Text(
                          widget.productName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1F4D3A),
                          ),
                        ),

                        const SizedBox(height: 12),

                        // 기존 기본 옵션 및 판매 상태 표시
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (option.isDefault)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8F2EC),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Text(
                                  '기본 옵션',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1F4D3A),
                                  ),
                                ),
                              ),

                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  option.isSaleEnabled
                                      ? Icons.check_circle_outline
                                      : Icons.pause_circle_outline,
                                  size: 18,
                                  color: option.isSaleEnabled
                                      ? const Color(0xFF1F4D3A)
                                      : Colors.grey,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  option.isSaleEnabled ? '판매 가능' : '판매 중지',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: option.isSaleEnabled
                                        ? const Color(0xFF1F4D3A)
                                        : Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),

                        const SizedBox(height: 20),

                        // 기존 정상 판매가격 표시 및 수정 입력
                        TextFormField(
                          enabled: !isSubmitting && !requiresRefresh,
                          initialValue: option.regularPrice.toString(),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (value) {
                            regularPriceInput = value;

                            if (noticeMessage != null || submitError != null) {
                              setDialogState(() {
                                noticeMessage = null;
                                submitError = null;
                              });
                            }
                          },
                          validator: (value) {
                            final input = value?.trim() ?? '';

                            if (input.isEmpty) {
                              return '판매가격을 입력해주세요.';
                            }

                            final price = int.tryParse(input);

                            if (price == null || price < 1) {
                              return '판매가격은 1원 이상이어야 합니다.';
                            }

                            if (price > 2147483647) {
                              return '입력 가능한 판매가격을 초과했습니다.';
                            }

                            return null;
                          },
                          decoration: InputDecoration(
                            labelText: '정상 판매가격',
                            hintText: '예: 10000',
                            suffixText: '원',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // 기존 내용량 표시 및 수정 입력
                        TextFormField(
                          enabled: !isSubmitting && !requiresRefresh,
                          initialValue: option.netWeight,
                          keyboardType: TextInputType.text,
                          onChanged: (value) {
                            netWeightInput = value;

                            if (noticeMessage != null || submitError != null) {
                              setDialogState(() {
                                noticeMessage = null;
                                submitError = null;
                              });
                            }
                          },
                          validator: (value) {
                            final input = value?.trim() ?? '';

                            if (input.isEmpty) {
                              return '내용량을 입력해주세요.';
                            }

                            if (input.length > 100) {
                              return '내용량은 100자 이내로 입력해주세요.';
                            }

                            return null;
                          },
                          decoration: InputDecoration(
                            labelText: '내용량',
                            hintText: '예: 800g',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // 기본 옵션 자동 지정 정책 안내
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F1EB),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 20,
                                color: Color(0xFF1F4D3A),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '기본 판매 옵션은 판매 가능한 옵션 중 '
                                  '최저 정상 판매가격을 기준으로 '
                                  '자동 설정됩니다.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF1F4D3A),
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 변경사항 없는 경우 안내
                        if (noticeMessage != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade50,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              noticeMessage!,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.orange.shade900,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],

                        // 서버 오류 메시지 표시
                        if (submitError != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              submitError!,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.red.shade800,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  // 수정 처리 중에는 취소 차단
                  TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            Navigator.pop(dialogContext, false);
                          },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF1F4D3A),
                    ),
                    child: Text(requiresRefresh ? '목록 확인' : '취소'),
                  ),

                  // 판매 옵션 수정 API 연결
                  ElevatedButton(
                    onPressed: isSubmitting || requiresRefresh
                        ? null
                        : () async {
                            // 중복 요청 방지
                            if (isSubmitting || requiresRefresh) {
                              return;
                            }

                            setDialogState(() {
                              noticeMessage = null;
                              submitError = null;
                            });

                            // 입력값 유효성 검증
                            if (formKey.currentState?.validate() != true) {
                              return;
                            }

                            final regularPrice = int.parse(
                              regularPriceInput.trim(),
                            );

                            final netWeight = netWeightInput.trim();

                            // 키보드 닫기
                            FocusScope.of(context).unfocus();

                            // 기존 판매 옵션과 변경사항 비교
                            if (regularPrice == option.regularPrice &&
                                netWeight == option.netWeight.trim()) {
                              setDialogState(() {
                                noticeMessage = '변경된 내용이 없습니다.';
                              });

                              return;
                            }

                            // 수정 처리 시작
                            setDialogState(() {
                              isSubmitting = true;
                              noticeMessage = null;
                              submitError = null;
                            });

                            try {
                              // 기존 판매 옵션 수정 API 호출
                              await _productOptionService.updateOption(
                                productId: widget.productId,
                                optionId: option.id,
                                regularPrice: regularPrice,
                                netWeight: netWeight,
                                isDefault: option.isDefault,
                                isSaleEnabled: option.isSaleEnabled,
                                sortOrder: option.sortOrder,
                              );

                              if (!mounted || !dialogContext.mounted) {
                                return;
                              }

                              // 수정 성공
                              Navigator.pop(dialogContext, true);
                            } on ProductOptionException catch (e) {
                              if (!mounted || !dialogContext.mounted) {
                                return;
                              }

                              final statusCode = e.statusCode;

                              // 수정 성공 여부가 불확실한 응답 보호
                              final uncertainResult =
                                  statusCode == null ||
                                  statusCode >= 500 ||
                                  (statusCode >= 200 && statusCode < 300);

                              // 서버 정보 변경 가능성이 있는 경우
                              // 최신 판매 옵션 목록 확인
                              final needsRefresh =
                                  uncertainResult ||
                                  statusCode == 400 ||
                                  statusCode == 404 ||
                                  statusCode == 409;

                              setDialogState(() {
                                isSubmitting = false;
                                requiresRefresh = needsRefresh;

                                submitError = needsRefresh
                                    ? '${e.message}\n'
                                          '안전한 수정을 위해 '
                                          '판매 옵션 목록을 먼저 확인해주세요.'
                                    : e.message;
                              });
                            } catch (_) {
                              if (!mounted || !dialogContext.mounted) {
                                return;
                              }

                              setDialogState(() {
                                isSubmitting = false;
                                requiresRefresh = true;
                                submitError =
                                    '판매 옵션 수정 결과를 확인할 수 없습니다.\n'
                                    '판매 옵션 목록을 먼저 확인해주세요.';
                              });
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1F4D3A),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),

                    // 수정 중 진행 상태 안내
                    child: isSubmitting
                        ? const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF1F4D3A),
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                '수정 중...',
                                style: TextStyle(
                                  color: Color(0xFF1F4D3A),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : const Text('수정 저장'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted) return;

    // 수정 성공 후 서버 기준 최신 판매 옵션 목록 조회
    if (updated == true) {
      await _loadOptions();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _errorMessage == null
                ? '판매 옵션이 수정되었습니다.'
                : '판매 옵션은 수정되었으나 목록을 불러오지 못했습니다.',
          ),
          backgroundColor: _errorMessage == null
              ? const Color(0xFF1F4D3A)
              : Colors.orange.shade800,
        ),
      );
    } else if (requiresRefresh) {
      // 수정 결과가 불확실하거나 서버 정보가 변경된 경우
      // 최신 판매 옵션 목록 재조회
      await _loadOptions();
    }
  }

  // 153-12-7-5-2단계: 판매 상태 변경 API 및 중복 요청 보호
  Future<void> _showSaleStatusDialog(ProductOption option) async {
    final bool isStopping = option.isSaleEnabled;

    final String actionText = isStopping ? '판매 중지' : '판매 재개';

    final Color actionColor = isStopping
        ? const Color(0xFFC62828)
        : const Color(0xFF1F4D3A);

    // 현재 판매 가능한 옵션 개수 확인
    final int availableOptionCount = _options
        .where((item) => item.isSaleEnabled)
        .length;

    // 마지막 판매 가능 옵션 중지 방지
    final bool isLastAvailableOption = isStopping && availableOptionCount <= 1;

    // 중복 요청 방지 및 서버 오류 관리
    bool isSubmitting = false;
    bool requiresRefresh = false;
    String? submitError;

    // 상황별 안내 문구
    final String guideMessage;

    if (isLastAvailableOption) {
      guideMessage =
          '마지막 판매 가능 옵션은 판매 중지할 수 없습니다.\n'
          '상품 전체 판매 중지 기능을 이용해주세요.';
    } else if (isStopping && option.isDefault) {
      guideMessage =
          '기본 옵션을 판매 중지하면 판매 가능한 옵션 중 '
          '최저 정상 판매가격을 기준으로 기본 옵션과 '
          '상품 대표정보가 자동 변경됩니다.';
    } else if (isStopping) {
      guideMessage =
          '판매 중지된 옵션은 고객용 판매 옵션 목록에서 '
          '제외됩니다. 이후 언제든지 판매를 재개할 수 있습니다.';
    } else {
      guideMessage =
          '판매 재개 후 최저 정상 판매가격에 따라 '
          '기본 옵션과 상품 대표정보가 자동 변경될 수 있습니다.';
    }

    final bool? updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return PopScope(
              canPop: !isSubmitting,
              child: AlertDialog(
                backgroundColor: const Color(0xFFFFFAF2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                title: Text(
                  isLastAvailableOption
                      ? '판매 중지 불가'
                      : isStopping
                      ? '판매 옵션 중지'
                      : '판매 옵션 재개',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: actionColor,
                  ),
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 상품명
                      Text(
                        widget.productName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1F4D3A),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // 선택한 판매 옵션 정보
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_formatPrice(option.regularPrice)}원',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: option.isSaleEnabled
                                    ? const Color(0xFF1F4D3A)
                                    : Colors.grey,
                              ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              '내용량 ${option.netWeight}',
                              style: const TextStyle(
                                fontSize: 15,
                                color: Colors.black54,
                              ),
                            ),

                            if (option.isDefault) ...[
                              const SizedBox(height: 8),

                              const Text(
                                '기본 옵션',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1F4D3A),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      if (!isLastAvailableOption)
                        Text(
                          '해당 판매 옵션의 판매를 '
                          '${isStopping ? '중지' : '재개'}하시겠습니까?',
                          style: const TextStyle(fontSize: 15, height: 1.5),
                        ),

                      if (!isLastAvailableOption) const SizedBox(height: 16),

                      // 판매 상태 변경 안내
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isLastAvailableOption
                              ? Colors.red.shade50
                              : isStopping && option.isDefault
                              ? const Color(0xFFFFF0D9)
                              : const Color(0xFFE8F1EB),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              isLastAvailableOption
                                  ? Icons.warning_amber_rounded
                                  : Icons.info_outline,
                              size: 20,
                              color: isLastAvailableOption
                                  ? Colors.red.shade800
                                  : isStopping && option.isDefault
                                  ? Colors.orange.shade900
                                  : const Color(0xFF1F4D3A),
                            ),

                            const SizedBox(width: 8),

                            Expanded(
                              child: Text(
                                guideMessage,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: isLastAvailableOption
                                      ? Colors.red.shade800
                                      : isStopping && option.isDefault
                                      ? Colors.orange.shade900
                                      : const Color(0xFF1F4D3A),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 서버 오류 메시지 표시
                      if (submitError != null) ...[
                        const SizedBox(height: 16),

                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            submitError!,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.red.shade800,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  // 판매 상태 변경 처리 중 취소 차단
                  TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            Navigator.pop(dialogContext, false);
                          },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF1F4D3A),
                    ),
                    child: Text(
                      isLastAvailableOption
                          ? '확인'
                          : requiresRefresh
                          ? '목록 확인'
                          : '취소',
                    ),
                  ),

                  // 마지막 판매 가능 옵션은 변경 버튼 표시 안 함
                  if (!isLastAvailableOption)
                    ElevatedButton(
                      onPressed: isSubmitting || requiresRefresh
                          ? null
                          : () async {
                              // 중복 요청 및 마지막 옵션 보호
                              if (isSubmitting ||
                                  requiresRefresh ||
                                  isLastAvailableOption) {
                                return;
                              }

                              // 판매 상태 변경 처리 시작
                              setDialogState(() {
                                isSubmitting = true;
                                submitError = null;
                              });

                              try {
                                // 실제 판매 상태 변경 API 호출
                                await _productOptionService
                                    .updateOptionSaleStatus(
                                      productId: widget.productId,
                                      optionId: option.id,
                                      isSaleEnabled: !isStopping,
                                    );

                                if (!mounted || !dialogContext.mounted) {
                                  return;
                                }

                                // 판매 상태 변경 성공
                                Navigator.pop(dialogContext, true);
                              } on ProductOptionException catch (e) {
                                if (!mounted || !dialogContext.mounted) {
                                  return;
                                }

                                // 서버 오류 발생 시 최신 목록 확인
                                setDialogState(() {
                                  isSubmitting = false;
                                  requiresRefresh = true;

                                  submitError =
                                      '${e.message}\n'
                                      '안전한 판매 상태 변경을 위해 '
                                      '판매 옵션 목록을 먼저 확인해주세요.';
                                });
                              } catch (_) {
                                if (!mounted || !dialogContext.mounted) {
                                  return;
                                }

                                setDialogState(() {
                                  isSubmitting = false;
                                  requiresRefresh = true;

                                  submitError =
                                      '판매 상태 변경 결과를 '
                                      '확인할 수 없습니다.\n'
                                      '판매 옵션 목록을 먼저 확인해주세요.';
                                });
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: actionColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),

                      // 판매 상태 변경 중 진행 상태 안내
                      child: isSubmitting
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: actionColor,
                                  ),
                                ),

                                const SizedBox(width: 8),

                                Text(
                                  '$actionText 중...',
                                  style: TextStyle(
                                    color: actionColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            )
                          : Text(actionText),
                    ),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted) return;

    // 판매 상태 변경 성공 후 최신 판매 옵션 목록 조회
    if (updated == true) {
      await _loadOptions();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _errorMessage == null
                ? '판매 옵션이 ${isStopping ? '중지' : '재개'}되었습니다.'
                : '판매 상태는 변경되었으나 '
                      '목록을 불러오지 못했습니다.',
          ),
          backgroundColor: _errorMessage == null
              ? const Color(0xFF1F4D3A)
              : Colors.orange.shade800,
        ),
      );
    } else if (requiresRefresh) {
      // 오류 발생 또는 변경 결과가 불확실한 경우
      // 최신 판매 옵션 목록 재조회
      await _loadOptions();
    }
  }

  // 153-12-7-12-6-1단계: 판매 옵션 삭제 및 데이터 보호
  Future<void> _showDeleteOptionDialog(ProductOption option) async {
    const Color actionColor = Color(0xFFC62828);

    // 현재 판매 가능한 옵션 개수 확인
    final int availableOptionCount = _options
        .where((item) => item.isSaleEnabled)
        .length;

    // 마지막 판매 가능 옵션 삭제 방지
    final bool isLastAvailableOption =
        option.isSaleEnabled && availableOptionCount <= 1;

    // 중복 요청 방지 및 서버 오류 관리
    bool isSubmitting = false;
    bool requiresRefresh = false;
    String? submitError;

    // 상황별 안내 문구
    final String guideMessage;

    if (isLastAvailableOption) {
      guideMessage =
          '마지막 판매 가능 옵션은 삭제할 수 없습니다.\n'
          '상품 전체 판매 중지 기능을 이용해주세요.';
    } else if (option.isDefault) {
      guideMessage =
          '기본 옵션을 삭제하면 남은 판매 가능 옵션 중 '
          '최저 정상 판매가격을 기준으로 기본 옵션과 '
          '상품 대표정보가 자동 변경됩니다.';
    } else {
      guideMessage =
          '해당 판매 옵션이 상품의 판매 옵션 목록에서 '
          '영구적으로 삭제됩니다.';
    }

    final bool? deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return PopScope(
              canPop: !isSubmitting,
              child: AlertDialog(
                backgroundColor: const Color(0xFFFFFAF2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                title: Text(
                  isLastAvailableOption ? '판매 옵션 삭제 불가' : '판매 옵션 삭제',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: actionColor,
                  ),
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 상품명
                      Text(
                        widget.productName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1F4D3A),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // 삭제 대상 판매 옵션 정보
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_formatPrice(option.regularPrice)}원',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1F4D3A),
                              ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              '내용량 ${option.netWeight}',
                              style: const TextStyle(
                                fontSize: 15,
                                color: Colors.black54,
                              ),
                            ),

                            const SizedBox(height: 8),

                            Text(
                              option.isSaleEnabled ? '판매 가능' : '판매 중지',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: option.isSaleEnabled
                                    ? const Color(0xFF1F4D3A)
                                    : Colors.grey,
                              ),
                            ),

                            if (option.isDefault) ...[
                              const SizedBox(height: 8),
                              const Text(
                                '기본 옵션',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1F4D3A),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      if (!isLastAvailableOption) ...[
                        const Text(
                          '해당 판매 옵션을 삭제하시겠습니까?',
                          style: TextStyle(fontSize: 15, height: 1.5),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // 삭제 관련 안내
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isLastAvailableOption
                              ? Colors.red.shade50
                              : const Color(0xFFFFF0D9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 20,
                              color: isLastAvailableOption
                                  ? Colors.red.shade800
                                  : Colors.orange.shade900,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                guideMessage,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: isLastAvailableOption
                                      ? Colors.red.shade800
                                      : Colors.orange.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (!isLastAvailableOption) ...[
                        const SizedBox(height: 12),
                        const Text(
                          '삭제한 판매 옵션은 복구할 수 없습니다.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: actionColor,
                          ),
                        ),
                      ],

                      // 서버 오류 메시지 표시
                      if (submitError != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            submitError!,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.red.shade800,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  // 삭제 처리 중 취소 차단
                  TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            Navigator.pop(dialogContext, false);
                          },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF1F4D3A),
                    ),
                    child: Text(
                      isLastAvailableOption
                          ? '확인'
                          : requiresRefresh
                          ? '목록 확인'
                          : '취소',
                    ),
                  ),

                  // 마지막 판매 가능 옵션은 삭제 버튼 표시 안 함
                  if (!isLastAvailableOption)
                    ElevatedButton(
                      onPressed: isSubmitting || requiresRefresh
                          ? null
                          : () async {
                              // 중복 요청 및 마지막 옵션 보호
                              if (isSubmitting ||
                                  requiresRefresh ||
                                  isLastAvailableOption) {
                                return;
                              }

                              // 삭제 처리 시작
                              setDialogState(() {
                                isSubmitting = true;
                                submitError = null;
                              });

                              try {
                                // 실제 판매 옵션 삭제 API 호출
                                await _productOptionService.deleteOption(
                                  productId: widget.productId,
                                  optionId: option.id,
                                );

                                if (!mounted || !dialogContext.mounted) {
                                  return;
                                }

                                // 삭제 성공
                                Navigator.pop(dialogContext, true);
                              } on ProductOptionException catch (e) {
                                if (!mounted || !dialogContext.mounted) {
                                  return;
                                }

                                // 오류 발생 시 재삭제 방지
                                setDialogState(() {
                                  isSubmitting = false;
                                  requiresRefresh = true;

                                  submitError =
                                      '${e.message}\n'
                                      '안전한 삭제를 위해 '
                                      '판매 옵션 목록을 먼저 확인해주세요.';
                                });
                              } catch (_) {
                                if (!mounted || !dialogContext.mounted) {
                                  return;
                                }

                                setDialogState(() {
                                  isSubmitting = false;
                                  requiresRefresh = true;

                                  submitError =
                                      '판매 옵션 삭제 결과를 '
                                      '확인할 수 없습니다.\n'
                                      '판매 옵션 목록을 먼저 확인해주세요.';
                                });
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: actionColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: isSubmitting
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: actionColor,
                                  ),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  '삭제 중...',
                                  style: TextStyle(
                                    color: actionColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            )
                          : const Text('삭제하기'),
                    ),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted) return;

    // 삭제 성공 후 서버 기준 최신 판매 옵션 목록 조회
    if (deleted == true) {
      await _loadOptions();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _errorMessage == null
                ? '판매 옵션이 삭제되었습니다.'
                : '판매 옵션은 삭제되었으나 '
                      '목록을 불러오지 못했습니다.',
          ),
          backgroundColor: _errorMessage == null
              ? const Color(0xFF1F4D3A)
              : Colors.orange.shade800,
        ),
      );
    } else if (requiresRefresh) {
      // 삭제 결과가 불확실한 경우 최신 목록 재조회
      await _loadOptions();

      if (!mounted) return;

      // 최신 목록에서 삭제 대상 옵션 존재 여부 확인
      if (_errorMessage == null) {
        final bool optionStillExists = _options.any(
          (item) => item.id == option.id,
        );

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              optionStillExists
                  ? '판매 옵션이 목록에 남아 있습니다.'
                  : '판매 옵션이 삭제된 상태임을 확인했습니다.',
            ),
            backgroundColor: optionStillExists
                ? Colors.orange.shade800
                : const Color(0xFF1F4D3A),
          ),
        );
      }
    }
  }

  // 153-12-5-5-1단계: 판매 옵션 카드 디자인
  Widget _buildOptionCard(ProductOption option) {
    final statusColor = option.isSaleEnabled
        ? const Color(0xFF1F4D3A)
        : Colors.grey;

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: option.isDefault
              ? const Color(0xFF1F4D3A)
              : Colors.grey.shade300,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 판매가격 및 기본 옵션 표시
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${_formatPrice(option.regularPrice)}원',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),

                if (option.isDefault)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F2EC),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      '기본 옵션',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1F4D3A),
                      ),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 12),

            // 내용량 및 판매 상태 표시
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '내용량 ${option.netWeight}',
                  style: const TextStyle(fontSize: 15, color: Colors.black54),
                ),

                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      option.isSaleEnabled
                          ? Icons.check_circle_outline
                          : Icons.pause_circle_outline,
                      size: 18,
                      color: statusColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      option.isSaleEnabled ? '판매 가능' : '판매 중지',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // 153-12-7-3-1단계: 판매 옵션 수정 및 판매 상태 변경 버튼
            const SizedBox(height: 12),

            const Divider(height: 1),

            const SizedBox(height: 8),

            Align(
              alignment: Alignment.centerRight,
              // 153-12-7-12-7-9-1단계: 판매 옵션 관리 버튼 한 줄 배치
              child: Row(
                children: [
                  // 판매 옵션 수정 버튼
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        _showEditOptionDialog(option);
                      },
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('옵션 수정'),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1F4D3A),
                        side: const BorderSide(color: Color(0xFF1F4D3A)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        minimumSize: const Size(0, 44),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 6),

                  // 판매 옵션 판매 중지 및 재개 버튼
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        _showSaleStatusDialog(option);
                      },
                      icon: Icon(
                        option.isSaleEnabled
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline,
                        size: 16,
                      ),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(option.isSaleEnabled ? '판매 중지' : '판매 재개'),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: option.isSaleEnabled
                            ? const Color(0xFFC62828)
                            : const Color(0xFF1F4D3A),
                        side: BorderSide(
                          color: option.isSaleEnabled
                              ? const Color(0xFFC62828)
                              : const Color(0xFF1F4D3A),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        minimumSize: const Size(0, 44),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 6),

                  // 개별 판매 옵션 삭제 버튼
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        _showDeleteOptionDialog(option);
                      },
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('삭제'),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFC62828),
                        side: const BorderSide(color: Color(0xFFC62828)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        minimumSize: const Size(0, 44),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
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
    );
  }

  // 153-12-5-4-1단계: 조회 상태별 화면 구성
  Widget _buildOptionContent() {
    // 1. 판매 옵션 조회 중
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF1F4D3A)),
            SizedBox(height: 16),
            Text('판매 옵션을 불러오는 중...', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    // 2. 판매 옵션 조회 실패
    if (_errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.black87),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadOptions,
                icon: const Icon(Icons.refresh),
                label: const Text('다시 시도'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1F4D3A),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 3. 등록된 판매 옵션이 없는 경우
    if (_options.isEmpty) {
      return const Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inventory_2_outlined, size: 48, color: Colors.grey),
              SizedBox(height: 16),
              Text(
                '등록된 판매 옵션이 없습니다.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                '기존 상품의 기본 판매 옵션 생성 여부를 확인해주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    // 4. 판매 옵션 정상 조회
    final enabledCount = _options
        .where((option) => option.isSaleEnabled)
        .length;

    return ListView.builder(
      itemCount: _options.length + 1,
      itemBuilder: (context, index) {
        // 첫 번째 영역: 상품 대표정보 및 옵션 개수
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildProductSummary(),

              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '판매 옵션 (${_options.length}개)',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '판매 가능 $enabledCount개',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF1F4D3A),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),
            ],
          );
        }

        // 두 번째 영역부터 실제 판매 옵션 표시
        final option = _options[index - 1];

        return _buildOptionCard(option);
      },
    );
  }

  // 153-12-6-4-4~6단계: 판매 옵션 추가 및 목록 자동 갱신
  Future<void> _showAddOptionDialog() async {
    final formKey = GlobalKey<FormState>();

    String regularPriceInput = '';
    String netWeightInput = '';

    // 중복 요청 방지 및 서버 오류 관리
    bool isSubmitting = false;
    bool requiresRefresh = false;
    String? submitError;

    final bool? created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return PopScope(
              canPop: !isSubmitting,
              child: AlertDialog(
                backgroundColor: const Color(0xFFFFFAF2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                title: const Text(
                  '판매 옵션 추가',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1F4D3A),
                  ),
                ),
                content: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.productName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1F4D3A),
                          ),
                        ),

                        const SizedBox(height: 20),

                        // 정상 판매가격 입력
                        TextFormField(
                          enabled: !isSubmitting && !requiresRefresh,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (value) {
                            regularPriceInput = value;
                          },
                          validator: (value) {
                            final input = value?.trim() ?? '';

                            if (input.isEmpty) {
                              return '판매가격을 입력해주세요.';
                            }

                            final price = int.tryParse(input);

                            if (price == null || price < 1) {
                              return '판매가격은 1원 이상이어야 합니다.';
                            }

                            if (price > 2147483647) {
                              return '입력 가능한 판매가격을 초과했습니다.';
                            }

                            return null;
                          },
                          decoration: InputDecoration(
                            labelText: '정상 판매가격',
                            hintText: '예: 10000',
                            suffixText: '원',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // 내용량 입력
                        TextFormField(
                          enabled: !isSubmitting && !requiresRefresh,
                          keyboardType: TextInputType.text,
                          onChanged: (value) {
                            netWeightInput = value;
                          },
                          validator: (value) {
                            final input = value?.trim() ?? '';

                            if (input.isEmpty) {
                              return '내용량을 입력해주세요.';
                            }

                            if (input.length > 100) {
                              return '내용량은 100자 이내로 입력해주세요.';
                            }

                            return null;
                          },
                          decoration: InputDecoration(
                            labelText: '내용량',
                            hintText: '예: 800g',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // 기본 옵션 자동 지정 정책 안내
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F1EB),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 20,
                                color: Color(0xFF1F4D3A),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '기본 판매 옵션은 판매 가능한 옵션 중 '
                                  '최저 정상 판매가격을 기준으로 '
                                  '자동 설정됩니다.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF1F4D3A),
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 서버 오류 메시지 표시
                        if (submitError != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              submitError!,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.red.shade800,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  // 등록 처리 중에는 취소 차단
                  TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () {
                            Navigator.pop(dialogContext, false);
                          },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF1F4D3A),
                    ),
                    child: Text(requiresRefresh ? '목록 확인' : '취소'),
                  ),

                  // 판매 옵션 추가 API 연결
                  ElevatedButton(
                    onPressed: isSubmitting || requiresRefresh
                        ? null
                        : () async {
                            // 중복 요청 방지
                            if (isSubmitting || requiresRefresh) {
                              return;
                            }

                            // 입력값 유효성 검증
                            if (formKey.currentState?.validate() != true) {
                              return;
                            }

                            final regularPrice = int.parse(
                              regularPriceInput.trim(),
                            );

                            final netWeight = netWeightInput.trim();

                            // 키보드 닫기
                            FocusScope.of(context).unfocus();

                            // 등록 처리 시작
                            setDialogState(() {
                              isSubmitting = true;
                              submitError = null;
                            });

                            try {
                              // 기존 판매 옵션 추가 API 호출
                              await _productOptionService.createOption(
                                productId: widget.productId,
                                regularPrice: regularPrice,
                                netWeight: netWeight,
                                isSaleEnabled: true,
                                sortOrder: 0,
                              );

                              if (!mounted || !dialogContext.mounted) {
                                return;
                              }

                              // 등록 성공
                              Navigator.pop(dialogContext, true);
                            } on ProductOptionException catch (e) {
                              if (!mounted || !dialogContext.mounted) {
                                return;
                              }

                              // 등록 성공 여부가 불확실한 응답 보호
                              final statusCode = e.statusCode;

                              final uncertainResult =
                                  statusCode == null ||
                                  statusCode >= 500 ||
                                  (statusCode >= 200 && statusCode < 300);

                              setDialogState(() {
                                isSubmitting = false;
                                requiresRefresh = uncertainResult;

                                submitError = uncertainResult
                                    ? '${e.message}\n'
                                          '중복 등록 방지를 위해 '
                                          '판매 옵션 목록을 먼저 확인해주세요.'
                                    : e.message;
                              });
                            } catch (_) {
                              if (!mounted || !dialogContext.mounted) {
                                return;
                              }

                              setDialogState(() {
                                isSubmitting = false;
                                requiresRefresh = true;
                                submitError =
                                    '판매 옵션 등록 결과를 확인할 수 없습니다.\n'
                                    '판매 옵션 목록을 먼저 확인해주세요.';
                              });
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1F4D3A),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    // 153-12-6-5-6-2-1단계: 등록 중 진행 상태 안내
                    child: isSubmitting
                        ? const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF1F4D3A),
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                '등록 중...',
                                style: TextStyle(
                                  color: Color(0xFF1F4D3A),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : const Text('옵션 추가'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted) return;

    // 등록 성공 후 서버 기준 최신 판매 옵션 목록 조회
    if (created == true) {
      await _loadOptions();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _errorMessage == null
                ? '판매 옵션이 추가되었습니다.'
                : '판매 옵션은 추가되었으나 목록을 불러오지 못했습니다.',
          ),
          backgroundColor: _errorMessage == null
              ? const Color(0xFF1F4D3A)
              : Colors.orange.shade800,
        ),
      );
    } else if (requiresRefresh) {
      // 등록 결과가 불확실한 경우 최신 목록 재조회
      await _loadOptions();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF2),
      appBar: AppBar(
        title: const Text('판매 옵션 관리'),
        backgroundColor: const Color(0xFF1F4D3A),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.productName,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1F4D3A),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '상품별 판매가격과 내용량을 관리합니다.',
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),

              // 153-12-5-4-1단계: 판매 옵션 조회 결과 표시
              const SizedBox(height: 20),

              Expanded(child: _buildOptionContent()),

              // 153-12-6-4-1단계: 판매 옵션 추가 버튼
              const SizedBox(height: 16),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _isLoading || _errorMessage != null
                      ? null
                      : _showAddOptionDialog,
                  icon: const Icon(Icons.add, size: 24),
                  label: const Text(
                    '판매 옵션 추가',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1F4D3A),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.grey.shade300,
                    disabledForegroundColor: Colors.grey.shade600,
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
    );
  }
}

import 'package:flutter/material.dart';

import '../models/banchan_model.dart';
import '../services/banchan_service.dart';
import 'product_edit_screen.dart';

class ProductManageScreen extends StatefulWidget {
  const ProductManageScreen({super.key});

  @override
  State<ProductManageScreen> createState() => _ProductManageScreenState();
}

class _ProductManageScreenState extends State<ProductManageScreen> {
  final BanchanService _banchanService = BanchanService();

  List<Banchan> _products = [];
  bool _isLoading = false;

  // 153-13-4-2-1단계: 상품 삭제 중복 처리 방지
  bool _isDeleting = false;

  // 153-12-7-13-8-5단계: 관리자 상품 조회 오류 상태
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  // 153-12-7-13-8-5단계: 관리자 전용 전체 상품 조회
  Future<void> _loadProducts() async {
    // 중복 조회 방지
    if (_isLoading || !mounted) return;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    final products = await _banchanService.fetchAdminBanchanList();

    if (!mounted) return;

    final loadError = _banchanService.lastAdminProductLoadError;

    setState(() {
      // 정상 조회된 경우에만 기존 상품 목록 교체
      if (loadError == null) {
        _products = products;
      }

      _loadError = loadError;
      _isLoading = false;
    });
  }

  // 153-13-4-2-2단계: 상품 삭제 확인 및 처리
  Future<void> _confirmDeleteProduct(Banchan product) async {
    if (!mounted || _isDeleting || _isLoading || _loadError != null) {
      return;
    }

    setState(() {
      _isDeleting = true;
    });

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Color(0xFFC62828)),
                SizedBox(width: 8),
                Text('상품 삭제'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text('정말 이 상품을 삭제하시겠습니까?'),
                const SizedBox(height: 12),
                const Text(
                  '상품과 등록된 판매 옵션 및 '
                  '상세사진 정보가 함께 삭제됩니다.',
                ),
                const SizedBox(height: 12),
                const Text(
                  '삭제한 상품은 복구할 수 없습니다.',
                  style: TextStyle(
                    color: Color(0xFFC62828),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '주문 이력이 있는 상품은 삭제할 수 없습니다. '
                  '고객 숨김 기능을 이용해 주세요.',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                },
                child: const Text(
                  '취소',
                  style: TextStyle(color: Color(0xFF1F4D3A)),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(dialogContext, true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  foregroundColor: Colors.white,
                ),
                child: const Text('삭제'),
              ),
            ],
          );
        },
      );

      // 삭제 취소 또는 화면 종료
      if (confirmed != true || !mounted) {
        return;
      }

      // 상품 삭제 API 호출
      final success = await _banchanService.deleteProduct(
        productId: product.id,
      );

      if (!mounted) return;

      final errorMessage = _banchanService.lastDeleteProductError;

      // 삭제 성공 시 현재 목록에서 즉시 제거
      if (success) {
        setState(() {
          _products.removeWhere((item) => item.id == product.id);
        });
      }

      // 성공 여부와 관계없이 최신 상품 목록 확인
      await _loadProducts();

      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);

      messenger.hideCurrentSnackBar();

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            success
                ? '${product.name} 상품이 삭제되었습니다.'
                : errorMessage ?? '상품 삭제 결과를 확인하지 못했습니다.',
          ),
          backgroundColor: success
              ? const Color(0xFF1F4D3A)
              : const Color(0xFFC62828),
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF2),
      appBar: AppBar(
        title: const Text('상품 수정·관리'),
        backgroundColor: const Color(0xFF1F4D3A),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              // 153-13-4-2-3단계: 삭제 처리 중 새로고침 방지
              onRefresh: () async {
                if (!_isDeleting) {
                  await _loadProducts();
                }
              },

              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  24 + MediaQuery.of(context).viewPadding.bottom,
                ),
                children: [
                  const Text(
                    '등록된 상품 목록',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  // 153-12-7-13-8-9-5-2단계: 조회 상태별 상품 개수 표시
                  Text(
                    _loadError != null
                        ? (_products.isEmpty
                              ? '상품 조회 실패'
                              : '이전 조회 상품 ${_products.length}개')
                        : '총 ${_products.length}개 상품',
                    style: TextStyle(
                      color: _loadError != null
                          ? const Color(0xFFF47B08)
                          : Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 153-13-4-2-4단계: 상품 삭제 진행 안내
                  if (_isDeleting) ...[
                    const LinearProgressIndicator(color: Color(0xFF1F4D3A)),
                    const SizedBox(height: 8),
                    const Text(
                      '상품 삭제 처리 중입니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF1F4D3A),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 153-12-7-13-8-5단계: 관리자 상품 조회 오류 안내
                  if (_loadError != null)
                    Card(
                      color: const Color(0xFFFFF0E5),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.error_outline,
                              color: Color(0xFFF47B08),
                              size: 32,
                            ),
                            const SizedBox(height: 8),
                            Text(_loadError!, textAlign: TextAlign.center),
                            if (_products.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              const Text(
                                '이전에 조회한 상품 목록입니다.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _isDeleting ? null : _loadProducts,
                              icon: const Icon(Icons.refresh),
                              label: const Text('다시 불러오기'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF1F4D3A),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  ..._products.map(
                    (product) => Card(
                      child: ListTile(
                        title: Text(product.name),
                        subtitle: Text(
                          '${product.category} · ${product.price}원',
                        ),
                        // 153-13-4-2-5단계: 상품 삭제 버튼
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '상품 삭제',
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Color(0xFFC62828),
                              ),
                              onPressed:
                                  _isDeleting ||
                                      _isLoading ||
                                      _loadError != null
                                  ? null
                                  : () => _confirmDeleteProduct(product),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),

                        onTap: _isDeleting
                            ? null
                            : () async {
                                // 153-12-5-8-4단계: 상품 수정 화면 이동
                                await Navigator.push<bool>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        ProductEditScreen(product: product),
                                  ),
                                );

                                if (!mounted) return;

                                // 상품 저장 여부와 관계없이 최신 상품 목록 조회
                                await _loadProducts();
                              },
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

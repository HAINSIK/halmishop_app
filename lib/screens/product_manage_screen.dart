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
              onRefresh: _loadProducts,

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
                              onPressed: _loadProducts,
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
                        trailing: const Icon(Icons.chevron_right),

                        onTap: () async {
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

import 'package:flutter/material.dart';

import '../models/banchan_model.dart';
import '../services/banchan_service.dart';

class LiveProductAdminScreen extends StatefulWidget {
  const LiveProductAdminScreen({super.key});

  @override
  State<LiveProductAdminScreen> createState() => _LiveProductAdminScreenState();
}

class _LiveProductAdminScreenState extends State<LiveProductAdminScreen> {
  final BanchanService _service = BanchanService();

  List<Banchan> _products = [];
  Set<int> _selectedIds = {};

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasError = false;

  // 153-12-7-13-8-6단계: 관리자 상품 조회 오류 메시지
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  // 153-12-7-13-8-6단계: 관리자 전용 라이브 상품 조회
  Future<void> _loadProducts() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _hasError = false;
      _loadError = null;
    });

    try {
      final products = await _service.fetchAdminBanchanList();

      if (!mounted) return;

      final loadError = _service.lastAdminProductLoadError;

      // 상품 조회 실패 시 기존 목록 및 선택 상태 보호
      if (loadError != null) {
        setState(() {
          _hasError = true;
          _loadError = loadError;
          _isLoading = false;
        });

        return;
      }

      // 정상 조회된 경우에만 상품 목록 및 선택 상태 갱신
      setState(() {
        _products = products;

        _selectedIds = products
            .where((product) => product.isLiveProduct)
            .map((product) => product.id)
            .toSet();

        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _hasError = true;
        _loadError = '상품을 불러오지 못했습니다. 다시 시도해 주세요.';
        _isLoading = false;
      });
    }
  }

  Future<void> _saveProducts() async {
    // 153-12-7-13-8-6단계: 조회 실패 상태에서 저장 차단
    if (_isSaving || _isLoading || _hasError || _products.isEmpty) {
      return;
    }

    setState(() => _isSaving = true);

    final success = await _service.saveLiveProducts(_selectedIds.toList());

    if (!mounted) return;

    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? '오늘의 라이브 상품이 저장되었습니다!' : '저장에 실패했습니다. 다시 확인해주세요.',
        ),
      ),
    );

    if (success) {
      await _loadProducts();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('오늘의 라이브 상품 관리'),
        backgroundColor: const Color(0xFF244C3A),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Color(0xFFF47B08),
                      size: 48,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _loadError ?? '상품을 불러오지 못했습니다.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '상품 조회가 완료되기 전에는 저장할 수 없습니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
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
            )
          : Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  color: const Color(0xFFF8F4E9),
                  child: Text(
                    '오늘의 라이브 상품 ${_selectedIds.length}개 선택',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF244C3A),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _products.length,
                    itemBuilder: (context, index) {
                      final product = _products[index];

                      return CheckboxListTile(
                        value: _selectedIds.contains(product.id),
                        title: Text(product.name),
                        subtitle: Text('${product.price}원'),
                        activeColor: const Color(0xFFF47B08),
                        onChanged: _isSaving
                            ? null
                            : (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selectedIds.add(product.id);
                                  } else {
                                    _selectedIds.remove(product.id);
                                  }
                                });
                              },
                      );
                    },
                  ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ElevatedButton(
            onPressed: _isLoading || _isSaving || _hasError || _products.isEmpty
                ? null
                : _saveProducts,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF244C3A),
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 52),
            ),
            child: Text(_isSaving ? '저장 중...' : '선택한 라이브 상품 저장'),
          ),
        ),
      ),
    );
  }
}

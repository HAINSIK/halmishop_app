import 'package:flutter/material.dart';

import '../models/banchan_model.dart';
import '../services/banchan_service.dart';

class TodayPreparedAdminScreen extends StatefulWidget {
  const TodayPreparedAdminScreen({super.key});

  @override
  State<TodayPreparedAdminScreen> createState() =>
      _TodayPreparedAdminScreenState();
}

class _TodayPreparedAdminScreenState extends State<TodayPreparedAdminScreen> {
  final BanchanService _service = BanchanService();

  List<Banchan> _products = [];
  Set<int> _selectedIds = {};

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasError = false;

  // 153-12-7-13-8-8단계: 관리자 상품 조회 오류 메시지
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  // 153-12-7-13-8-8단계: 관리자 전용 오늘 준비한 반찬 조회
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

      // 조회 실패 시 기존 상품 목록 및 선택 상태 보호
      if (loadError != null) {
        setState(() {
          _hasError = true;
          _loadError = loadError;
          _isLoading = false;
        });

        return;
      }

      // 정상 조회된 경우에만 상품 목록 갱신
      setState(() {
        _products = products;

        // 기존에 선택한 오늘 준비한 반찬 자동 복원
        _selectedIds = products
            .where((product) => product.isTodayPrepared)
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
    // 153-12-7-13-8-8단계: 조회 실패 상태에서 저장 차단
    if (_isSaving || _isLoading || _hasError || _products.isEmpty) {
      return;
    }

    setState(() => _isSaving = true);

    final success = await _service.saveTodayPreparedProducts(
      _selectedIds.toList(),
    );

    if (!mounted) return;

    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? '지금 준비된 반찬이 저장되었습니다!' : '저장에 실패했습니다. 다시 확인해주세요.',
        ),
      ),
    );

    if (success) {
      await _loadProducts();
    }
  }

  // 147-2-1단계: 지금 준비된 반찬 최대 20개 선택
  void _toggleProduct(int productId, bool checked) {
    if (checked &&
        !_selectedIds.contains(productId) &&
        _selectedIds.length >= 20) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('지금 준비된 반찬은 최대 20개까지 선택할 수 있습니다.')),
      );
      return;
    }

    setState(() {
      if (checked) {
        _selectedIds.add(productId);
      } else {
        _selectedIds.remove(productId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('지금 준비된 반찬 관리'),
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
                        foregroundColor: const Color(0xFF244C3A),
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
                    '지금 준비된 반찬 ${_selectedIds.length}/20개 선택',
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
                                _toggleProduct(product.id, checked ?? false);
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
            child: Text(_isSaving ? '저장 중...' : '지금 준비된 반찬 저장'),
          ),
        ),
      ),
    );
  }
}

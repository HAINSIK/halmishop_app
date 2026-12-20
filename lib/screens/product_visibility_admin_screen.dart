import 'package:flutter/material.dart';

import '../models/banchan_model.dart';
import '../services/banchan_service.dart';

// 153-14-6단계: 관리자 상품 일괄 노출·숨김 관리
class ProductVisibilityAdminScreen extends StatefulWidget {
  const ProductVisibilityAdminScreen({super.key});

  @override
  State<ProductVisibilityAdminScreen> createState() =>
      _ProductVisibilityAdminScreenState();
}

class _ProductVisibilityAdminScreenState
    extends State<ProductVisibilityAdminScreen> {
  static const Color _green = Color(0xFF1F4D3A);
  static const Color _orange = Color(0xFFF47B08);
  static const Color _background = Color(0xFFF8F7F2);

  final BanchanService _banchanService = BanchanService();

  final TextEditingController _searchController = TextEditingController();

  List<Banchan> _products = [];

  // 서버에서 조회한 원래 노출 상태
  final Map<int, bool> _originalVisibility = {};

  // 관리자가 화면에서 설정한 노출 상태
  final Map<int, bool> _selectedVisibility = {};

  bool _isLoading = false;
  bool _isSaving = false;
  bool _isConfirming = false;
  bool _allowPop = false;

  String? _loadError;
  String? _saveMessage;

  String _searchKeyword = '';
  String? _selectedCategory;

  // all / visible / hidden
  String _visibilityFilter = 'all';

  bool get _isBusy => _isLoading || _isSaving || _isConfirming;

  bool get _canEdit => !_isBusy && _loadError == null;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // 153-14-6-2-1단계: 변경된 상품만 추출
  Map<int, bool> get _visibilityChanges {
    final changes = <int, bool>{};

    for (final entry in _selectedVisibility.entries) {
      if (_originalVisibility[entry.key] != entry.value) {
        changes[entry.key] = entry.value;
      }
    }

    return changes;
  }

  bool get _hasChanges => _visibilityChanges.isNotEmpty;

  int get _visibleCount => _products
      .where((product) => _selectedVisibility[product.id] == true)
      .length;

  int get _hiddenCount => _products.length - _visibleCount;

  // 153-14-6-2-2단계: 카테고리 목록 자동 구성
  List<String> get _categories {
    final categories = _products
        .map((product) => product.category)
        .where((category) => category.trim().isNotEmpty)
        .toSet()
        .toList();

    categories.sort();

    return categories;
  }

  // 153-14-6-2-3단계: 검색 및 상태별 필터
  List<Banchan> get _filteredProducts {
    final keyword = _searchKeyword.trim().toLowerCase();

    return _products.where((product) {
      final visible = _selectedVisibility[product.id] ?? product.isVisible;

      final matchesKeyword =
          keyword.isEmpty || product.name.toLowerCase().contains(keyword);

      final matchesCategory =
          _selectedCategory == null || product.category == _selectedCategory;

      final matchesVisibility =
          _visibilityFilter == 'all' ||
          (_visibilityFilter == 'visible' && visible) ||
          (_visibilityFilter == 'hidden' && !visible);

      return matchesKeyword && matchesCategory && matchesVisibility;
    }).toList();
  }

  // 153-14-6-2-4단계: 관리자 전체 상품 조회
  Future<bool> _loadProducts() async {
    if (_isLoading) return false;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final products = await _banchanService.fetchAdminBanchanList();

      if (!mounted) return false;

      final error = _banchanService.lastAdminProductLoadError;

      if (error != null) {
        setState(() {
          _loadError = error;
        });

        return false;
      }

      products.sort((a, b) {
        final categoryCompare = a.category.compareTo(b.category);

        if (categoryCompare != 0) {
          return categoryCompare;
        }

        final nameCompare = a.name.compareTo(b.name);

        if (nameCompare != 0) {
          return nameCompare;
        }

        return a.id.compareTo(b.id);
      });

      setState(() {
        _products = products;

        _originalVisibility.clear();
        _selectedVisibility.clear();

        for (final product in products) {
          _originalVisibility[product.id] = product.isVisible;

          _selectedVisibility[product.id] = product.isVisible;
        }

        if (!_categories.contains(_selectedCategory)) {
          _selectedCategory = null;
        }
      });

      return true;
    } catch (e) {
      if (!mounted) return false;

      setState(() {
        _loadError = '상품 목록을 불러오지 못했습니다.';
      });

      return false;
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // 153-14-6-2-5단계: 공통 확인창
  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmText,
  }) async {
    if (_isConfirming || !mounted) return false;

    setState(() {
      _isConfirming = true;
    });

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(message)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('취소'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(confirmText),
              ),
            ],
          );
        },
      );

      return confirmed == true;
    } finally {
      if (mounted) {
        setState(() {
          _isConfirming = false;
        });
      }
    }
  }

  // 153-14-6-2-6단계: 상품 목록 새로고침
  Future<void> _refreshProducts() async {
    if (_isBusy) return;

    if (_hasChanges) {
      final confirmed = await _confirm(
        title: '상품 목록 새로고침',
        message:
            '저장하지 않은 변경사항이 있습니다.\n'
            '새로고침하면 변경사항이 사라집니다.',
        confirmText: '새로고침',
      );

      if (!mounted || !confirmed) return;
    }

    setState(() {
      _saveMessage = null;
    });

    await _loadProducts();
  }

  // 153-14-6-2-7단계: 개별 상품 노출 상태 변경
  void _changeVisibility(int productId, bool visible) {
    if (!_canEdit) return;

    setState(() {
      _selectedVisibility[productId] = visible;
      _saveMessage = null;
    });
  }

  // 153-14-6-2-8단계: 현재 조회 상품 일괄 변경
  Future<void> _changeFilteredProducts(bool visible) async {
    if (!_canEdit) return;

    // 필터 변경에 영향을 받지 않도록 대상 ID를 먼저 확정
    final targetIds = _filteredProducts
        .where((product) => _selectedVisibility[product.id] != visible)
        .map((product) => product.id)
        .toList();

    if (targetIds.isEmpty) {
      _showMessage('변경할 상품이 없습니다.');
      return;
    }

    final action = visible ? '노출' : '숨김';

    final confirmed = await _confirm(
      title: '상품 일괄 $action',
      message:
          '현재 조회된 상품 중 ${targetIds.length}개를 '
          '$action 상태로 변경하시겠습니까?\n\n'
          '저장 버튼을 눌러야 고객 화면에 반영됩니다.',
      confirmText: '일괄 $action',
    );

    if (!mounted || !confirmed || !_canEdit) return;

    setState(() {
      for (final productId in targetIds) {
        _selectedVisibility[productId] = visible;
      }

      _saveMessage = null;
    });
  }

  // 153-14-6-2-9단계: 저장하지 않은 변경사항 초기화
  Future<void> _resetChanges() async {
    if (!_canEdit || !_hasChanges) return;

    final confirmed = await _confirm(
      title: '변경사항 초기화',
      message:
          '저장하지 않은 모든 변경사항을 '
          '기존 상태로 되돌리시겠습니까?',
      confirmText: '초기화',
    );

    if (!mounted || !confirmed || !_canEdit) return;

    setState(() {
      _selectedVisibility
        ..clear()
        ..addAll(_originalVisibility);

      _saveMessage = null;
    });
  }

  // 153-14-6-2-10단계: 변경된 상품 일괄 저장
  Future<void> _saveVisibility() async {
    if (!_canEdit || !_hasChanges) return;

    final changes = Map<int, bool>.from(_visibilityChanges);

    final visibleCount = changes.values.where((value) => value).length;

    final hiddenCount = changes.length - visibleCount;

    final confirmed = await _confirm(
      title: '상품 노출 설정 저장',
      message:
          '변경 상품: ${changes.length}개\n\n'
          '노출 처리: $visibleCount개\n'
          '숨김 처리: $hiddenCount개\n\n'
          '저장하면 고객 상품 목록에 반영됩니다.',
      confirmText: '저장',
    );

    if (!mounted || !confirmed || !_canEdit) return;

    setState(() {
      _isSaving = true;
      _saveMessage = null;
    });

    try {
      final success = await _banchanService.saveProductVisibility(changes);

      if (!mounted) return;

      final error = _banchanService.lastVisibilitySetupError;

      // 성공 또는 실패와 관계없이 실제 서버 상태 재조회
      final refreshed = await _loadProducts();

      if (!mounted) return;

      if (success && refreshed) {
        setState(() {
          _saveMessage = '상품 노출 설정이 저장되었습니다.';
        });

        _showMessage('상품 노출 설정 저장 완료', success: true);
      } else if (success) {
        setState(() {
          _originalVisibility.addAll(changes);
          _selectedVisibility.addAll(changes);

          _saveMessage =
              '저장은 완료되었으나 최신 상품 목록을 '
              '불러오지 못했습니다. 새로고침해 주세요.';
        });
      } else {
        setState(() {
          _saveMessage = error ?? '상품 노출 설정 결과를 확인해 주세요.';

          if (refreshed) {
            _saveMessage =
                '${_saveMessage!}\n'
                '최신 서버 상태를 다시 불러왔습니다.';
          } else {
            _saveMessage =
                '${_saveMessage!}\n'
                '새로고침 후 실제 저장 상태를 확인해 주세요.';
          }
        });

        _showMessage(error ?? '상품 노출 설정 결과 확인이 필요합니다.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // 153-14-6-2-11단계: 저장하지 않은 변경사항 보호
  Future<void> _requestExit() async {
    if (_isBusy) return;

    if (_hasChanges) {
      final confirmed = await _confirm(
        title: '상품 노출 관리 종료',
        message:
            '저장하지 않은 변경사항이 있습니다.\n'
            '저장하지 않고 나가시겠습니까?',
        confirmText: '나가기',
      );

      if (!mounted || !confirmed) return;
    }

    setState(() {
      _allowPop = true;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      Navigator.of(context).pop();
    });
  }

  void _showMessage(String message, {bool success = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: success ? _green : Colors.red.shade700,
        ),
      );
  }

  // 153-14-6-2-12단계: 상품 수량 요약 카드
  Widget _buildCountCard(String title, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 5),
            Text(
              '$count개',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummary() {
    return Row(
      children: [
        _buildCountCard('전체 상품', _products.length, _green),
        const SizedBox(width: 8),
        _buildCountCard('노출 설정', _visibleCount, _green),
        const SizedBox(width: 8),
        _buildCountCard('숨김 설정', _hiddenCount, Colors.grey.shade700),
      ],
    );
  }

  // 153-14-6-2-13단계: 검색 및 카테고리 선택
  Widget _buildSearchAndCategory() {
    return Column(
      children: [
        TextField(
          controller: _searchController,
          enabled: !_isBusy,
          onChanged: (value) {
            setState(() {
              _searchKeyword = value;
            });
          },
          decoration: InputDecoration(
            hintText: '반찬 이름 검색',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchKeyword.isNotEmpty
                ? IconButton(
                    onPressed: _isBusy
                        ? null
                        : () {
                            _searchController.clear();

                            setState(() {
                              _searchKeyword = '';
                            });
                          },
                    icon: const Icon(Icons.close),
                  )
                : null,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: _selectedCategory ?? '',
              items: [
                const DropdownMenuItem<String>(
                  value: '',
                  child: Text('전체 카테고리'),
                ),
                ..._categories.map(
                  (category) => DropdownMenuItem<String>(
                    value: category,
                    child: Text(category),
                  ),
                ),
              ],
              onChanged: _isBusy
                  ? null
                  : (value) {
                      setState(() {
                        _selectedCategory = value == '' ? null : value;
                      });
                    },
            ),
          ),
        ),
      ],
    );
  }

  // 153-14-6-2-14단계: 노출 상태 필터
  Widget _buildVisibilityFilter() {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        _buildFilterChip('전체', 'all'),
        _buildFilterChip('노출 중', 'visible'),
        _buildFilterChip('숨김', 'hidden'),
      ],
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final selected = _visibilityFilter == value;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: _green,
      backgroundColor: Colors.white,
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected ? Colors.white : _green,
        fontWeight: FontWeight.w600,
      ),
      onSelected: _isBusy
          ? null
          : (_) {
              setState(() {
                _visibilityFilter = value;
              });
            },
    );
  }

  // 153-14-6-2-15단계: 일괄 변경 버튼
  Widget _buildBulkActions(int filteredCount) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '조회된 상품 $filteredCount개',
          style: const TextStyle(fontWeight: FontWeight.w600, color: _green),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _canEdit && filteredCount > 0
                    ? () => _changeFilteredProducts(true)
                    : null,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('조회 상품 노출'),
                style: OutlinedButton.styleFrom(foregroundColor: _green),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _canEdit && filteredCount > 0
                    ? () => _changeFilteredProducts(false)
                    : null,
                icon: const Icon(Icons.visibility_off_outlined),
                label: const Text('조회 상품 숨김'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.grey.shade800,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // 153-14-6-2-16단계: 상품별 노출 관리 카드
  Widget _buildProductCard(Banchan product) {
    final visible = _selectedVisibility[product.id] ?? product.isVisible;

    final changed = _originalVisibility[product.id] != visible;

    return Card(
      key: ValueKey(product.id),
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: changed ? _orange : Colors.transparent),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${product.category} · '
                    '${product.price}원',
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _buildStatusLabel(
                        product.isSaleEnabled ? '판매 중' : '판매 준비중',
                        product.isSaleEnabled ? _green : Colors.grey.shade700,
                      ),
                      if (changed) _buildStatusLabel('변경 예정', _orange),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              children: [
                Switch(
                  value: visible,
                  activeThumbColor: _green,
                  onChanged: _canEdit
                      ? (value) => _changeVisibility(product.id, value)
                      : null,
                ),
                Text(
                  visible ? '노출' : '숨김',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: visible ? _green : Colors.grey.shade700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusLabel(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  // 153-14-6-2-17단계: 상단 오류 및 저장 결과 안내
  Widget _buildMessage(String message, {required bool isError}) {
    final color = isError ? Colors.red.shade700 : _green;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: TextStyle(color: color, fontWeight: FontWeight.w500),
      ),
    );
  }

  // 153-14-6-2-18단계: 하단 저장 영역
  Widget _buildBottomBar() {
    final changeCount = _visibilityChanges.length;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  '변경된 상품 $changeCount개',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: changeCount > 0 ? _orange : Colors.black54,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _canEdit && _hasChanges ? _resetChanges : null,
                  child: const Text('변경 초기화'),
                ),
              ],
            ),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                ),
                onPressed: _canEdit && _hasChanges ? _saveVisibility : null,
                child: _isSaving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _green,
                        ),
                      )
                    : const Text(
                        '노출 설정 저장',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 153-14-6-2-19단계: 전체 화면 구성
  @override
  Widget build(BuildContext context) {
    final filteredProducts = _filteredProducts;

    return PopScope<Object?>(
      canPop: _allowPop || (!_isBusy && !_hasChanges),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _isBusy) return;

        _requestExit();
      },
      child: Scaffold(
        backgroundColor: _background,
        appBar: AppBar(
          title: const Text('상품 노출 관리'),
          backgroundColor: _green,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: '상품 목록 새로고침',
              onPressed: _isBusy ? null : _refreshProducts,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_isLoading || _isSaving)
              const LinearProgressIndicator(color: _orange),

            if (_loadError != null || _saveMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(
                  children: [
                    if (_loadError != null)
                      _buildMessage(_loadError!, isError: true),
                    if (_saveMessage != null)
                      _buildMessage(
                        _saveMessage!,
                        isError: _saveMessage != '상품 노출 설정이 저장되었습니다.',
                      ),
                  ],
                ),
              ),

            Expanded(
              child: _isLoading && _products.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(color: _green),
                    )
                  : RefreshIndicator(
                      color: _green,
                      onRefresh: _refreshProducts,
                      child: ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: filteredProducts.isEmpty
                            ? 2
                            : filteredProducts.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildSummary(),
                                const SizedBox(height: 10),
                                const Text(
                                  '판매 상태와 관계없이 고객에게 '
                                  '보여줄 반찬을 설정합니다.\n'
                                  '변경사항은 저장 후 반영됩니다.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.black54,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                _buildSearchAndCategory(),
                                const SizedBox(height: 12),
                                _buildVisibilityFilter(),
                                const SizedBox(height: 12),
                                _buildBulkActions(filteredProducts.length),
                                const SizedBox(height: 12),
                              ],
                            );
                          }

                          if (filteredProducts.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 40),
                              child: Center(
                                child: Text(
                                  _loadError != null
                                      ? '상품 목록을 다시 불러와 주세요.'
                                      : '조회된 상품이 없습니다.',
                                  style: const TextStyle(color: Colors.black54),
                                ),
                              ),
                            );
                          }

                          return _buildProductCard(filteredProducts[index - 1]);
                        },
                      ),
                    ),
            ),
          ],
        ),
        bottomNavigationBar: _buildBottomBar(),
      ),
    );
  }
}

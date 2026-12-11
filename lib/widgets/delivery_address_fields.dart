import 'package:flutter/material.dart';

import '../models/delivery_address_model.dart';
import '../services/address_search/address_search_service.dart';

// 공통 배송주소 입력 위젯
class DeliveryAddressFields extends StatefulWidget {
  final TextEditingController postalCodeController;
  final TextEditingController baseAddressController;
  final TextEditingController detailAddressController;

  final bool enabled;
  final String? legacyAddress;
  final VoidCallback? onChanged;

  const DeliveryAddressFields({
    super.key,
    required this.postalCodeController,
    required this.baseAddressController,
    required this.detailAddressController,
    this.enabled = true,
    this.legacyAddress,
    this.onChanged,
  });

  @override
  State<DeliveryAddressFields> createState() => _DeliveryAddressFieldsState();
}

class _DeliveryAddressFieldsState extends State<DeliveryAddressFields> {
  static const Color _green = Color(0xFF1F4D3A);
  static const Color _orange = Color(0xFFF47B08);

  bool _isSearching = false;
  String? _errorMessage;

  final FocusNode _detailFocusNode = FocusNode();

  Future<void> _searchAddress() async {
    if (!widget.enabled || _isSearching) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _isSearching = true;
      _errorMessage = null;
    });

    try {
      final DeliveryAddress? address = await AddressSearchService.search(
        context,
      );

      if (!mounted || !widget.enabled) return;

      // 검색 취소 시 기존 주소 유지
      if (address == null) return;

      if (!address.isValid) {
        setState(() {
          _errorMessage = '선택한 주소를 다시 확인해주세요.';
        });
        return;
      }

      final bool addressChanged =
          widget.postalCodeController.text.trim() !=
              address.postalCode.trim() ||
          widget.baseAddressController.text.trim() !=
              address.baseAddress.trim();

      widget.postalCodeController.text = address.postalCode;

      widget.baseAddressController.text = address.baseAddress;

      // 다른 주소 선택 시 기존 상세주소 초기화
      if (addressChanged) {
        widget.detailAddressController.clear();
      }

      widget.onChanged?.call();

      if (mounted) {
        _detailFocusNode.requestFocus();
      }
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _errorMessage = '주소검색을 실행하지 못했습니다. 다시 시도해주세요.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSearching = false;
        });
      }
    }
  }

  InputDecoration _decoration({
    required String label,
    String? hint,
    IconData? icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _green, width: 1.5),
      ),
    );
  }

  @override
  void dispose() {
    _detailFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool canSearch = widget.enabled && !_isSearching;

    final bool hasSelectedAddress =
        widget.postalCodeController.text.trim().isNotEmpty &&
        widget.baseAddressController.text.trim().isNotEmpty;

    final String legacyAddress = widget.legacyAddress?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '배송주소',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: _green,
          ),
        ),

        const SizedBox(height: 10),

        // 기존 배송주소 참고 안내
        if (!hasSelectedAddress && legacyAddress.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '기존 배송주소',
                  style: TextStyle(fontWeight: FontWeight.bold, color: _orange),
                ),
                const SizedBox(height: 5),
                Text(legacyAddress),
                const SizedBox(height: 5),
                const Text(
                  '정확한 배송을 위해 주소검색을 진행해주세요.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 우편번호 및 주소검색 버튼
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: widget.postalCodeController,
                readOnly: true,
                enabled: widget.enabled,
                decoration: _decoration(label: '우편번호', hint: '우편번호'),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                onPressed: canSearch ? _searchAddress : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.search, size: 19),
                label: Text(
                  _isSearching
                      ? '검색 중'
                      : hasSelectedAddress
                      ? '주소변경'
                      : '주소검색',
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // 검색된 기본주소
        TextField(
          controller: widget.baseAddressController,
          readOnly: true,
          enabled: widget.enabled,
          maxLines: 2,
          decoration: _decoration(
            label: '기본주소',
            hint: '주소검색을 통해 입력해주세요.',
            icon: Icons.location_on_outlined,
          ),
        ),

        const SizedBox(height: 10),

        // 고객 직접 입력 상세주소
        TextField(
          controller: widget.detailAddressController,
          focusNode: _detailFocusNode,
          enabled: widget.enabled && !_isSearching && hasSelectedAddress,
          maxLength: 100,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            widget.onChanged?.call();
          },
          decoration: _decoration(
            label: '상세주소',
            hint: '동·호수 등 상세주소 입력',
            icon: Icons.home_outlined,
          ),
        ),

        const Text(
          '아파트 동·호수 등 정확한 상세주소를 입력해주세요.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        if (_errorMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            _errorMessage!,
            style: const TextStyle(color: Colors.red, fontSize: 13),
          ),
        ],
      ],
    );
  }
}

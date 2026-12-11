import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../models/delivery_address_model.dart';

Future<DeliveryAddress?> searchAddress(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push<DeliveryAddress>(
    MaterialPageRoute(builder: (_) => const _AddressSearchScreen()),
  );
}

class _AddressSearchScreen extends StatefulWidget {
  const _AddressSearchScreen();

  @override
  State<_AddressSearchScreen> createState() => _AddressSearchScreenState();
}

class _AddressSearchScreenState extends State<_AddressSearchScreen> {
  late final WebViewController _controller;

  bool _isLoading = true;
  bool _isCompleted = false;

  String? _errorMessage;

  @override
  void initState() {
    super.initState();

    _controller = WebViewController();

    _initializeWebView();
  }

  // WebView 초기화 및 JavaScript 채널 등록
  Future<void> _initializeWebView() async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);

      await _controller.setBackgroundColor(const Color(0xFFF8F4E9));

      await _controller.addJavaScriptChannel(
        'AddressChannel',
        onMessageReceived: (message) {
          debugPrint('📍 주소검색 JavaScript 메시지 수신');

          _handleMessage(message.message);
        },
      );

      debugPrint('✅ AddressChannel 등록 완료');

      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;

            debugPrint('✅ 주소검색 HTML 로딩 완료');

            setState(() {
              _isLoading = false;
            });
          },
          onWebResourceError: (error) {
            debugPrint('주소검색 WebView 오류: ${error.errorCode}');

            if (error.isForMainFrame != false) {
              _showError('주소검색을 불러오지 못했습니다.');
            }
          },
        ),
      );

      if (!mounted) return;

      // 모든 초기화가 완료된 후 HTML 실행
      await _loadAddressPage();
    } catch (e) {
      debugPrint('주소검색 초기화 오류: ${e.runtimeType}');

      _showError('주소검색을 실행하지 못했습니다.');
    }
  }

  // 주소검색 HTML 실행 및 Origin 설정
  Future<void> _loadAddressPage() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // 앱 내부에 저장된 주소검색 HTML 읽기
      final html = await rootBundle.loadString('assets/html/postcode.html');

      if (!mounted) return;

      // file:// 대신 HTTPS 기반 Origin으로 실행
      await _controller.loadHtmlString(
        html,
        baseUrl: 'https://halmishop.invalid/',
      );

      debugPrint('✅ 주소검색 HTTPS Origin 적용 완료');
    } catch (e) {
      debugPrint('주소검색 HTML 실행 오류: ${e.runtimeType}');

      _showError('주소검색을 실행하지 못했습니다.');
    }
  }

  void _showError(String message) {
    if (!mounted || _isCompleted) return;

    setState(() {
      _isLoading = false;
      _errorMessage = message;
    });
  }

  void _handleMessage(String message) {
    debugPrint('📍 주소검색 메시지 처리 시작');

    if (!mounted) {
      debugPrint('주소검색 화면 종료 상태');
      return;
    }

    if (_isCompleted) {
      debugPrint('이미 처리된 주소검색 결과');
      return;
    }

    final route = ModalRoute.of(context);

    if (route?.isCurrent != true) {
      debugPrint('주소검색 화면이 현재 Route가 아님');
      return;
    }

    try {
      final decoded = jsonDecode(message);

      if (decoded is! Map<String, dynamic>) {
        debugPrint('주소검색 메시지 형식 오류');
        return;
      }

      debugPrint('주소검색 메시지 유형: ${decoded['type']}');

      if (decoded['type'] == 'error') {
        _showError(decoded['message']?.toString() ?? '주소검색 중 오류가 발생했습니다.');
        return;
      }

      if (decoded['type'] != 'selected') {
        return;
      }

      final address = DeliveryAddress.fromJson(decoded);

      if (!address.isValid) {
        debugPrint('선택한 배송주소 유효성 검증 실패');

        _showError('선택한 주소를 다시 확인해주세요.');
        return;
      }

      debugPrint('✅ 선택한 배송주소 검증 완료');

      final navigator = Navigator.of(context, rootNavigator: true);

      _isCompleted = true;

      navigator.pop(address);

      debugPrint('✅ 배송정보 입력창으로 주소 반환 완료');
    } catch (e) {
      _isCompleted = false;

      debugPrint('주소정보 처리 오류: ${e.runtimeType}');

      _showError('주소정보를 처리하지 못했습니다.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F4E9),
      appBar: AppBar(
        title: const Text('할미네 주소검색'),
        backgroundColor: const Color(0xFF1F4D3A),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Stack(
          children: [
            WebViewWidget(controller: _controller),

            if (_isLoading)
              const Center(
                child: CircularProgressIndicator(color: Color(0xFF1F4D3A)),
              ),

            if (_errorMessage != null)
              Container(
                color: const Color(0xFFF8F4E9),
                width: double.infinity,
                child: Center(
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
                        Text(_errorMessage!, textAlign: TextAlign.center),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: _loadAddressPage,
                          child: const Text('다시 시도'),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                          },
                          child: const Text('취소'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

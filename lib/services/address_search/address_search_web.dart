import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../models/delivery_address_model.dart';

int _nextViewId = 0;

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
  late final String _viewType;
  late final web.HTMLIFrameElement _iframe;
  late final JSFunction _messageListener;

  bool _isCompleted = false;
  bool _isLoading = true;

  String? _errorMessage;

  String get _addressPageUrl {
    return Uri.base.resolve('assets/assets/html/postcode.html').toString();
  }

  @override
  void initState() {
    super.initState();

    _viewType = 'halmishop-address-search-${_nextViewId++}';

    _iframe = web.HTMLIFrameElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.border = 'none'
      ..title = '할미샵 주소검색';

    _iframe.onLoad.listen((_) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });
    });

    _messageListener = ((web.Event event) {
      _handleMessage(event as web.MessageEvent);
    }).toJS;

    web.window.addEventListener('message', _messageListener);

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _iframe,
    );

    _iframe.src = _addressPageUrl;
  }

  void _handleMessage(web.MessageEvent event) {
    if (!mounted || _isCompleted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    // 동일 출처 및 현재 주소검색 iframe 메시지만 허용
    if (event.origin != web.window.location.origin) {
      return;
    }

    if (event.source != _iframe.contentWindow) {
      return;
    }

    try {
      final rawData = event.data?.dartify();

      if (rawData is! String) {
        return;
      }

      final decoded = jsonDecode(rawData);

      if (decoded is! Map<String, dynamic>) {
        return;
      }

      if (decoded['type'] == 'error') {
        setState(() {
          _isLoading = false;
          _errorMessage =
              decoded['message']?.toString() ?? '주소검색 중 오류가 발생했습니다.';
        });
        return;
      }

      if (decoded['type'] != 'selected') {
        return;
      }

      final address = DeliveryAddress.fromJson(decoded);

      if (!address.isValid) {
        setState(() {
          _errorMessage = '선택한 주소를 다시 확인해주세요.';
        });
        return;
      }

      _isCompleted = true;

      Navigator.of(context).pop(address);
    } catch (_) {
      setState(() {
        _isLoading = false;
        _errorMessage = '주소정보를 처리하지 못했습니다.';
      });
    }
  }

  void _retry() {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    _iframe.src = _addressPageUrl;
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _messageListener);

    _iframe.src = 'about:blank';

    super.dispose();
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
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Stack(
              children: [
                if (_errorMessage == null) HtmlElementView(viewType: _viewType),

                if (_isLoading)
                  const Center(
                    child: CircularProgressIndicator(color: Color(0xFF1F4D3A)),
                  ),

                if (_errorMessage != null)
                  Center(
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
                            onPressed: _retry,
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:convert';

import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart' hide BorderStyle, Border;
import 'package:flutter/material.dart' as ui show Border;
import 'package:flutter/painting.dart' as painting;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../models/production_summary_model.dart';
import '../services/order_service.dart';

import 'dart:typed_data';

import '../services/api_config.dart';
import '../models/delivery_address_model.dart';
import '../widgets/delivery_address_fields.dart';

class OrderListScreen extends StatefulWidget {
  final VoidCallback? onViewAllProducts;

  const OrderListScreen({super.key, this.onViewAllProducts});

  @override
  State<OrderListScreen> createState() => OrderListScreenState();
}

class OrderListScreenState extends State<OrderListScreen> {
  String get baseUrl => '${ApiConfig.baseUrl}/api/orders';
  late Future<List<dynamic>> _orderFuture;
  bool _isAdmin = false;
  String _selectedStatus = '전체';

  final List<String> _orderStatuses = [
    '전체',
    '입금대기',
    '입금확인중',
    '입금확인',
    '배송준비',
    '배송중',
    '배송완료',
    '주문취소',
  ];

  @override
  void initState() {
    super.initState();
    _orderFuture = _fetchOrders();
  }

  // 153-15-5-6-5-10-4-6-4-1단계:
  // 독립 주문내역 화면 종료 이후 새로고침 요청 보호
  Future<void> refreshOrders() async {
    if (!mounted) return;

    setState(() {
      _orderFuture = _fetchOrders();
    });
  }

  Future<List<dynamic>> _fetchOrders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');
      if (mounted)
        setState(() => _isAdmin = prefs.getString('member_role') == 'ADMIN');
      if (token == null || token.isEmpty) return [];
      final response = await http
          .get(Uri.parse(baseUrl), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final orders = jsonDecode(utf8.decode(response.bodyBytes));

        // 150단계: 결제정보 수신 확인
        for (final order in orders) {
          debugPrint(
            '💳 주문번호: ${order['id']} / '
            '결제수단: ${order['paymentMethod']} / '
            '결제상태: ${order['paymentStatus']} / '
            '입금알림: ${order['paymentNotifiedAt']} / '
            '입금확인: ${order['paymentConfirmedAt']}',
          );
        }
        return orders;
      }
      return [];
    } catch (e) {
      debugPrint('❌ 주문 내역 가져오기 실패: $e');
      return [];
    }
  }

  Future<String> _savedToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('jwt_token') ?? '';
  }

  // 153-15-5-6-5-10-4-6-4-2단계:
  // 주문 취소 요청 중 독립 주문내역 화면 종료 보호
  Future<void> _deleteOrder(int orderId) async {
    if (!mounted) return;

    final url = Uri.parse('$baseUrl/$orderId');

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token') ?? '';

      // 인증정보 조회 중 화면 종료 보호
      if (!mounted) return;

      final response = await http
          .delete(url, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 15));

      // 서버 응답 대기 중 화면 종료 보호
      if (!mounted) return;

      if (response.statusCode == 200) {
        setState(() {
          _orderFuture = _fetchOrders();
        });

        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('주문이 정상적으로 취소되었어유!')));
      } else {
        debugPrint('❌ 삭제 실패: ${response.statusCode}');
      }
    } catch (e) {
      // 화면 종료 이후 오류 팝업 표시 방지
      if (!mounted) return;

      _showErrorDialog('서버와 연결이 안 되네유. 네트워크를 확인하셔요!\n($e)');
    }
  }

  // 153-15-5-6-5-10-4-6-4-3단계:
  // 주문 상태 변경 요청 중 독립 주문내역 화면 종료 보호
  Future<void> _updateStatus(int orderId, String newStatus) async {
    if (!mounted) return;

    try {
      final token = await _savedToken();

      // 인증정보 조회 중 화면 종료 보호
      if (!mounted) return;

      // 백엔드 PATCH API 호출
      final response = await http.patch(
        Uri.parse('$baseUrl/$orderId/orderstatus'),
        headers: {
          "Content-Type": "application/json",
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({"order_status": newStatus}),
      );

      // 서버 응답 대기 중 화면 종료 보호
      if (!mounted) return;

      if (response.statusCode == 200) {
        // 성공 시 FutureBuilder 화면 새로고침
        setState(() {
          _orderFuture = _fetchOrders();
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('주문 상태가 [$newStatus](으)로 변경되었어유!')),
        );
      } else {
        debugPrint('❌ 상태 변경 실패: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('❌ 상태 변경 통신 에러: $e');
    }
  }

  Future<void> _updateTracking(
    int orderId,
    String courier,
    String trackingNumber,
  ) async {
    try {
      final response = await http.patch(
        Uri.parse('$baseUrl/$orderId/tracking'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${await _savedToken()}',
        },
        body: jsonEncode({
          'courier': courier,
          'trackingNumber': trackingNumber,
        }),
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        setState(() {
          _orderFuture = _fetchOrders();
        });

        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('송장 정보가 저장되었습니다.')));
      } else {
        _showErrorDialog(
          '송장 저장에 실패했습니다. (${response.statusCode})\n${utf8.decode(response.bodyBytes)}',
        );
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('송장 저장 중 오류가 발생했습니다.\n$e');
      }
    }
  }

  Future<void> _openTracking(String courier, String trackingNumber) async {
    final number = trackingNumber.trim();

    if (number.isEmpty) return;

    String? trackingUrl;

    switch (courier) {
      case 'CJ대한통운':
        trackingUrl =
            'https://trace.cjlogistics.com/next/tracking.html?wblNo=$number';
        break;

      case '한진택배':
        trackingUrl =
            'https://www.hanjin.com/kor/CMS/DeliveryMgr/WaybillResult.do'
            '?mCode=MN038&schLang=KR&wblnumText2=$number';
        break;

      case '롯데택배':
        trackingUrl =
            'https://www.lotteglogis.com/home/reservation/tracking/linkView'
            '?InvNo=$number';
        break;

      case '우체국택배':
        trackingUrl =
            'https://service.epost.go.kr/trace.RetrieveDomRigiTraceList.comm'
            '?displayHeader=N&sid1=$number';
        break;

      case '로젠택배':
        trackingUrl = 'https://www.ilogen.com/m/personal/trace.pop/$number';
        break;
    }

    if (trackingUrl == null) {
      _showErrorDialog('등록되지 않은 택배사입니다.');
      return;
    }

    final uri = Uri.parse(trackingUrl);

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        _showErrorDialog('배송조회 페이지를 열지 못했습니다.');
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('배송조회 중 오류가 발생했습니다.\n$e');
      }
    }
  }

  // 주소검색 기반 배송주소 변경 API
  Future<String?> _updateAddress(
    int orderId,
    DeliveryAddress address,
    String expectedToken,
  ) async {
    if (!address.isValid) {
      return '주소검색을 통해 정확한 배송주소를 선택해 주세요.';
    }

    try {
      final currentToken = await _savedToken();

      if (currentToken.isEmpty || currentToken != expectedToken) {
        return '로그인 정보가 변경되었어요.\n'
            '창을 닫고 다시 시도해 주세요.';
      }

      if (!mounted) {
        return '주문 화면이 종료되었습니다.';
      }

      final response = await http
          .patch(
            Uri.parse('$baseUrl/$orderId/delivery_address'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $expectedToken',
            },
            body: jsonEncode({
              'postalCode': address.postalCode.trim(),
              'baseAddress': address.baseAddress.trim(),
              'detailAddress': address.detailAddress.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return null;
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        return '배송주소를 변경할 권한이 없거나 '
            '로그인 정보가 만료되었어요.';
      }

      if (response.statusCode >= 500) {
        return '배송주소 변경 결과를 확인하지 못했어요.\n'
            '창을 닫고 주문내역을 새로고침해 주세요.';
      }

      try {
        final data = jsonDecode(utf8.decode(response.bodyBytes));

        if (data is Map &&
            data['message'] is String &&
            data['message'].toString().trim().isNotEmpty) {
          return data['message'].toString();
        }
      } catch (_) {
        // 서버 오류 응답이 JSON이 아닌 경우 기본 안내 사용
      }

      return '배송주소를 변경하지 못했어요.\n'
          '주문 상태를 다시 확인해 주세요.';
    } catch (e) {
      debugPrint('배송주소 변경 통신 오류: ${e.runtimeType}');

      return '배송주소 변경 결과를 확인하지 못했어요.\n'
          '창을 닫고 주문내역을 새로고침해 주세요.';
    }
  }

  // 153-15-5-6-5-10-4-6-4-4단계:
  // 입금자명 변경 요청 중 독립 주문내역 화면 종료 보호
  Future<void> _updatedepositorName(int orderId, String newName) async {
    if (!mounted) return;

    try {
      final token = await _savedToken();

      // 인증정보 조회 중 화면 종료 보호
      if (!mounted) return;

      final response = await http.patch(
        Uri.parse('$baseUrl/$orderId/depositor_Name'),
        headers: {
          "Content-Type": "application/json",
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({"depositor_name": newName}),
      );

      // 서버 응답 대기 중 화면 종료 보호
      if (!mounted) return;

      if (response.statusCode == 200) {
        setState(() {
          _orderFuture = _fetchOrders();
        });

        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('입금자명이 똑부러지게 변경되었어유!')));
      } else {
        debugPrint('❌ 입금자 변경 실패: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('❌ 입금자 변경 통신 에러: $e');
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('⚠️ 확인해 보셔요'),
        content: Text(message),
        actions: [
          TextButton(
            child: const Text('확인'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  // 고객 및 관리자 공통 배송주소 변경 팝업
  Future<void> _showAddressDialog(
    int orderId,
    Map<String, dynamic> order,
  ) async {
    final expectedToken = await _savedToken();

    if (!mounted) return;

    if (expectedToken.isEmpty) {
      _showErrorDialog('로그인 정보를 확인해 주세요.');
      return;
    }

    final currentAddress = DeliveryAddress.fromJson(order);

    final postalCodeController = TextEditingController(
      text: currentAddress.isValid ? currentAddress.postalCode : '',
    );

    final baseAddressController = TextEditingController(
      text: currentAddress.isValid ? currentAddress.baseAddress : '',
    );

    final detailAddressController = TextEditingController(
      text: currentAddress.isValid ? currentAddress.detailAddress : '',
    );

    final legacyAddress = order['deliveryAddress']?.toString() ?? '';

    bool isSaving = false;
    bool requiresRefresh = false;

    final navigator = Navigator.of(context, rootNavigator: true);

    final route = DialogRoute<bool>(
      context: context,
      barrierDismissible: false,
      builder: (routeContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return PopScope(
            canPop: !isSaving,
            child: AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                '🚚 배송지 주소 변경',
                style: TextStyle(
                  color: Color(0xFF244C3A),
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: DeliveryAddressFields(
                    postalCodeController: postalCodeController,
                    baseAddressController: baseAddressController,
                    detailAddressController: detailAddressController,
                    enabled: !isSaving && !requiresRefresh,
                    legacyAddress: legacyAddress,
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving
                      ? null
                      : () {
                          Navigator.of(dialogContext).pop(false);
                        },
                  child: Text(
                    requiresRefresh ? '닫기' : '취소',
                    style: const TextStyle(color: Color(0xFF244C3A)),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF244C3A),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isSaving || requiresRefresh
                      ? null
                      : () async {
                          if (isSaving || requiresRefresh) {
                            return;
                          }

                          FocusScope.of(dialogContext).unfocus();

                          final selectedAddress = DeliveryAddress(
                            postalCode: postalCodeController.text.trim(),
                            baseAddress: baseAddressController.text.trim(),
                            detailAddress: detailAddressController.text.trim(),
                          );

                          setDialogState(() {
                            isSaving = true;
                          });

                          try {
                            final error = await _updateAddress(
                              orderId,
                              selectedAddress,
                              expectedToken,
                            );

                            if (!mounted || !dialogContext.mounted) {
                              return;
                            }

                            if (ModalRoute.of(dialogContext)?.isCurrent !=
                                true) {
                              return;
                            }

                            if (error == null) {
                              Navigator.of(dialogContext).pop(true);
                              return;
                            }

                            // 저장 결과가 불명확한 경우
                            // 즉시 재요청하지 않고 주문내역 확인
                            if (error.contains('결과를 확인하지 못했어요') ||
                                error.contains('로그인 정보가 변경되었어요')) {
                              requiresRefresh = true;
                            }

                            final errorRoute = DialogRoute<void>(
                              context: dialogContext,
                              barrierDismissible: false,
                              builder: (errorContext) => PopScope(
                                canPop: false,
                                child: AlertDialog(
                                  title: const Text(
                                    '배송주소 변경 안내',
                                    style: TextStyle(
                                      color: Color(0xFF244C3A),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  content: Text(error),
                                  actions: [
                                    TextButton(
                                      onPressed: () {
                                        Navigator.of(errorContext).pop();
                                      },
                                      child: const Text('확인'),
                                    ),
                                  ],
                                ),
                              ),
                            );

                            await navigator.push(errorRoute);
                            await errorRoute.completed;
                          } finally {
                            if (mounted &&
                                dialogContext.mounted &&
                                ModalRoute.of(dialogContext)?.isCurrent ==
                                    true) {
                              setDialogState(() {
                                isSaving = false;
                              });
                            } else {
                              isSaving = false;
                            }
                          }
                        },
                  child: Text(isSaving ? '저장 중...' : '변경하기'),
                ),
              ],
            ),
          );
        },
      ),
    );

    bool? changed;

    try {
      changed = await navigator.push(route);
      await route.completed;
    } finally {
      postalCodeController.dispose();
      baseAddressController.dispose();
      detailAddressController.dispose();

      debugPrint('배송주소 변경 컨트롤러 3개 해제 완료');
    }

    if (!mounted) return;

    final currentToken = await _savedToken();

    if (!mounted) return;

    if (currentToken != expectedToken) {
      await refreshOrders();
      return;
    }

    if (changed == true || requiresRefresh) {
      await refreshOrders();
    }

    if (!mounted) return;

    if (changed == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('배송지 주소가 똑부러지게 변경되었어유!'),
          backgroundColor: Color(0xFF244C3A),
        ),
      );
    }
  }

  void _showNameDialog(int orderId, String currentAddress) {
    final TextEditingController nameController = TextEditingController(
      text: currentAddress,
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('💰 입금자명 변경'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            hintText: "새 입금자명을 입력하셔요",
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            child: const Text('취소'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          TextButton(
            child: const Text('변경하기', style: TextStyle(color: Colors.orange)),
            onPressed: () {
              if (nameController.text.trim().isNotEmpty) {
                Navigator.of(ctx).pop();
                _updatedepositorName(orderId, nameController.text.trim());
              }
            },
          ),
        ],
      ),
    );
  }

  void _showTrackingDialog(
    int orderId,
    String currentCourier,
    String currentTrackingNumber,
  ) {
    final List<String> couriers = ['CJ대한통운', '한진택배', '롯데택배', '우체국택배', '로젠택배'];

    String selectedCourier = couriers.contains(currentCourier)
        ? currentCourier
        : couriers.first;

    final trackingController = TextEditingController(
      text: currentTrackingNumber,
    );

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('📦 택배 송장 등록'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedCourier,
                decoration: const InputDecoration(
                  labelText: '택배사 선택',
                  border: OutlineInputBorder(),
                ),
                items: couriers.map((courier) {
                  return DropdownMenuItem(value: courier, child: Text(courier));
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() {
                      selectedCourier = value;
                    });
                  }
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: trackingController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '송장번호',
                  hintText: '송장번호를 입력하세요',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            ElevatedButton(
              onPressed: () {
                final trackingNumber = trackingController.text.trim();

                if (trackingNumber.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('송장번호를 입력해 주세요.')),
                  );
                  return;
                }

                Navigator.pop(ctx);

                _updateTracking(orderId, selectedCourier, trackingNumber);
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }

  // 153-12-7-13-11-8-2-1단계: 주문내역 숫자 변환
  int? _readOrderNumber(dynamic value) {
    if (value is int) return value;

    return int.tryParse(value?.toString() ?? '');
  }

  // 주문금액 천 단위 쉼표 표시
  String _formatOrderPrice(int price) {
    return price.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
  }

  // 주문금액 표시
  String _orderMoney(int? price) {
    if (price == null) return '정보 없음';

    return '${_formatOrderPrice(price)}원';
  }

  // 구매 옵션별 주문 품목 표시
  Widget _buildOrderedItem(Map<String, dynamic> item) {
    final productName = item['productName']?.toString() ?? '상품명 없음';

    final quantity = _readOrderNumber(item['quantity']);
    final price = _readOrderNumber(item['price']);

    final netWeight = item['netWeight']?.toString().trim() ?? '';

    final itemMemo = item['itemMemo']?.toString().trim() ?? '';

    final int? subtotal = price != null && quantity != null
        ? price * quantity
        : null;

    final optionDescription = [
      _orderMoney(price),
      if (netWeight.isNotEmpty) netWeight,
    ].join(' / ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            productName,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF244C3A),
            ),
          ),

          const SizedBox(height: 6),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '$optionDescription × '
                  '${quantity ?? '-'}개',
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF607568),
                  ),
                ),
              ),

              const SizedBox(width: 8),

              Expanded(
                child: Text(
                  _orderMoney(subtotal),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF244C3A),
                  ),
                ),
              ),
            ],
          ),

          if (itemMemo.isNotEmpty) ...[
            const SizedBox(height: 8),

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8EC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '개별 요청사항',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF795622),
                    ),
                  ),

                  const SizedBox(height: 4),

                  Text(
                    itemMemo,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: Color(0xFF444444),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 6),

          const Divider(height: 12, color: Color(0xFFE2E8DF)),
        ],
      ),
    );
  }

  // 주문금액 항목별 표시
  Widget _buildOrderAmountRow(
    String label,
    String amount, {
    bool emphasized = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: emphasized ? 15 : 13,
                fontWeight: emphasized ? FontWeight.bold : FontWeight.normal,
                color: const Color(0xFF244C3A),
              ),
            ),
          ),

          const SizedBox(width: 8),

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
      ),
    );
  }

  // 153-12-7-13-11-8-2-2단계:
  // 주문 당시 저장된 상품금액 및 배송비 표시
  Widget _buildOrderAmountSummary(Map<String, dynamic> order) {
    final productTotalPrice = _readOrderNumber(order['productTotalPrice']);

    final deliveryFee = _readOrderNumber(order['deliveryFee']);

    final totalPrice = _readOrderNumber(order['totalPrice']);

    final hasDeliveryBreakdown =
        productTotalPrice != null && deliveryFee != null;

    final isBankTransfer = order['paymentMethod'] == 'BANK_TRANSFER';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F4E9),
        borderRadius: BorderRadius.circular(10),
        border: painting.Border.all(color: const Color(0xFFE2E8DF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasDeliveryBreakdown) ...[
            _buildOrderAmountRow('전체 상품금액', _orderMoney(productTotalPrice)),

            _buildOrderAmountRow(
              '배송비',
              deliveryFee == 0 ? '무료배송' : _orderMoney(deliveryFee),
            ),

            const Divider(height: 20, color: Color(0xFFD7DDD5)),
          ],

          _buildOrderAmountRow(
            isBankTransfer ? '최종 입금금액' : '총 주문금액',
            _orderMoney(totalPrice),
            emphasized: true,
          ),

          if (!hasDeliveryBreakdown) ...[
            const SizedBox(height: 4),

            const Text(
              '상품금액 및 배송비 구분 정보가 없는 주문입니다.',
              style: TextStyle(fontSize: 11, color: Color(0xFF607568)),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '할미네 주문 장부 📜',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: const Color(0xFF244C3A),
        actions: [
          // 150단계: 주문장부 새로고침
          IconButton(
            tooltip: '주문목록 새로고침',
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: refreshOrders,
          ),

          if (_isAdmin)
            IconButton(
              tooltip: '오늘의 반찬 집계',
              icon: const Icon(Icons.summarize, color: Colors.white),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const DailyProductSummaryScreen(),
                  ),
                );
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // 관리자 전용 주문 상태 필터
          if (_isAdmin)
            Container(
              width: double.infinity,
              color: const Color(0xFFF8F6F0),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: SizedBox(
                height: 42,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _orderStatuses.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final status = _orderStatuses[index];
                    final isSelected = _selectedStatus == status;

                    return ChoiceChip(
                      label: Text(status),
                      selected: isSelected,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),

                      onSelected: (_) {
                        setState(() {
                          _selectedStatus = status;
                        });
                      },
                      selectedColor: const Color(0xFF244C3A),
                      backgroundColor: Colors.white,
                      labelStyle: TextStyle(
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF244C3A),
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                      showCheckmark: false,
                      side: BorderSide(
                        color: isSelected
                            ? const Color(0xFF244C3A)
                            : const Color(0xFFD7DDD5),
                      ),
                    );
                  },
                ),
              ),
            ),

          // 기존 주문목록
          Expanded(
            child: FutureBuilder<List<dynamic>>(
              future: _orderFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: Text('장부 로딩 에러: ${snapshot.error}'));
                }
                if (snapshot.data == null || snapshot.data!.isEmpty) {
                  return RefreshIndicator(
                    color: const Color(0xFF244C3A),
                    onRefresh: () async {
                      await refreshOrders();
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).size.height * 0.65,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Image.asset(
                                'assets/images/characters/halmi_login.png',
                                width: 150,
                                height: 150,
                                fit: BoxFit.contain,
                              ),

                              const SizedBox(height: 24),

                              const Text(
                                '아직 주문 내역이 없어요!',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF244C3A),
                                ),
                              ),

                              const SizedBox(height: 12),

                              const Text(
                                '젊은할미가 정성껏 준비한 반찬들,\n'
                                '지금 구경해 보세요.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.6,
                                  color: Colors.grey,
                                ),
                              ),
                              if (!_isAdmin) ...[
                                const SizedBox(height: 28),

                                SizedBox(
                                  width: 230,
                                  height: 48,
                                  child: ElevatedButton.icon(
                                    onPressed: widget.onViewAllProducts,
                                    icon: const Icon(
                                      Icons.storefront_outlined,
                                      size: 21,
                                    ),
                                    label: const Text(
                                      '전체 반찬 구경하기',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF244C3A),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final orders = snapshot.data!;

                final filteredOrders = orders.where((order) {
                  if (_selectedStatus == '전체') {
                    return true;
                  }

                  final orderStatus = order['orderStatus'] ?? '주문접수';
                  final paymentStatus = order['paymentStatus'] ?? 'WAITING';
                  final paymentMethod = order['paymentMethod'] ?? '';

                  // 입금대기
                  if (_selectedStatus == '입금대기') {
                    return orderStatus == '주문접수' &&
                        paymentMethod == 'BANK_TRANSFER' &&
                        paymentStatus == 'WAITING';
                  }

                  // 입금확인중
                  if (_selectedStatus == '입금확인중') {
                    return orderStatus == '주문접수' &&
                        paymentMethod == 'BANK_TRANSFER' &&
                        paymentStatus == 'NOTIFIED';
                  }

                  // 나머지는 주문상태로 구분
                  return orderStatus == _selectedStatus;
                }).toList();

                if (filteredOrders.isEmpty) {
                  return RefreshIndicator(
                    color: const Color(0xFF244C3A),
                    onRefresh: () async {
                      await refreshOrders();
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).size.height * 0.6,
                          child: Center(
                            child: _isAdmin
                                ? const Text(
                                    '선택한 상태의 주문이 없습니다.',
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: Colors.grey,
                                    ),
                                  )
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Image.asset(
                                        'assets/images/characters/halmi_login.png',
                                        width: 150,
                                        height: 150,
                                        fit: BoxFit.contain,
                                      ),

                                      const SizedBox(height: 24),

                                      const Text(
                                        '해당하는 주문 내역이 없어요!',
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF244C3A),
                                        ),
                                      ),

                                      const SizedBox(height: 12),

                                      const Text(
                                        '젊은할미가 정성껏 준비한 반찬들,\n'
                                        '지금 구경해 보세요.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          height: 1.6,
                                          color: Colors.grey,
                                        ),
                                      ),

                                      const SizedBox(height: 28),

                                      SizedBox(
                                        width: 230,
                                        height: 48,
                                        child: ElevatedButton.icon(
                                          onPressed: widget.onViewAllProducts,
                                          icon: const Icon(
                                            Icons.storefront_outlined,
                                            size: 21,
                                          ),
                                          label: const Text(
                                            '전체 반찬 구경하기',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF244C3A,
                                            ),
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  color: const Color(0xFF244C3A),
                  onRefresh: () async {
                    await refreshOrders();
                  },
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16.0),
                    itemCount: filteredOrders.length,

                    itemBuilder: (context, index) {
                      final order = filteredOrders[index];
                      final int orderId = order['id']; // 삭제를 위한 주문 ID 추출

                      return Card(
                        margin: const EdgeInsets.only(bottom: 16.0),
                        color: Colors.white,
                        surfaceTintColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(
                            color: Color(0xFFE2E8DF),
                            width: 1,
                          ),
                        ),
                        elevation: 2,
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // 💡 상단 행: 주문번호 - 주문상태 - 취소버튼(우측 끝 배치)
                              Row(
                                children: [
                                  Text(
                                    '주문번호 : #$orderId',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF244C3A),
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 8), // 간격 소폭 추가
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
                                      order['orderStatus'] == '주문접수' &&
                                              order['paymentMethod'] ==
                                                  'BANK_TRANSFER'
                                          ? (order['paymentStatus'] ==
                                                    'NOTIFIED'
                                                ? '입금확인중'
                                                : order['paymentStatus'] ==
                                                      'PAID'
                                                ? '주문확정'
                                                : '입금대기')
                                          : (order['orderStatus'] ?? '주문접수'),
                                      style: const TextStyle(
                                        color: Color(0xFF244C3A),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const Spacer(), // 💥 왼쪽 요소들을 밀어내어 버튼을 우측 끝에 고정합니다.
                                  // 💡 새로 추가된 주문 취소 버튼
                                  // 150단계: 입금대기 중인 고객 주문만 직접 취소 가능
                                  if (!_isAdmin &&
                                      order['orderStatus'] == '주문접수' &&
                                      order['paymentStatus'] == 'WAITING')
                                    TextButton.icon(
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.redAccent,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () {
                                        // 실수 방지를 위해 취소 의사를 묻는 다이얼로그 띄우기
                                        showDialog(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('주문 취소하기'),
                                            content: Text(
                                              '주문번호 #$orderId 정말 취소하시겠습니까?',
                                            ),
                                            actions: [
                                              TextButton(
                                                child: const Text('아니오'),
                                                onPressed: () =>
                                                    Navigator.of(ctx).pop(),
                                              ),
                                              TextButton(
                                                child: const Text(
                                                  '예, 취소해주세요',
                                                  style: TextStyle(
                                                    color: Colors.redAccent,
                                                  ),
                                                ),
                                                onPressed: () {
                                                  Navigator.of(ctx).pop();
                                                  _deleteOrder(
                                                    orderId,
                                                  ); // 💥 실제 삭제 함수 실행
                                                },
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.delete_forever,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        '주문취소',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                ],
                              ),

                              // 150단계: 고객 입금대기 안내
                              if (!_isAdmin &&
                                  order['orderStatus'] == '주문접수' &&
                                  order['paymentMethod'] == 'BANK_TRANSFER' &&
                                  order['paymentStatus'] == 'WAITING') ...[
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF8EC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: painting.Border.all(
                                      color: const Color(0xFFF1DFC1),
                                    ),
                                  ),
                                  child: const Text(
                                    '💳 주문이 정상적으로 접수되었습니다.\n'
                                    '안내된 계좌로 입금하신 후 '
                                    '입금했어요 버튼을 눌러주세요.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.6,
                                      color: Color(0xFF795622),
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 10),

                                // 150단계: 고객 입금완료 알림 버튼
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () async {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (dialogContext) => AlertDialog(
                                          title: const Text('입금확인 요청'),
                                          content: const Text(
                                            '안내된 계좌로 실제 입금을 완료하셨나요?\n\n'
                                            '확인을 누르면 사장님께 입금확인 요청이 전달됩니다.\n'
                                            '실제 입금 여부는 사장님이 확인한 후 처리됩니다.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () {
                                                Navigator.pop(
                                                  dialogContext,
                                                  false,
                                                );
                                              },
                                              child: const Text('취소'),
                                            ),
                                            TextButton(
                                              onPressed: () {
                                                Navigator.pop(
                                                  dialogContext,
                                                  true,
                                                );
                                              },
                                              child: const Text(
                                                '입금했어요',
                                                style: TextStyle(
                                                  color: Color(0xFF244C3A),
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );

                                      if (confirmed != true) {
                                        return;
                                      }

                                      // 150단계: 입금알림 서버 전송
                                      try {
                                        final prefs =
                                            await SharedPreferences.getInstance();
                                        final token = prefs.getString(
                                          'jwt_token',
                                        );

                                        if (token == null || token.isEmpty) {
                                          if (!context.mounted) return;

                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                '로그인 정보가 없습니다. 다시 로그인해 주세요.',
                                              ),
                                            ),
                                          );
                                          return;
                                        }

                                        final response = await http
                                            .patch(
                                              Uri.parse(
                                                '$baseUrl/$orderId/payment-notify',
                                              ),
                                              headers: {
                                                'Authorization':
                                                    'Bearer $token',
                                                'Content-Type':
                                                    'application/json',
                                              },
                                            )
                                            .timeout(
                                              const Duration(seconds: 15),
                                            );

                                        if (!context.mounted) return;

                                        if (response.statusCode == 200) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                    '입금확인 요청이 정상적으로 접수되었습니다.',
                                                  ),
                                                ),
                                              );

                                          // 150단계: 입금알림 성공 후 주문장부 새로고침
                                          await refreshOrders();
                                        } else {
                                          final errorBody = jsonDecode(
                                            utf8.decode(response.bodyBytes),
                                          );

                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    errorBody['message'] ??
                                                        '입금확인 요청에 실패했습니다.',
                                                  ),
                                                ),
                                              );
                                        }
                                      } catch (e) {
                                        if (!context.mounted) return;

                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              '서버 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.check_circle_outline,
                                      size: 20,
                                    ),
                                    label: const Text('입금했어요'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF244C3A),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              // 150단계: 관리자 입금확인 요청 안내
                              if (_isAdmin &&
                                  order['paymentMethod'] == 'BANK_TRANSFER' &&
                                  order['paymentStatus'] == 'NOTIFIED') ...[
                                const SizedBox(height: 12),

                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF8EC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: painting.Border.all(
                                      color: const Color(0xFFF1DFC1),
                                    ),
                                  ),
                                  child: const Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.notifications_active_outlined,
                                            color: Color(0xFF795622),
                                            size: 20,
                                          ),
                                          SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '입금확인 요청이 도착했습니다!',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF795622),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: 8),
                                      Text(
                                        '고객이 입금완료를 알렸습니다.\n'
                                        '실제 계좌 입금내역을 확인한 후 '
                                        '입금확정 처리를 진행해 주세요.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.6,
                                          color: Color(0xFF795622),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 10),

                                // 150단계: 관리자 입금확정 버튼
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () async {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (dialogContext) => AlertDialog(
                                          title: const Text('입금확정 처리'),
                                          content: Text(
                                            '주문번호: #$orderId\n'
                                            '입금자명: ${order['depositorName'] ?? '정보 없음'}\n'
                                            '최종 입금금액: '
                                            '${_orderMoney(_readOrderNumber(order['totalPrice']))}\n\n'
                                            '실제 은행 계좌에서 입금자명과 금액을 확인하셨나요?\n\n'
                                            '확정하면 결제상태가 PAID로 변경되고 '
                                            '주문상태가 입금확인으로 변경됩니다.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () {
                                                Navigator.pop(
                                                  dialogContext,
                                                  false,
                                                );
                                              },
                                              child: const Text('취소'),
                                            ),
                                            TextButton(
                                              onPressed: () {
                                                Navigator.pop(
                                                  dialogContext,
                                                  true,
                                                );
                                              },
                                              child: const Text(
                                                '입금확정',
                                                style: TextStyle(
                                                  color: Color(0xFF244C3A),
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );

                                      if (confirmed != true) {
                                        return;
                                      }

                                      // 150단계: 관리자 입금확정 서버 전송
                                      try {
                                        final prefs =
                                            await SharedPreferences.getInstance();
                                        final token = prefs.getString(
                                          'jwt_token',
                                        );

                                        if (token == null || token.isEmpty) {
                                          if (!context.mounted) return;

                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                '로그인 정보가 없습니다. 다시 로그인해 주세요.',
                                              ),
                                            ),
                                          );
                                          return;
                                        }

                                        final response = await http
                                            .patch(
                                              Uri.parse(
                                                '$baseUrl/$orderId/payment-confirm',
                                              ),
                                              headers: {
                                                'Authorization':
                                                    'Bearer $token',
                                                'Content-Type':
                                                    'application/json',
                                              },
                                            )
                                            .timeout(
                                              const Duration(seconds: 15),
                                            );

                                        if (!context.mounted) return;

                                        if (response.statusCode == 200) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                    '입금확정 처리가 완료되었습니다.',
                                                  ),
                                                ),
                                              );

                                          // 입금확정 후 주문장부 자동 새로고침
                                          await refreshOrders();
                                        } else {
                                          String message = '입금확정 처리에 실패했습니다.';

                                          try {
                                            final errorBody = jsonDecode(
                                              utf8.decode(response.bodyBytes),
                                            );

                                            if (errorBody is Map &&
                                                errorBody['message'] != null) {
                                              message = errorBody['message']
                                                  .toString();
                                            }
                                          } catch (_) {
                                            // 서버 응답이 JSON이 아니어도 기본 오류 메시지 표시
                                          }

                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(content: Text(message)),
                                          );
                                        }
                                      } catch (e) {
                                        if (!context.mounted) return;

                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              '서버 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.verified_outlined,
                                      size: 20,
                                    ),
                                    label: const Text('입금확정 처리'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF244C3A),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              const Divider(height: 24),

                              // 153-12-7-13-11-8-3단계:
                              // 구매 옵션별 주문 품목 표시
                              if (order['items'] is List &&
                                  (order['items'] as List).isNotEmpty) ...[
                                Text(
                                  _isAdmin ? '주문 상품별 수량' : '내 주문 상품',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF244C3A),
                                  ),
                                ),

                                const SizedBox(height: 8),

                                ...(order['items'] as List)
                                    .whereType<Map>()
                                    .map(
                                      (item) => _buildOrderedItem(
                                        Map<String, dynamic>.from(item),
                                      ),
                                    ),
                              ] else
                                Text(
                                  '반찬명: ${order['productName'] ?? '상품정보 없음'}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),

                              const SizedBox(height: 10),

                              // 주문 당시 저장된 상품금액 및 배송비 표시
                              _buildOrderAmountSummary(
                                Map<String, dynamic>.from(order),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '🚚 배송지: ${order['deliveryAddress']}',
                                      style: const TextStyle(
                                        color: Colors.grey,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  // 💡 주문완료 상태일 때만 주소를 고칠 수 있게 버튼 배치
                                  // 배송준비 전까지 배송지 변경 가능
                                  if (order['orderStatus'] == '주문접수' ||
                                      order['orderStatus'] == '입금확인')
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        foregroundColor: const Color(
                                          0xFF607568,
                                        ),
                                      ),
                                      onPressed: () => _showAddressDialog(
                                        orderId,
                                        Map<String, dynamic>.from(order),
                                      ),
                                      child: const Text(
                                        ' [배송지 변경]',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                ],
                              ),

                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '💰 입금자: ${order['depositorName']}',
                                      style: const TextStyle(
                                        color: Colors.grey,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),

                                  // 입금대기 상태에서만 입금자명 변경 가능
                                  if (order['orderStatus'] == '주문접수' &&
                                      order['paymentMethod'] ==
                                          'BANK_TRANSFER' &&
                                      order['paymentStatus'] == 'WAITING')
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        foregroundColor: const Color(
                                          0xFF607568,
                                        ),
                                      ),
                                      onPressed: () => _showNameDialog(
                                        orderId,
                                        order['depositorName'] ?? '',
                                      ),
                                      child: const Text(
                                        ' [입금자명 변경]',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                ],
                              ),

                              // Text(
                              //   '🚚 배송지: ${order['deliveryAddress']}',
                              //   style: const TextStyle(
                              //     color: Colors.grey,
                              //     fontSize: 13,
                              //   ),
                              // ),
                              // const SizedBox(height: 2),
                              // Text(
                              //   '💰 입금자: ${order['depositorName']}',
                              //   style: const TextStyle(
                              //     color: Colors.grey,
                              //     fontSize: 13,
                              //   ),
                              // ),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.calendar_today,
                                    color: Color(0xFF607568),
                                    size: 16,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '주문일시: ${(() {
                                        final rawDate = order['orderDate']?.toString() ?? '';
                                        final date = DateTime.tryParse(rawDate);

                                        if (date == null) return rawDate;

                                        final year = date.year;
                                        final month = date.month.toString().padLeft(2, '0');
                                        final day = date.day.toString().padLeft(2, '0');
                                        final hour = date.hour.toString().padLeft(2, '0');
                                        final minute = date.minute.toString().padLeft(2, '0');

                                        return '$year.$month.$day $hour:$minute';
                                      })()}',
                                      style: const TextStyle(
                                        color: Colors.grey,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              // 149-7-44-9-22-6단계: 주문 요청사항 표시
                              if ((order['orderMemo'] ?? '')
                                  .toString()
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFFBF5),
                                    borderRadius: BorderRadius.circular(10),
                                    border:
                                        const painting.Border.fromBorderSide(
                                          BorderSide(color: Color(0xFFE2E8DF)),
                                        ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        '📝 전체 주문 요청사항',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF244C3A),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        order['orderMemo'].toString(),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF444444),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],

                              // 택배 송장 정보
                              if (order['trackingNumber'] != null &&
                                  order['trackingNumber']
                                      .toString()
                                      .isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '📦 택배사: ${order['courier'] ?? '-'}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 8),

                                      Row(
                                        children: [
                                          Expanded(
                                            child: SelectableText(
                                              '송장번호: ${order['trackingNumber']}',
                                              style: const TextStyle(
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 12),

                                      SizedBox(
                                        width: double.infinity,
                                        child: ElevatedButton.icon(
                                          onPressed: () => _openTracking(
                                            order['courier']?.toString() ?? '',
                                            order['trackingNumber']
                                                    ?.toString() ??
                                                '',
                                          ),
                                          icon: const Icon(
                                            Icons.local_shipping,
                                          ),
                                          label: const Text('배송조회 바로가기'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                Colors.blue.shade600,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              if (_isAdmin) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.blueGrey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '👤 고객명: ${order['memberName'] ?? '-'}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '📞 연락처: ${order['memberPhoneNumber'] ?? '-'}',
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              if (_isAdmin) ...[
                                const SizedBox(height: 10),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      _showTrackingDialog(
                                        orderId,
                                        order['courier'] ?? '',
                                        order['trackingNumber'] ?? '',
                                      );
                                    },
                                    icon: const Icon(Icons.local_shipping),
                                    label: Text(
                                      order['trackingNumber'] == null ||
                                              order['trackingNumber']
                                                  .toString()
                                                  .isEmpty
                                          ? '송장 등록'
                                          : '송장 수정',
                                    ),
                                  ),
                                ),
                              ],

                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  // 150단계: 입금확인 후 배송준비 처리
                                  if (_isAdmin &&
                                      order['orderStatus'] == '입금확인' &&
                                      order['paymentStatus'] == 'PAID')
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFF244C3A,
                                        ),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _updateStatus(orderId, '배송준비'),
                                      icon: const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        '배송준비',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),

                                  // 배송준비 완료 후 배송 시작
                                  if (_isAdmin &&
                                      order['orderStatus'] == '배송준비' &&
                                      order['paymentStatus'] == 'PAID')
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.blue.shade400,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _updateStatus(orderId, '배송중'),
                                      icon: const Icon(
                                        Icons.local_shipping,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        '배송 시작',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),

                                  // 배송중 상태에서 배송완료 처리
                                  if (_isAdmin &&
                                      order['orderStatus'] == '배송중' &&
                                      order['paymentStatus'] == 'PAID')
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.green.shade400,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _updateStatus(orderId, '배송완료'),
                                      icon: const Icon(
                                        Icons.done_all,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        '배송 완료',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class DailyProductSummaryScreen extends StatefulWidget {
  const DailyProductSummaryScreen({super.key});

  @override
  State<DailyProductSummaryScreen> createState() =>
      _DailyProductSummaryScreenState();
}

class _DailyProductSummaryScreenState extends State<DailyProductSummaryScreen> {
  // 153-12-12-5-3단계: 생산 집계 API 서비스
  final OrderService _orderService = OrderService();

  // 기본 조회 방식: 전체 미출고 주문
  String _scope = 'UNSHIPPED';

  // 153-12-12-5-8단계:
  // false: 반찬별 생산 집계
  // true: 고객별 포장 정보
  bool _showPackingOrders = false;

  DateTime _selectedDate = DateTime.now();

  // 서버에서 반환한 생산 집계 원본
  ProductionSummary? _productionSummary;

  // 조회 및 엑셀 저장 상태 분리
  bool _isLoading = false;
  bool _isExporting = false;

  String? _errorMessage;

  // 이전 조회 응답의 뒤늦은 반영 방지
  int _summaryRequestId = 0;

  // 마지막 정상 조회 시간
  DateTime? _lastLoadedAt;

  // 현재 조회 방식 확인
  bool get _isUnshipped => _scope == 'UNSHIPPED';

  // 조회 및 엑셀 저장 중 조작 방지
  bool get _isBusy => _isLoading || _isExporting;

  // 생산 집계 엑셀 저장 가능 여부
  bool get _canExportProduction =>
      !_isBusy &&
      _errorMessage == null &&
      _productionSummary != null &&
      _productionSummary!.totalOrderCount > 0;

  String get _dateString {
    final year = _selectedDate.year.toString().padLeft(4, '0');
    final month = _selectedDate.month.toString().padLeft(2, '0');
    final day = _selectedDate.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  // 153-12-12-5-3단계:
  // 전체 미출고 및 날짜별 생산 집계 조회
  Future<void> _loadSummary() async {
    if (!mounted || _isExporting) return;

    // 이번 조회의 고유 번호 확보
    final requestId = ++_summaryRequestId;

    // 조회 시작 시점의 조건 고정
    final requestedScope = _scope;
    final requestedDate = _selectedDate;

    setState(() {
      _isLoading = true;
      _errorMessage = null;

      // 이전 조회 데이터 사용 방지
      _productionSummary = null;
      _lastLoadedAt = null;
    });

    try {
      final summary = await _orderService.fetchProductionSummary(
        scope: requestedScope,
        date: requestedScope == 'DAILY' ? requestedDate : null,
      );

      // 화면 종료 또는 이전 요청 응답 차단
      if (!mounted || requestId != _summaryRequestId) {
        return;
      }

      setState(() {
        _productionSummary = summary;
        _lastLoadedAt = DateTime.now();

        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || requestId != _summaryRequestId) {
        return;
      }

      setState(() {
        _productionSummary = null;
        _lastLoadedAt = null;

        _errorMessage = e is StateError
            ? e.message.toString()
            : '생산 집계 정보를 불러오지 못했습니다. '
                  '다시 시도해 주세요.';

        _isLoading = false;
      });
    }
  }

  // 153-12-12-5-3단계:
  // 전체 미출고 / 날짜별 조회 방식 전환
  Future<void> _changeScope(String scope) async {
    if (!mounted || _isBusy) return;

    if (scope != 'UNSHIPPED' && scope != 'DAILY') {
      return;
    }

    if (_scope == scope) return;

    setState(() {
      _scope = scope;
    });

    await _loadSummary();
  }

  Future<List<dynamic>> _fetchOrdersForExcel() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('jwt_token') ?? '';

    if (token.isEmpty) {
      throw Exception('로그인 정보가 없습니다.');
    }

    final response = await http
        .get(
          Uri.parse('${ApiConfig.baseUrl}/api/orders'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      return List<dynamic>.from(data);
    }

    throw Exception('주문 목록 조회 실패 (${response.statusCode})');
  }

  List<dynamic> _filterOrdersForExcel(List<dynamic> orders) {
    return orders.where((order) {
      final orderDate = DateTime.tryParse(order['orderDate']?.toString() ?? '');

      if (orderDate == null) return false;

      final sameDate =
          orderDate.year == _selectedDate.year &&
          orderDate.month == _selectedDate.month &&
          orderDate.day == _selectedDate.day;

      final status = order['orderStatus']?.toString() ?? '';

      final notCancelled = status != '주문취소';

      return sameDate && notCancelled;
    }).toList();
  }

  // 153-12-12-6-1단계:
  // 생산 집계 엑셀 공통 스타일
  CellStyle _productionExcelHeaderStyle() {
    return CellStyle(
      bold: true,
      fontSize: 12,
      fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
      backgroundColorHex: ExcelColor.fromHexString('#244C3A'),
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
      textWrapping: TextWrapping.WrapText,
      leftBorder: Border(borderStyle: BorderStyle.Thin),
      rightBorder: Border(borderStyle: BorderStyle.Thin),
      topBorder: Border(borderStyle: BorderStyle.Thin),
      bottomBorder: Border(borderStyle: BorderStyle.Thin),
    );
  }

  CellStyle _productionExcelBodyStyle({
    bool numeric = false,
    bool highlight = false,
    bool total = false,
  }) {
    return CellStyle(
      bold: total || highlight,
      fontSize: 11,
      backgroundColorHex: ExcelColor.fromHexString(
        total
            ? '#FFF2CC'
            : highlight
            ? '#FFF0D5'
            : '#FFFFFF',
      ),
      horizontalAlign: numeric ? HorizontalAlign.Right : HorizontalAlign.Left,
      verticalAlign: VerticalAlign.Center,
      textWrapping: TextWrapping.WrapText,
      leftBorder: Border(borderStyle: BorderStyle.Thin),
      rightBorder: Border(borderStyle: BorderStyle.Thin),
      topBorder: Border(borderStyle: BorderStyle.Thin),
      bottomBorder: Border(borderStyle: BorderStyle.Thin),
    );
  }

  // 엑셀 머리글 공통 스타일 적용
  void _applyProductionExcelHeader(Sheet sheet, int rowIndex, int columnCount) {
    final style = _productionExcelHeaderStyle();

    for (int col = 0; col < columnCount; col++) {
      sheet
              .cell(
                CellIndex.indexByColumnRow(
                  columnIndex: col,
                  rowIndex: rowIndex,
                ),
              )
              .cellStyle =
          style;
    }
  }

  // 생산 집계 엑셀 제목 및 조회 기준 표시
  void _writeProductionExcelTitle({
    required Sheet sheet,
    required ProductionSummary summary,
    required String title,
    required int columnCount,
    required DateTime loadedAt,
  }) {
    sheet.appendRow([TextCellValue(title)]);

    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      CellIndex.indexByColumnRow(columnIndex: columnCount - 1, rowIndex: 0),
    );

    sheet.cell(CellIndex.indexByString('A1')).cellStyle = CellStyle(
      bold: true,
      fontSize: 18,
      fontColorHex: ExcelColor.fromHexString('#244C3A'),
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
    );

    sheet.setRowHeight(0, 32);

    final scopeLabel = summary.isUnshipped
        ? '전체 미출고'
        : '날짜별 집계: ${summary.date}';

    sheet.appendRow([
      TextCellValue(
        '$scopeLabel | '
        '주문 ${summary.totalOrderCount}건 | '
        '전체 수량 ${summary.quantities.totalQuantity}개',
      ),
    ]);

    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
      CellIndex.indexByColumnRow(columnIndex: columnCount - 1, rowIndex: 1),
    );

    final loadedDate =
        '${loadedAt.year}-'
        '${loadedAt.month.toString().padLeft(2, '0')}-'
        '${loadedAt.day.toString().padLeft(2, '0')}';

    final loadedTime =
        '${loadedAt.hour.toString().padLeft(2, '0')}:'
        '${loadedAt.minute.toString().padLeft(2, '0')}:'
        '${loadedAt.second.toString().padLeft(2, '0')}';

    sheet.appendRow([TextCellValue('데이터 조회 시각: $loadedDate $loadedTime')]);

    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2),
      CellIndex.indexByColumnRow(columnIndex: columnCount - 1, rowIndex: 2),
    );
  }

  // 153-12-12-6-2단계:
  // 주방 생산 집계 엑셀 시트 생성
  void _buildProductionKitchenSheet({
    required Sheet sheet,
    required ProductionSummary summary,
    required DateTime loadedAt,
  }) {
    const columnCount = 10;

    // 열 너비 설정
    const columnWidths = <double>[
      28, // 반찬 이름
      13, // 판매가격
      16, // 내용량
      10, // 일반 수량
      13, // 요청사항 포함 수량
      10, // 전체 수량
      12, // 입금확정
      14, // 입금확인 요청
      12, // 입금대기
      13, // 결제정보 미확인
    ];

    for (int col = 0; col < columnCount; col++) {
      sheet.setColumnWidth(col, columnWidths[col]);
    }

    // 제목 및 조회 기준
    _writeProductionExcelTitle(
      sheet: sheet,
      summary: summary,
      title: '젊은할미 주방 생산 집계표',
      columnCount: columnCount,
      loadedAt: loadedAt,
    );

    // 머리글
    sheet.appendRow([
      TextCellValue('반찬 이름'),
      TextCellValue('판매가격(원)'),
      TextCellValue('내용량'),
      TextCellValue('일반 수량'),
      TextCellValue('요청사항 포함'),
      TextCellValue('전체 수량'),
      TextCellValue('입금확정'),
      TextCellValue('입금확인 요청'),
      TextCellValue('입금대기'),
      TextCellValue('결제정보 미확인'),
    ]);

    _applyProductionExcelHeader(sheet, sheet.maxRows - 1, columnCount);

    sheet.setRowHeight(sheet.maxRows - 1, 30);

    // 화면과 동일하게 반찬 이름순 정렬
    final products = summary.products.toList()
      ..sort((a, b) => a.productName.compareTo(b.productName));

    for (final product in products) {
      // 판매 옵션 가격 및 내용량순 정렬
      final options = product.options.toList()
        ..sort((a, b) {
          final priceCompare = a.price.compareTo(b.price);

          if (priceCompare != 0) {
            return priceCompare;
          }

          final weightCompare = (a.netWeight ?? '').compareTo(
            b.netWeight ?? '',
          );

          if (weightCompare != 0) {
            return weightCompare;
          }

          return (a.productOptionId ?? 0).compareTo(b.productOptionId ?? 0);
        });

      for (final option in options) {
        final quantities = option.quantities;

        // 판매 옵션별 생산 수량 기록
        sheet.appendRow([
          TextCellValue(product.productName),
          IntCellValue(option.price),
          TextCellValue(option.netWeight ?? '정보 없음'),
          IntCellValue(quantities.normalQuantity),
          IntCellValue(quantities.memoQuantity),
          IntCellValue(quantities.totalQuantity),
          IntCellValue(quantities.paidQuantity),
          IntCellValue(quantities.notifiedQuantity),
          IntCellValue(quantities.waitingQuantity),
          IntCellValue(quantities.unknownPaymentQuantity),
        ]);

        final rowIndex = sheet.maxRows - 1;

        for (int col = 0; col < columnCount; col++) {
          final numeric = col == 1 || col >= 3;

          final highlight =
              (col == 4 && quantities.memoQuantity > 0) || col == 5;

          sheet
              .cell(
                CellIndex.indexByColumnRow(
                  columnIndex: col,
                  rowIndex: rowIndex,
                ),
              )
              .cellStyle = _productionExcelBodyStyle(
            numeric: numeric,
            highlight: highlight,
          );
        }

        sheet.setRowHeight(rowIndex, 25);
      }
    }

    // 전체 합계
    final total = summary.quantities;

    sheet.appendRow([
      TextCellValue('전체 합계'),
      TextCellValue(''),
      TextCellValue(''),
      IntCellValue(total.normalQuantity),
      IntCellValue(total.memoQuantity),
      IntCellValue(total.totalQuantity),
      IntCellValue(total.paidQuantity),
      IntCellValue(total.notifiedQuantity),
      IntCellValue(total.waitingQuantity),
      IntCellValue(total.unknownPaymentQuantity),
    ]);

    final totalRowIndex = sheet.maxRows - 1;

    for (int col = 0; col < columnCount; col++) {
      sheet
          .cell(
            CellIndex.indexByColumnRow(
              columnIndex: col,
              rowIndex: totalRowIndex,
            ),
          )
          .cellStyle = _productionExcelBodyStyle(
        numeric: col >= 3,
        total: true,
      );
    }

    sheet.setRowHeight(totalRowIndex, 28);

    // 주방 생산 및 출고 시 주의사항
    final notes = <String>[
      '전체 수량에는 입금대기 및 입금확인 요청 주문도 포함됩니다.',
      '요청사항 포함 수량은 개별 요청사항이 작성된 주문 품목의 수량입니다.',
      '개별 요청 내용은 요청사항 정리 시트를 확인해 주세요.',
      '내용량 정보 없음은 과거 주문에 저장된 정보가 없는 경우입니다.',
      '실제 출고 전 반드시 입금상태와 주문상태를 확인해 주세요.',
    ];

    for (final note in notes) {
      sheet.appendRow([TextCellValue(note)]);

      final rowIndex = sheet.maxRows - 1;

      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex),
        CellIndex.indexByColumnRow(
          columnIndex: columnCount - 1,
          rowIndex: rowIndex,
        ),
      );

      sheet.setRowHeight(rowIndex, 22);
    }
  }

  // 153-12-12-7-1단계:
  // 고객별 포장표 엑셀 시트 생성
  void _buildProductionPackingSheet({
    required Sheet sheet,
    required ProductionSummary summary,
    required DateTime loadedAt,
  }) {
    const columnCount = 14;

    const columnWidths = <double>[
      12, // 주문번호
      23, // 주문일시
      20, // 회원명
      20, // 받는 분
      17, // 입금상태
      15, // 주문상태
      28, // 반찬 이름
      13, // 판매가격
      16, // 내용량
      10, // 수량
      38, // 개별 요청사항
      38, // 전체 주문 요청사항
      12, // 포장 확인
      20, // 작업자 메모
    ];

    for (int col = 0; col < columnCount; col++) {
      sheet.setColumnWidth(col, columnWidths[col]);
    }

    _writeProductionExcelTitle(
      sheet: sheet,
      summary: summary,
      title: '젊은할미 고객별 포장표',
      columnCount: columnCount,
      loadedAt: loadedAt,
    );

    sheet.appendRow([
      TextCellValue('주문번호'),
      TextCellValue('주문일시'),
      TextCellValue('회원명'),
      TextCellValue('받는 분'),
      TextCellValue('입금상태'),
      TextCellValue('주문상태'),
      TextCellValue('반찬 이름'),
      TextCellValue('판매가격(원)'),
      TextCellValue('내용량'),
      TextCellValue('수량'),
      TextCellValue('개별 요청사항'),
      TextCellValue('전체 주문 요청사항'),
      TextCellValue('포장 확인'),
      TextCellValue('작업자 메모'),
    ]);

    _applyProductionExcelHeader(sheet, sheet.maxRows - 1, columnCount);

    sheet.setRowHeight(sheet.maxRows - 1, 30);

    // 화면과 동일한 서버 주문 목록 사용
    for (final order in summary.packingOrders) {
      int orderTotalQuantity = 0;

      for (final item in order.items) {
        orderTotalQuantity += item.quantity;

        final itemMemo = item.itemMemo?.trim() ?? '';

        final orderMemo = order.orderMemo?.trim() ?? '';

        sheet.appendRow([
          IntCellValue(order.orderId),
          TextCellValue(order.orderDate?.replaceFirst('T', ' ') ?? ''),
          TextCellValue(order.memberName ?? ''),
          TextCellValue(order.recipientName ?? ''),
          TextCellValue(_productionPaymentLabel(order.paymentStatus)),
          TextCellValue(order.orderStatus ?? '주문상태 미확인'),
          TextCellValue(item.productName),
          IntCellValue(item.price),
          TextCellValue(item.netWeight ?? '정보 없음'),
          IntCellValue(item.quantity),
          TextCellValue(itemMemo),
          TextCellValue(orderMemo),
          TextCellValue('□'),
          TextCellValue(''),
        ]);

        final rowIndex = sheet.maxRows - 1;

        for (int col = 0; col < columnCount; col++) {
          final numeric = col == 0 || col == 7 || col == 9;

          final highlight =
              col == 9 ||
              (col == 10 && itemMemo.isNotEmpty) ||
              (col == 11 && orderMemo.isNotEmpty);

          sheet
              .cell(
                CellIndex.indexByColumnRow(
                  columnIndex: col,
                  rowIndex: rowIndex,
                ),
              )
              .cellStyle = _productionExcelBodyStyle(
            numeric: numeric,
            highlight: highlight,
          );
        }

        // 긴 요청사항이 잘리지 않도록 행 높이 확보
        final memoLength = itemMemo.length > orderMemo.length
            ? itemMemo.length
            : orderMemo.length;

        final rowHeight = memoLength > 100
            ? 120.0
            : memoLength > 50
            ? 80.0
            : memoLength > 20
            ? 50.0
            : 30.0;

        sheet.setRowHeight(rowIndex, rowHeight);
      }

      // 주문번호별 소계
      sheet.appendRow([
        TextCellValue('주문 #${order.orderId} 소계'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        IntCellValue(orderTotalQuantity),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
      ]);

      final subtotalRow = sheet.maxRows - 1;

      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: subtotalRow),
        CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: subtotalRow),
      );

      for (int col = 0; col < columnCount; col++) {
        sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: col,
                rowIndex: subtotalRow,
              ),
            )
            .cellStyle = _productionExcelBodyStyle(
          numeric: col == 9,
          total: true,
        );
      }

      sheet.setRowHeight(subtotalRow, 25);
    }

    // 전체 포장 수량 합계
    sheet.appendRow([
      TextCellValue('전체 포장 수량 합계'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      IntCellValue(summary.quantities.totalQuantity),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
    ]);

    final totalRow = sheet.maxRows - 1;

    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRow),
      CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: totalRow),
    );

    for (int col = 0; col < columnCount; col++) {
      sheet
          .cell(
            CellIndex.indexByColumnRow(columnIndex: col, rowIndex: totalRow),
          )
          .cellStyle = _productionExcelBodyStyle(
        numeric: col == 9,
        total: true,
      );
    }

    sheet.setRowHeight(totalRow, 28);

    final notes = <String>[
      '같은 고객이라도 주문번호가 다르면 별도 주문으로 구분합니다.',
      '포장 확인란은 작업자 확인용이며 서버 주문상태를 변경하지 않습니다.',
      '전체 주문 요청사항은 누락 방지를 위해 해당 주문의 각 품목에 반복 표시합니다.',
      '소계와 전체 합계는 품목 수량과 중복 합산하지 마세요.',
      '실제 출고 전 입금상태와 주문상태를 다시 확인해 주세요.',
    ];

    for (final note in notes) {
      sheet.appendRow([TextCellValue(note)]);

      final rowIndex = sheet.maxRows - 1;

      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex),
        CellIndex.indexByColumnRow(
          columnIndex: columnCount - 1,
          rowIndex: rowIndex,
        ),
      );

      sheet.setRowHeight(rowIndex, 22);
    }
  }

  // 153-12-12-7-2단계:
  // 개별 및 전체 주문 요청사항 엑셀 시트 생성
  void _buildProductionMemoSheet({
    required Sheet sheet,
    required ProductionSummary summary,
    required DateTime loadedAt,
  }) {
    const columnCount = 12;

    const columnWidths = <double>[
      14, // 요청 구분
      12, // 주문번호
      20, // 회원명
      20, // 받는 분
      28, // 반찬 이름
      13, // 판매가격
      16, // 내용량
      10, // 주문 수량
      17, // 입금상태
      15, // 주문상태
      55, // 요청사항
      12, // 작업 확인
    ];

    for (int col = 0; col < columnCount; col++) {
      sheet.setColumnWidth(col, columnWidths[col]);
    }

    _writeProductionExcelTitle(
      sheet: sheet,
      summary: summary,
      title: '젊은할미 요청사항 정리표',
      columnCount: columnCount,
      loadedAt: loadedAt,
    );

    sheet.appendRow([
      TextCellValue('요청 구분'),
      TextCellValue('주문번호'),
      TextCellValue('회원명'),
      TextCellValue('받는 분'),
      TextCellValue('반찬 이름'),
      TextCellValue('판매가격(원)'),
      TextCellValue('내용량'),
      TextCellValue('주문 수량'),
      TextCellValue('입금상태'),
      TextCellValue('주문상태'),
      TextCellValue('요청사항'),
      TextCellValue('작업 확인'),
    ]);

    _applyProductionExcelHeader(sheet, sheet.maxRows - 1, columnCount);

    sheet.setRowHeight(sheet.maxRows - 1, 30);

    int itemMemoCount = 0;
    int itemMemoQuantity = 0;
    int orderMemoCount = 0;

    // 개별 요청사항부터 기록
    for (final order in summary.packingOrders) {
      for (final item in order.items) {
        final memo = item.itemMemo?.trim() ?? '';

        if (memo.isEmpty) {
          continue;
        }

        itemMemoCount++;
        itemMemoQuantity += item.quantity;

        sheet.appendRow([
          TextCellValue('개별 요청'),
          IntCellValue(order.orderId),
          TextCellValue(order.memberName ?? ''),
          TextCellValue(order.recipientName ?? ''),
          TextCellValue(item.productName),
          IntCellValue(item.price),
          TextCellValue(item.netWeight ?? '정보 없음'),
          IntCellValue(item.quantity),
          TextCellValue(_productionPaymentLabel(order.paymentStatus)),
          TextCellValue(order.orderStatus ?? '주문상태 미확인'),
          TextCellValue(memo),
          TextCellValue('□'),
        ]);

        _applyProductionMemoExcelRow(
          sheet: sheet,
          rowIndex: sheet.maxRows - 1,
          columnCount: columnCount,
          memo: memo,
        );
      }
    }

    // 전체 주문 요청사항은 주문당 한 번만 기록
    for (final order in summary.packingOrders) {
      final memo = order.orderMemo?.trim() ?? '';

      if (memo.isEmpty) {
        continue;
      }

      orderMemoCount++;

      sheet.appendRow([
        TextCellValue('전체 주문 요청'),
        IntCellValue(order.orderId),
        TextCellValue(order.memberName ?? ''),
        TextCellValue(order.recipientName ?? ''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(_productionPaymentLabel(order.paymentStatus)),
        TextCellValue(order.orderStatus ?? '주문상태 미확인'),
        TextCellValue(memo),
        TextCellValue('□'),
      ]);

      _applyProductionMemoExcelRow(
        sheet: sheet,
        rowIndex: sheet.maxRows - 1,
        columnCount: columnCount,
        memo: memo,
      );
    }

    // 서버 집계와 개별 요청사항 수량 일치 확인
    if (itemMemoQuantity != summary.quantities.memoQuantity) {
      throw StateError(
        '개별 요청사항 집계 수량이 일치하지 않습니다. '
        '다시 조회한 후 저장해 주세요.',
      );
    }

    // 요청사항이 없는 경우
    if (itemMemoCount == 0 && orderMemoCount == 0) {
      sheet.appendRow([TextCellValue('작성된 요청사항이 없습니다.')]);

      final rowIndex = sheet.maxRows - 1;

      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex),
        CellIndex.indexByColumnRow(
          columnIndex: columnCount - 1,
          rowIndex: rowIndex,
        ),
      );

      sheet.setRowHeight(rowIndex, 28);
    }

    final summaryNotes = <String>[
      '개별 요청사항: $itemMemoCount건',
      '개별 요청사항 포함 품목 수량: $itemMemoQuantity개',
      '전체 주문 요청사항: $orderMemoCount건',
      '요청사항 수량은 해당 주문 품목의 주문 수량이며 실제 포장 용기 수량이 아닙니다.',
      '전체 주문 요청사항은 특정 반찬 수량에 포함하지 않습니다.',
      '작업 확인란은 작업자 확인용입니다.',
      '실제 출고 전 입금상태와 주문상태를 확인해 주세요.',
    ];

    for (final note in summaryNotes) {
      sheet.appendRow([TextCellValue(note)]);

      final rowIndex = sheet.maxRows - 1;

      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex),
        CellIndex.indexByColumnRow(
          columnIndex: columnCount - 1,
          rowIndex: rowIndex,
        ),
      );

      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
          .cellStyle = CellStyle(
        bold: true,
        fontSize: 11,
        fontColorHex: ExcelColor.fromHexString('#244C3A'),
        verticalAlign: VerticalAlign.Center,
        textWrapping: TextWrapping.WrapText,
      );

      sheet.setRowHeight(rowIndex, 25);
    }
  }

  // 요청사항 시트 행별 공통 스타일
  void _applyProductionMemoExcelRow({
    required Sheet sheet,
    required int rowIndex,
    required int columnCount,
    required String memo,
  }) {
    for (int col = 0; col < columnCount; col++) {
      final numeric = col == 1 || col == 5 || col == 7;

      sheet
          .cell(
            CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
          )
          .cellStyle = _productionExcelBodyStyle(
        numeric: numeric,
        highlight: col == 10,
      );
    }

    final rowHeight = memo.length > 100
        ? 100.0
        : memo.length > 50
        ? 65.0
        : memo.length > 25
        ? 45.0
        : 30.0;

    sheet.setRowHeight(rowIndex, rowHeight);
  }

  // 153-12-13-2단계:
  // 153-12-13-2단계:
  // 주문자 라벨 출력 프로그램 연동용 시트
  void _buildProductionLabelSheet({
    required Sheet sheet,
    required ProductionSummary summary,
  }) {
    const columnCount = 4;

    const columnWidths = <double>[
      22, // 주문자
      30, // 반찬명
      15, // 가격
      10, // 수량
    ];

    for (int col = 0; col < columnCount; col++) {
      sheet.setColumnWidth(col, columnWidths[col]);
    }

    // 라벨 프로그램 연동 필드
    sheet.appendRow([
      TextCellValue('주문자'),
      TextCellValue('반찬명'),
      TextCellValue('가격'),
      TextCellValue('수량'),
    ]);

    _applyProductionExcelHeader(sheet, 0, columnCount);

    sheet.setRowHeight(0, 28);

    int labelCount = 0;

    for (final order in summary.packingOrders) {
      final recipientName = order.recipientName?.trim() ?? '';

      if (recipientName.isEmpty) {
        throw StateError(
          '주문 #${order.orderId}의 받는 분 정보가 없습니다. '
          '주문정보를 확인해 주세요.',
        );
      }

      for (final item in order.items) {
        if (item.quantity <= 0 || item.price <= 0) {
          throw StateError(
            '주문 #${order.orderId}의 '
            '상품 가격 또는 수량이 올바르지 않습니다.',
          );
        }

        // 주문 수량만큼 라벨 데이터 생성
        for (int i = 0; i < item.quantity; i++) {
          sheet.appendRow([
            TextCellValue(recipientName),
            TextCellValue(item.productName),
            IntCellValue(item.price),
            IntCellValue(1),
          ]);

          final rowIndex = sheet.maxRows - 1;

          for (int col = 0; col < columnCount; col++) {
            sheet
                .cell(
                  CellIndex.indexByColumnRow(
                    columnIndex: col,
                    rowIndex: rowIndex,
                  ),
                )
                .cellStyle = _productionExcelBodyStyle(
              numeric: col >= 2,
            );
          }

          sheet.setRowHeight(rowIndex, 25);

          labelCount++;
        }
      }
    }

    // 전체 생산 수량과 라벨 출력 수량 비교
    if (labelCount != summary.quantities.totalQuantity) {
      throw StateError(
        '생산 집계 수량과 주문자 라벨 수량이 '
        '일치하지 않습니다.',
      );
    }

    // 머리글 포함 실제 행 수 검증
    if (sheet.maxRows != labelCount + 1) {
      throw StateError(
        '주문자 라벨 데이터 행 수가 '
        '일치하지 않습니다.',
      );
    }

    debugPrint('주문자 라벨 시트 생성 완료: $labelCount장');
  }

  // 153-12-12-8-1단계:
  // 현재 조회된 생산 집계 데이터로 엑셀 저장
  Future<void> _exportExcel() async {
    if (!mounted || !_canExportProduction) {
      return;
    }

    final summary = _productionSummary;
    final loadedAt = _lastLoadedAt;

    if (summary == null || loadedAt == null) {
      return;
    }

    setState(() {
      _isExporting = true;
    });

    try {
      // 현재 조회된 데이터의 일관성 검증
      final quantities = summary.quantities;

      final productQuantity = summary.products.fold<int>(
        0,
        (sum, product) => sum + product.quantities.totalQuantity,
      );

      final optionQuantity = summary.products.fold<int>(
        0,
        (sum, product) =>
            sum +
            product.options.fold<int>(
              0,
              (optionSum, option) =>
                  optionSum + option.quantities.totalQuantity,
            ),
      );

      final packingQuantity = summary.packingOrders.fold<int>(
        0,
        (sum, order) =>
            sum +
            order.items.fold<int>(
              0,
              (itemSum, item) => itemSum + item.quantity,
            ),
      );

      final paymentQuantity =
          quantities.paidQuantity +
          quantities.notifiedQuantity +
          quantities.waitingQuantity +
          quantities.unknownPaymentQuantity;

      final memoClassificationQuantity =
          quantities.normalQuantity + quantities.memoQuantity;

      if (productQuantity != quantities.totalQuantity ||
          optionQuantity != quantities.totalQuantity ||
          packingQuantity != quantities.totalQuantity ||
          paymentQuantity != quantities.totalQuantity ||
          memoClassificationQuantity != quantities.totalQuantity ||
          summary.packingOrders.length != summary.totalOrderCount) {
        throw StateError(
          '생산 집계 수량이 일치하지 않습니다. '
          '새로고침 후 다시 저장해 주세요.',
        );
      }

      // 신규 엑셀 생성
      final excel = Excel.createExcel();

      // 기본 시트를 주방 생산 집계 시트로 변경
      excel.rename('Sheet1', '주방 생산 집계');

      final kitchenSheet = excel['주방 생산 집계'];

      final packingSheet = excel['고객별 포장표'];

      final memoSheet = excel['요청사항 정리'];

      // 153-12-13-3단계: 라벨 연동 시트 추가
      final labelSheet = excel['주문자 라벨'];

      // 세 시트 모두 동일한 조회 데이터 사용
      _buildProductionKitchenSheet(
        sheet: kitchenSheet,
        summary: summary,
        loadedAt: loadedAt,
      );

      _buildProductionPackingSheet(
        sheet: packingSheet,
        summary: summary,
        loadedAt: loadedAt,
      );

      _buildProductionMemoSheet(
        sheet: memoSheet,
        summary: summary,
        loadedAt: loadedAt,
      );

      // 주문 수량별 라벨 연동 데이터 생성
      _buildProductionLabelSheet(sheet: labelSheet, summary: summary);

      // 엑셀을 열었을 때 주방 생산 집계부터 표시
      excel.setDefaultSheet('주방 생산 집계');

      final bytes = excel.encode();

      if (bytes == null || bytes.isEmpty) {
        throw StateError('생산 집계 엑셀 파일 생성에 실패했습니다.');
      }

      // 조회 시각 기준 파일명 생성
      final loadedDate =
          '${loadedAt.year}-'
          '${loadedAt.month.toString().padLeft(2, '0')}-'
          '${loadedAt.day.toString().padLeft(2, '0')}';

      final loadedTime =
          '${loadedAt.hour.toString().padLeft(2, '0')}'
          '${loadedAt.minute.toString().padLeft(2, '0')}'
          '${loadedAt.second.toString().padLeft(2, '0')}';

      final scopeName = summary.isUnshipped ? '전체미출고' : '날짜별_${summary.date}';

      final fileName =
          '할미샵_생산집계_'
          '${scopeName}_${loadedDate}_$loadedTime';

      String? savedPath;

      if (kIsWeb) {
        // 크롬: 자동 다운로드
        savedPath = await FileSaver.instance.saveFile(
          name: fileName,
          bytes: Uint8List.fromList(bytes),
          fileExtension: 'xlsx',
          mimeType: MimeType.microsoftExcel,
        );
      } else {
        // 갤럭시: 저장 위치 선택
        savedPath = await FileSaver.instance.saveAs(
          name: fileName,
          bytes: Uint8List.fromList(bytes),
          fileExtension: 'xlsx',
          mimeType: MimeType.microsoftExcel,
        );

        // 사용자 저장 취소
        if (savedPath == null) {
          if (!mounted) {
            return;
          }

          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('생산 집계 엑셀 저장을 취소했습니다.')));

          return;
        }
      }

      if (!mounted) {
        return;
      }

      debugPrint('생산 집계 엑셀 저장 결과: $savedPath');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kIsWeb ? '생산 집계 엑셀 다운로드를 요청했습니다.' : '생산 집계 엑셀을 저장했습니다.',
          ),
        ),
      );
    } catch (e) {
      debugPrint('생산 집계 엑셀 저장 오류: $e');

      if (!mounted) {
        return;
      }

      final message = e is StateError
          ? e.message.toString()
          : '생산 집계 엑셀 저장에 실패했습니다. '
                '다시 시도해 주세요.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  // 한진택배 송장 업로드용 엑셀 생성
  Future<void> _exportHanjinExcel() async {
    if (!mounted || _isBusy || _isUnshipped || !_canExportProduction) {
      return;
    }

    try {
      setState(() {
        _isExporting = true;
      });
      // 선택한 날짜의 주문 가져오기
      final allOrders = await _fetchOrdersForExcel();
      final orders = _filterOrdersForExcel(allOrders);

      if (orders.isEmpty) {
        throw Exception('선택한 날짜에 출력할 주문이 없습니다.');
      }

      // 한진택배 전용 엑셀 생성
      final excel = Excel.createExcel();
      final hanjinSheet = excel['Sheet1'];

      // 한진택배 원본 양식의 1행 필드명 (순서 변경 금지)
      hanjinSheet.appendRow([
        TextCellValue('받으시는 분'),
        TextCellValue('받으시는 분 전화'),
        TextCellValue('받는분담당자'),
        TextCellValue('받는분핸드폰'),
        TextCellValue('받는분우편번호'),
        TextCellValue('받는분총주소'),
        TextCellValue('수량'),
        TextCellValue('품목명'),
        TextCellValue('운임Type'),
        TextCellValue('지불조건'),
        TextCellValue('출고번호'),
        TextCellValue('특기사항'),
        TextCellValue('메모1'),
        TextCellValue('메모2'),
        TextCellValue('메모3'),
        TextCellValue('메모4'),
      ]);

      // 2행부터 한진택배 실제 수령인 정보 입력
      for (final order in orders) {
        final receiverName = order['recipientName']?.toString().trim() ?? '';

        final receiverPhone = order['recipientPhone']?.toString().trim() ?? '';

        final receiverPostalCode = order['postalCode']?.toString().trim() ?? '';

        final receiverAddress =
            order['deliveryAddress']?.toString().trim() ?? '';

        // 필수 배송정보 누락 방지
        if (receiverName.isEmpty ||
            receiverPhone.isEmpty ||
            receiverAddress.isEmpty) {
          throw Exception(
            '주문번호 ${order['id']}: '
            '받는 사람 이름, 전화번호 또는 주소가 없습니다.',
          );
        }

        // 우편번호가 입력된 경우 형식 검증
        if (receiverPostalCode.isNotEmpty &&
            !RegExp(r'^[0-9]{5}$').hasMatch(receiverPostalCode)) {
          throw Exception(
            '주문번호 ${order['id']}: '
            '우편번호를 확인해 주세요.',
          );
        }

        hanjinSheet.appendRow([
          TextCellValue(receiverName), // A: 받으시는 분
          TextCellValue(receiverPhone), // B: 받으시는 분 전화
          TextCellValue(''), // C
          TextCellValue(''), // D
          TextCellValue(receiverPostalCode), // E: 받는분우편번호
          TextCellValue(receiverAddress), // F: 받는분총주소
          TextCellValue(''), // G
          TextCellValue(''), // H
          TextCellValue(''), // I
          TextCellValue(''), // J
          TextCellValue(''), // K
          TextCellValue(''), // L
          TextCellValue(''), // M
          TextCellValue(''), // N
          TextCellValue(''), // O
          TextCellValue(''), // P
        ]);
      }

      // 한진택배 엑셀 파일 저장
      final bytes = excel.encode();

      if (bytes == null) {
        throw Exception('한진택배 엑셀 파일 생성에 실패했습니다.');
      }

      String? savedPath;

      if (kIsWeb) {
        // 크롬: 기존처럼 자동 다운로드
        savedPath = await FileSaver.instance.saveFile(
          name: '할미샵_한진택배_$_dateString',
          bytes: Uint8List.fromList(bytes),
          fileExtension: 'xlsx',
          mimeType: MimeType.microsoftExcel,
        );
      } else {
        // 갤럭시: 저장 위치 선택 창 열기
        savedPath = await FileSaver.instance.saveAs(
          name: '할미샵_한진택배_$_dateString',
          bytes: Uint8List.fromList(bytes),
          fileExtension: 'xlsx',
          mimeType: MimeType.microsoftExcel,
        );

        // 저장을 취소한 경우
        if (savedPath == null) {
          if (!mounted) return;

          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('한진택배 엑셀 저장을 취소했습니다.')));
          return;
        }
      }

      debugPrint('📁 한진택배 엑셀 저장 결과: $savedPath');

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('한진택배 엑셀 파일 저장이 완료되었습니다.')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('한진택배 엑셀 생성 실패: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  // 153-12-12-5-3단계: 날짜별 생산 집계 조회
  Future<void> _selectDate() async {
    if (!mounted || _isBusy) return;

    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );

    // 화면 종료 및 중복 처리 보호
    if (!mounted || picked == null || _isBusy) {
      return;
    }

    setState(() {
      _selectedDate = picked;
      _scope = 'DAILY';
    });

    await _loadSummary();
  }

  // 153-12-12-5-4단계:
  // 전체 미출고 및 날짜별 생산 집계 선택
  Widget _buildProductionScopeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildScopeButton(
                label: '전체 미출고',
                scope: 'UNSHIPPED',
                icon: Icons.inventory_2_outlined,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildScopeButton(
                label: '날짜별 집계',
                scope: 'DAILY',
                icon: Icons.calendar_month,
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        if (_isUnshipped)
          const Text(
            '주문 날짜와 관계없이 아직 출고하지 않은 주문을 집계합니다.',
            style: TextStyle(fontSize: 13, color: Colors.black54),
          )
        else
          OutlinedButton.icon(
            onPressed: _isBusy ? null : _selectDate,
            icon: const Icon(Icons.calendar_month),
            label: Text('집계 날짜: $_dateString'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF244C3A),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),

        if (!_isUnshipped)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '선택한 날짜의 주문을 집계합니다. '
              '배송중·배송완료 주문도 포함됩니다.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),

        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: Text(
                _lastLoadedAt == null
                    ? '정상 조회 기록 없음'
                    : '마지막 조회: '
                          '${_formatProductionTime(_lastLoadedAt!)}',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
            TextButton.icon(
              onPressed: _isBusy ? null : _loadSummary,
              icon: const Icon(Icons.refresh, size: 19),
              label: const Text('새로고침'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF244C3A),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildScopeButton({
    required String label,
    required String scope,
    required IconData icon,
  }) {
    final selected = _scope == scope;

    return ElevatedButton.icon(
      onPressed: _isBusy ? null : () => _changeScope(scope),
      icon: Icon(icon, size: 19),
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
      ),
      style: ElevatedButton.styleFrom(
        elevation: 0,
        backgroundColor: selected ? const Color(0xFF244C3A) : Colors.white,
        foregroundColor: selected ? Colors.white : const Color(0xFF244C3A),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0xFF244C3A)),
        ),
      ),
    );
  }

  String _formatProductionTime(DateTime dateTime) {
    final month = dateTime.month.toString().padLeft(2, '0');
    final day = dateTime.day.toString().padLeft(2, '0');
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    final second = dateTime.second.toString().padLeft(2, '0');

    return '$month/$day $hour:$minute:$second';
  }

  // 153-12-12-5-5단계:
  // 전체 생산 수량 및 입금상태별 집계
  Widget _buildProductionOverview(ProductionSummary summary) {
    final quantities = summary.quantities;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F0E7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '전체 생산 집계',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF244C3A),
            ),
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _buildOverviewMetric(
                  '주문',
                  '${summary.totalOrderCount}건',
                ),
              ),
              Expanded(
                child: _buildOverviewMetric(
                  '반찬',
                  '${summary.totalProductCount}종',
                ),
              ),
              Expanded(
                child: _buildOverviewMetric(
                  '판매 옵션',
                  '${summary.totalOptionCount}종',
                ),
              ),
            ],
          ),

          const Divider(height: 26),

          Row(
            children: [
              const Expanded(
                child: Text(
                  '전체 주문 수량',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${quantities.totalQuantity}개',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF244C3A),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          _buildPaymentQuantityChips(quantities),

          const Divider(height: 26),

          _buildMemoQuantityRow(quantities),

          const SizedBox(height: 10),

          const Text(
            '입금대기 및 입금확인 요청 수량도 포함됩니다. '
            '실제 출고 전 입금상태를 확인해 주세요.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewMetric(String label, String value) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: Color(0xFF244C3A),
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentQuantityChips(ProductionQuantitySummary quantities) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _buildQuantityChip(
          '입금확정',
          quantities.paidQuantity,
          Colors.green.shade800,
          Colors.green.shade50,
        ),
        _buildQuantityChip(
          '입금확인 요청',
          quantities.notifiedQuantity,
          Colors.orange.shade900,
          Colors.orange.shade50,
        ),
        _buildQuantityChip(
          '입금대기',
          quantities.waitingQuantity,
          Colors.red.shade700,
          Colors.red.shade50,
        ),
        if (quantities.unknownPaymentQuantity > 0)
          _buildQuantityChip(
            '결제정보 미확인',
            quantities.unknownPaymentQuantity,
            Colors.grey.shade800,
            Colors.grey.shade200,
          ),
      ],
    );
  }

  Widget _buildQuantityChip(
    String label,
    int quantity,
    Color foreground,
    Color background,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label $quantity개',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: foreground,
        ),
      ),
    );
  }

  Widget _buildMemoQuantityRow(ProductionQuantitySummary quantities) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        _buildQuantityChip(
          '일반',
          quantities.normalQuantity,
          const Color(0xFF244C3A),
          Colors.white,
        ),
        _buildQuantityChip(
          '요청사항 포함',
          quantities.memoQuantity,
          Colors.orange.shade900,
          const Color(0xFFFFF0D5),
        ),
      ],
    );
  }

  // 153-12-12-5-6단계:
  // 반찬별 생산 집계 카드
  Widget _buildProductionProductCard(ProductionProductSummary product) {
    // 서버 원본 목록은 변경하지 않고
    // 화면 표시용 목록만 가격순으로 정렬
    final options = product.options.toList()
      ..sort((a, b) {
        final priceCompare = a.price.compareTo(b.price);

        if (priceCompare != 0) {
          return priceCompare;
        }

        final weightCompare = (a.netWeight ?? '').compareTo(b.netWeight ?? '');

        if (weightCompare != 0) {
          return weightCompare;
        }

        return (a.productOptionId ?? 0).compareTo(b.productOptionId ?? 0);
      });

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E5DE)),
      ),
      child: ExpansionTile(
        key: ValueKey(
          '$_summaryRequestId-'
          '${product.productId}-${product.productName}',
        ),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        iconColor: const Color(0xFF244C3A),
        collapsedIconColor: const Color(0xFF244C3A),

        title: Row(
          children: [
            Expanded(
              child: Text(
                product.productName,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF244C3A),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${product.quantities.totalQuantity}개',
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
                color: Color(0xFF244C3A),
              ),
            ),
          ],
        ),

        subtitle: Padding(
          padding: const EdgeInsets.only(top: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '판매 옵션 ${options.length}종',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 6),
              _buildPaymentQuantityChips(product.quantities),
              const SizedBox(height: 6),
              _buildMemoQuantityRow(product.quantities),
            ],
          ),
        ),

        children: options.map(_buildProductionOptionCard).toList(),
      ),
    );
  }

  // 판매 옵션별 상세 생산 수량
  Widget _buildProductionOptionCard(ProductionOptionSummary option) {
    final quantities = option.quantities;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F4E9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_formatProductionPrice(option.price)}원'
                      ' / ${option.netWeight ?? '내용량 정보 없음'}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF244C3A),
                      ),
                    ),

                    if (option.legacyOption)
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Text(
                          '과거 주문 · 판매 옵션 정보 일부 없음',
                          style: TextStyle(fontSize: 11, color: Colors.black54),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              Text(
                '${quantities.totalQuantity}개',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF244C3A),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          _buildPaymentQuantityChips(quantities),

          const SizedBox(height: 8),

          _buildMemoQuantityRow(quantities),

          // 판매 옵션별 개별 요청사항 표시
          _buildProductionItemMemos(option.itemMemos),
        ],
      ),
    );
  }

  // 판매 옵션 가격 천 단위 표시
  String _formatProductionPrice(int price) {
    return price.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
  }

  // 153-12-12-5-7-1단계:
  // 입금상태 한글 표시
  String _productionPaymentLabel(String? status) {
    switch (status) {
      case 'PAID':
        return '입금확정';
      case 'NOTIFIED':
        return '입금확인 요청';
      case 'WAITING':
        return '입금대기';
      default:
        return '결제정보 미확인';
    }
  }

  // 입금상태별 표시 색상
  Color _productionPaymentColor(String? status) {
    switch (status) {
      case 'PAID':
        return Colors.green.shade800;
      case 'NOTIFIED':
        return Colors.orange.shade900;
      case 'WAITING':
        return Colors.red.shade700;
      default:
        return Colors.grey.shade800;
    }
  }

  // 판매 옵션별 개별 요청사항 목록
  Widget _buildProductionItemMemos(List<ProductionItemMemoSummary> memos) {
    if (memos.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0D5),
        borderRadius: BorderRadius.circular(8),
        border: ui.Border.all(color: const Color(0xFFF3D49B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.assignment_outlined,
                size: 18,
                color: Colors.orange.shade900,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '개별 요청사항 ${memos.length}건',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.orange.shade900,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          ...memos.map((memo) {
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        '주문 #${memo.orderId}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '주문 수량 ${memo.quantity}개',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _productionPaymentLabel(memo.paymentStatus),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: _productionPaymentColor(memo.paymentStatus),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 5),

                  Text(
                    memo.itemMemo,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // 153-12-12-5-7-2단계:
  // 고객별 포장 주문 목록
  Widget _buildProductionPackingOrders(ProductionSummary summary) {
    if (summary.packingOrders.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: Text('포장할 주문이 없습니다.')),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '고객별 포장 정보 ${summary.packingOrders.length}건',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF244C3A),
          ),
        ),

        const SizedBox(height: 6),

        const Text(
          '주문번호별로 포장 품목과 요청사항을 확인해 주세요.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 12),

        ...summary.packingOrders.map(_buildProductionPackingOrderCard),
      ],
    );
  }

  // 고객별 개별 포장 주문 카드
  Widget _buildProductionPackingOrderCard(ProductionPackingOrder order) {
    final totalQuantity = order.items.fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );

    final memberName = order.memberName?.trim() ?? '';

    final recipientName = order.recipientName?.trim() ?? '';

    final displayName = memberName.isNotEmpty
        ? memberName
        : recipientName.isNotEmpty
        ? recipientName
        : '고객명 정보 없음';

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E5DE)),
      ),
      child: ExpansionTile(
        key: ValueKey('packing-$_summaryRequestId-${order.orderId}'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        iconColor: const Color(0xFF244C3A),
        collapsedIconColor: const Color(0xFF244C3A),

        title: Row(
          children: [
            Expanded(
              child: Text(
                displayName,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF244C3A),
                ),
              ),
            ),

            const SizedBox(width: 8),

            Text(
              '$totalQuantity개',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Color(0xFF244C3A),
              ),
            ),
          ],
        ),

        subtitle: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '주문 #${order.orderId}',
                style: const TextStyle(fontSize: 13),
              ),

              if (recipientName.isNotEmpty && recipientName != displayName)
                Text(
                  '받는 분: $recipientName',
                  style: const TextStyle(fontSize: 13),
                ),

              if (order.orderDate != null)
                Text(
                  order.orderDate!.replaceFirst('T', ' '),
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),

              const SizedBox(height: 6),

              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    _productionPaymentLabel(order.paymentStatus),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _productionPaymentColor(order.paymentStatus),
                    ),
                  ),

                  Text(
                    order.orderStatus ?? '주문상태 미확인',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF244C3A),
                    ),
                  ),
                ],
              ),

              if (order.orderMemo?.trim().isNotEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '전체 주문 요청사항 있음',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.orange.shade900,
                    ),
                  ),
                ),
            ],
          ),
        ),

        children: [
          // 전체 주문 요청사항
          if (order.orderMemo?.trim().isNotEmpty ?? false)
            _buildPackingMemoBox('전체 주문 요청사항', order.orderMemo!),

          // 고객이 주문한 반찬별 포장 품목
          ...order.items.map(_buildProductionPackingItem),
        ],
      ),
    );
  }

  // 153-12-12-5-7-3단계:
  // 고객별 포장 품목 상세 정보
  Widget _buildProductionPackingItem(ProductionPackingItem item) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F4E9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.productName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF244C3A),
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      '${_formatProductionPrice(item.price)}원'
                      ' / ${item.netWeight ?? '내용량 정보 없음'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black87,
                      ),
                    ),

                    if (item.productOptionId == null || item.netWeight == null)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          '과거 주문 · 판매 옵션 정보 일부 없음',
                          style: TextStyle(fontSize: 11, color: Colors.black54),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              Text(
                '${item.quantity}개',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF244C3A),
                ),
              ),
            ],
          ),

          if (item.itemMemo?.trim().isNotEmpty ?? false)
            _buildPackingMemoBox('개별 요청사항', item.itemMemo!),
        ],
      ),
    );
  }

  // 전체 주문 및 개별 요청사항 공통 표시
  Widget _buildPackingMemoBox(String title, String memo) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0D5),
        borderRadius: BorderRadius.circular(8),
        border: ui.Border.all(color: const Color(0xFFF3D49B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.orange.shade900,
            ),
          ),

          const SizedBox(height: 5),

          Text(
            memo,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  // 153-12-12-5-8-1단계:
  // 반찬별 생산 집계 / 고객별 포장 정보 전환
  Widget _buildProductionViewSelector() {
    return Row(
      children: [
        Expanded(
          child: _buildProductionViewButton(
            label: '반찬별 생산 집계',
            icon: Icons.restaurant_menu,
            showPacking: false,
          ),
        ),

        const SizedBox(width: 8),

        Expanded(
          child: _buildProductionViewButton(
            label: '고객별 포장 정보',
            icon: Icons.inventory_2_outlined,
            showPacking: true,
          ),
        ),
      ],
    );
  }

  Widget _buildProductionViewButton({
    required String label,
    required IconData icon,
    required bool showPacking,
  }) {
    final selected = _showPackingOrders == showPacking;

    return ElevatedButton.icon(
      onPressed: _isBusy
          ? null
          : () {
              setState(() {
                _showPackingOrders = showPacking;
              });
            },
      icon: Icon(icon, size: 18),
      label: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
      style: ElevatedButton.styleFrom(
        elevation: 0,
        backgroundColor: selected ? const Color(0xFF244C3A) : Colors.white,
        foregroundColor: selected ? Colors.white : const Color(0xFF244C3A),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0xFF244C3A)),
        ),
      ),
    );
  }

  // 153-12-12-5-8-2단계:
  // 생산 집계 및 한진택배 엑셀 버튼
  Widget _buildProductionExportButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton.icon(
          onPressed: _canExportProduction ? _exportExcel : null,
          icon: const Icon(Icons.file_download),
          label: const Text('생산 집계 엑셀 저장'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF244C3A),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),

        const SizedBox(height: 5),

        Text(
          _isExporting
              ? '엑셀 파일을 저장하고 있습니다...'
              : _canExportProduction
              ? '현재 조회된 생산 집계 정보를 저장합니다.'
              : '정상 조회된 주문이 있어야 저장할 수 있습니다.',
          style: const TextStyle(fontSize: 11, color: Colors.black54),
        ),

        const SizedBox(height: 10),

        ElevatedButton.icon(
          onPressed:
              _isBusy ||
                  _isUnshipped ||
                  _productionSummary == null ||
                  _errorMessage != null ||
                  _productionSummary!.totalOrderCount == 0
              ? null
              : _exportHanjinExcel,
          icon: const Icon(Icons.local_shipping),
          label: const Text('한진택배 송장 엑셀 저장'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue.shade700,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),

        const SizedBox(height: 5),

        Text(
          _isUnshipped
              ? '한진택배 송장은 날짜별 집계에서 저장할 수 있습니다.'
              : '한진택배 송장 기준 날짜: $_dateString',
          style: const TextStyle(fontSize: 11, color: Colors.black54),
        ),

        // 엑셀 저장 진행 상태
        if (_isExporting) ...[
          const SizedBox(height: 14),

          const LinearProgressIndicator(
            color: Color(0xFF244C3A),
            backgroundColor: Color(0xFFE0E5DE),
          ),

          const SizedBox(height: 8),

          const Text(
            '엑셀 저장이 끝날 때까지 기다려 주세요.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF244C3A)),
          ),
        ],
      ],
    );
  }

  // 153-12-12-5-8-3단계:
  // 조회 상태 및 생산 집계 결과 표시
  Widget _buildProductionResult() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 50),
        child: Center(
          child: Column(
            children: [
              CircularProgressIndicator(color: Color(0xFF244C3A)),
              SizedBox(height: 16),
              Text('생산 집계 정보를 불러오고 있어요...'),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(Icons.error_outline, color: Colors.red.shade700, size: 38),

            const SizedBox(height: 12),

            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.red.shade800),
            ),

            const SizedBox(height: 12),

            OutlinedButton.icon(
              onPressed: _isBusy ? null : _loadSummary,
              icon: const Icon(Icons.refresh),
              label: const Text('다시 조회하기'),
            ),
          ],
        ),
      );
    }

    final summary = _productionSummary;

    if (summary == null) {
      return const Padding(
        padding: EdgeInsets.all(30),
        child: Center(child: Text('생산 집계 정보가 없습니다.')),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildProductionOverview(summary),

        const SizedBox(height: 16),

        if (summary.totalOrderCount == 0)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.inventory_2_outlined,
                  size: 42,
                  color: Colors.black38,
                ),

                const SizedBox(height: 12),

                Text(
                  _isUnshipped ? '현재 미출고 주문이 없습니다.' : '선택한 날짜의 주문이 없습니다.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, color: Colors.black54),
                ),
              ],
            ),
          )
        else ...[
          _buildProductionViewSelector(),

          const SizedBox(height: 16),

          if (_showPackingOrders)
            _buildProductionPackingOrders(summary)
          else
            _buildProductionProducts(summary),
        ],
      ],
    );
  }

  // 반찬별 생산 집계 목록
  Widget _buildProductionProducts(ProductionSummary summary) {
    // 서버 원본 데이터는 유지하고
    // 화면 표시용 목록만 반찬 이름순으로 정렬
    final products = summary.products.toList()
      ..sort((a, b) => a.productName.compareTo(b.productName));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '반찬별 생산 수량',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF244C3A),
          ),
        ),

        const SizedBox(height: 6),

        const Text(
          '반찬을 누르면 판매 옵션별 수량과 '
          '개별 요청사항을 확인할 수 있습니다.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 12),

        ...products.map(_buildProductionProductCard),
      ],
    );
  }

  // 153-12-12-5-8-4단계:
  // 관리자 생산 집계 통합 화면
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F4E9),

      appBar: AppBar(
        title: const Text('젊은할미 생산 집계'),
        backgroundColor: const Color(0xFF1F4D3A),
        foregroundColor: Colors.white,
        elevation: 0,
      ),

      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: RefreshIndicator(
              color: const Color(0xFF244C3A),
              onRefresh: () async {
                if (!_isBusy) {
                  await _loadSummary();
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  _buildProductionScopeSelector(),

                  const SizedBox(height: 12),

                  _buildProductionExportButtons(),

                  const SizedBox(height: 16),

                  _buildProductionResult(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

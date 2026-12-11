import 'package:flutter/material.dart';

import '../../models/delivery_address_model.dart';

import 'address_search_stub.dart'
    if (dart.library.io) 'address_search_mobile.dart'
    if (dart.library.js_interop) 'address_search_web.dart'
    as platform;

// 공통 주소검색 실행 서비스
class AddressSearchService {
  static Future<DeliveryAddress?> search(BuildContext context) {
    return platform.searchAddress(context);
  }
}

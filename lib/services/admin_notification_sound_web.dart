// ==========================================
// 153-15-5-3-7-1단계:
// 관리자 알림 소리 웹 전용 재생 구현
//
// Chrome HTMLAudioElement 사용
// Flutter 웹 assets 경로 변환
// 브라우저 소리 활성화
// MP3 비동기 재생 및 오류 처리
// 재생 요청 버전 관리 및 이전 요청 무효화
// 모바일 FCM 알림과 독립적으로 동작
// ==========================================

import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

class AdminNotificationSoundPlatform {
  // 웹 전용 오디오 객체
  final web.HTMLAudioElement _audio = web.HTMLAudioElement();

  // 브라우저 소리 활성화 여부
  bool _isUnlocked = false;

  // 서비스 종료 여부
  bool _isDisposed = false;

  // 153-15-5-3-7-1단계:
  // 소리 활성화 진행 여부
  bool _isUnlocking = false;

  // 비동기 재생 요청 보호용 버전
  int _requestVersion = 0;

  // 웹 전용 소리 재생 지원 여부
  bool get isSupported => !_isDisposed;

  // 브라우저 소리 활성화 여부
  bool get isUnlocked => !_isDisposed && _isUnlocked;

  // Flutter assets 경로를 웹 재생 경로로 변환
  String _resolveAssetUrl(String assetPath) {
    return 'assets/$assetPath';
  }

  // 현재 요청이 유효한지 확인
  bool _isCurrentRequest(int requestVersion) {
    return !_isDisposed && requestVersion == _requestVersion;
  }

  // 실제 오디오 재생 중단
  // 요청 버전은 변경하지 않음
  void _stopAudio() {
    try {
      _audio.pause();
      _audio.currentTime = 0;
    } catch (error) {
      debugPrint('관리자 알림 소리 중단 오류: ${error.runtimeType}');
    }
  }

  // 브라우저 소리 활성화
  Future<bool> unlock() async {
    if (_isDisposed) {
      return false;
    }

    if (_isUnlocked) {
      return true;
    }

    // 중복 활성화 요청 방지
    if (_isUnlocking) {
      return false;
    }

    // 이전 요청 무효화 및 재생 중단
    stop();

    // 현재 요청 버전 저장
    final int requestVersion = _requestVersion;

    _isUnlocking = true;

    try {
      // 활성화 확인용 음성 파일
      _audio.src = _resolveAssetUrl('assets/sounds/admin_new_order.mp3');

      _audio.loop = false;

      // 활성화 과정에서 실제 주문 음성 출력 방지
      _audio.muted = false;
      _audio.volume = 0.0;

      // 사용자 클릭을 통한 오디오 재생 시도
      await _audio.play().toDart;

      // 이전 요청이거나 종료된 서비스라면 무시
      if (!_isCurrentRequest(requestVersion)) {
        return false;
      }

      // 활성화 확인 후 즉시 재생 중단
      _stopAudio();

      // 실제 알림 재생을 위한 음량 복원
      _audio.volume = 1.0;

      _isUnlocked = true;

      debugPrint('관리자 알림 소리 활성화 완료');

      return true;
    } catch (error) {
      // 이전 요청의 오류는 현재 상태에 영향을 주지 않음
      if (!_isCurrentRequest(requestVersion)) {
        return false;
      }

      _isUnlocked = false;

      _stopAudio();

      _audio.volume = 1.0;

      debugPrint('관리자 알림 소리 활성화 실패: ${error.runtimeType}');

      return false;
    } finally {
      // 현재 활성화 요청인 경우에만 상태 변경
      if (_isCurrentRequest(requestVersion)) {
        _isUnlocking = false;
      }
    }
  }

  // 관리자 알림 소리 재생
  Future<bool> play(String assetPath) async {
    if (_isDisposed || !_isUnlocked || _isUnlocking) {
      return false;
    }

    // 이전 재생 요청 무효화 및 재생 중단
    stop();

    // 현재 재생 요청 버전 저장
    final int requestVersion = _requestVersion;

    try {
      // Flutter 웹 assets 경로 적용
      _audio.src = _resolveAssetUrl(assetPath);

      // 반복 재생은 상위 컨트롤러에서 관리
      _audio.loop = false;

      // 음소거 해제 및 기본 음량 설정
      _audio.muted = false;
      _audio.volume = 1.0;

      // Chrome 비동기 오디오 재생
      await _audio.play().toDart;

      // 재생 대기 중 요청이 무효화되었는지 확인
      if (!_isCurrentRequest(requestVersion)) {
        return false;
      }

      debugPrint('관리자 알림 소리 재생 시작: $assetPath');

      return true;
    } catch (error) {
      // 이전 재생 요청의 오류는 무시
      if (!_isCurrentRequest(requestVersion)) {
        return false;
      }

      // 현재 요청의 실제 재생 실패인 경우에만
      // 브라우저 소리 활성화 상태 초기화
      _isUnlocked = false;

      _stopAudio();

      debugPrint('관리자 알림 소리 재생 오류: ${error.runtimeType}');

      debugPrint('관리자 알림 소리 재활성화 필요');

      return false;
    }
  }

  // 현재 재생 중인 소리 중단
  void stop() {
    if (_isDisposed) {
      return;
    }

    // 이전 비동기 요청 무효화
    _requestVersion++;

    // 진행 중인 활성화 요청 초기화
    _isUnlocking = false;

    // 실제 오디오 재생 중단
    _stopAudio();
  }

  // 소리 재생 리소스 정리
  void dispose() {
    if (_isDisposed) {
      return;
    }

    // 기존 재생 및 활성화 요청 무효화
    stop();

    _isDisposed = true;
    _isUnlocked = false;
    _isUnlocking = false;

    try {
      _audio.removeAttribute('src');
      _audio.load();
    } catch (error) {
      debugPrint('관리자 알림 소리 정리 오류: ${error.runtimeType}');
    }
  }
}

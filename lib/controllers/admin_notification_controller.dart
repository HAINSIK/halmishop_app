// ==========================================
// 153-15-5-4-3-1단계:
// 관리자 알림 컨트롤러
//
// 기존 Polling 서비스 재사용
// 관리자 웹 소리 서비스 관리
// Polling 상태 변경 리스너 연결
// 현재 알림 및 대기 건수 관리
// 컨트롤러 생명주기 보호
// ==========================================
// 153-15-5-4-5-1단계:
// 관리자 알림 반복 재생 타이머
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/admin_notification_model.dart';
import '../services/admin_notification_polling_service.dart';
import '../services/admin_notification_sound_service.dart';

class AdminNotificationController extends ChangeNotifier {
  // ==========================================
  // 153-15-5-4-5-1단계:
  // 관리자 알림 반복 재생 정책
  // ==========================================

  // 추가 음성 재생 간격
  static const Duration repeatInterval = Duration(seconds: 30);

  // 최초 재생을 포함한 최대 재생 횟수
  static const int maxPlayCount = 4;

  // 마지막 재생 일정 번호
  static const int maxRepeatSlot = 3;

  // 최초 표시 기준 마지막 재생 예정 시간
  static const Duration repeatWindow = Duration(seconds: 90);

  // 153-15-5-4-5-3단계:
  // 브라우저 타이머 실행 지연 허용 범위
  static const Duration repeatExecutionTolerance = Duration(seconds: 1);

  // 기존 관리자 Polling 서비스
  final AdminNotificationPollingService _pollingService;

  // 컨트롤러 전용 소리 서비스
  final AdminNotificationSoundService _soundService;

  // ==========================================
  // 153-15-5-4-8-2단계:
  // 자동화 테스트용 시간 주입
  // ==========================================

  final DateTime Function() _now;

  // 컨트롤러 종료 여부
  bool _isDisposed = false;

  // 153-15-5-4-3-1단계:
  // 현재 화면에 표시할 관리자 알림
  AdminNotificationEvent? _currentEvent;

  // ==========================================
  // 153-15-5-4-3-2단계:
  // 동일 이벤트 추적 및 재생 이력 관리
  // ==========================================

  // 현재 추적 중인 관리자 알림 ID
  int? _trackedEventId;

  // 현재 알림이 최초 표시된 시간
  DateTime? _firstDisplayedAt;

  // 성공한 음성 재생 시작 횟수
  int _playCount = 0;

  // 마지막으로 처리한 재생 일정 번호
  // -1: 아직 재생 일정 처리 전
  //  0: 최초 재생
  //  1: 30초 추가 재생
  //  2: 60초 추가 재생
  //  3: 90초 추가 재생
  int _lastProcessedSlot = -1;

  // ==========================================
  // 153-15-5-4-4-1단계:
  // 비동기 음성 재생 요청 보호
  // ==========================================

  // 음성 재생 요청 진행 여부
  bool _isPlayingRequest = false;

  // ==========================================
  // 153-15-5-4-6-1단계:
  // 관리자 알림 확인 처리 상태
  // ==========================================

  // 관리자 알림 확인 요청 진행 여부
  bool _isAcknowledging = false;

  // 이전 확인 요청 무효화 번호
  int _acknowledgeVersion = 0;

  // ==========================================
  // 153-15-5-4-7-2단계:
  // 관리자 소리 활성화 세션 보호
  // ==========================================

  // 소리 활성화 요청 무효화 번호
  int _soundUnlockVersion = 0;

  // 현재 관리자 세션에서 소리를 활성화했는지 확인
  bool _isSessionSoundUnlocked = false;

  // ==========================================
  // 153-15-5-4-6-2단계:
  // 관리자 알림 확인 실패 안내
  // ==========================================

  String? _lastAcknowledgeError;

  // 이전 비동기 요청 무효화 번호
  int _requestVersion = 0;

  // ==========================================
  // 153-15-5-4-5-1단계:
  // 반복 재생 타이머 관리
  // ==========================================

  // 다음 음성 재생 예약 타이머
  Timer? _repeatTimer;

  // 153-15-5-4-5-3단계:
  // 이전 타이머 예약 무효화 번호
  int _timerVersion = 0;

  // 현재 대기 중인 전체 알림 건수
  int _pendingEventCount = 0;

  // 마지막으로 확인한 Polling 상태
  late AdminNotificationPollingStatus _lastPollingStatus;

  // ==========================================
  // 기본 생성자
  // ==========================================

  AdminNotificationController({
    AdminNotificationPollingService? pollingService,
    AdminNotificationSoundService? soundService,

    // 153-15-5-4-8-2단계:
    // 테스트용 시간 공급 함수
    DateTime Function()? now,
  }) : _pollingService =
           pollingService ?? AdminNotificationPollingService.instance,
       _soundService = soundService ?? AdminNotificationSoundService(),
       _now = now ?? DateTime.now {
    // 초기 Polling 상태 저장
    _lastPollingStatus = _pollingService.status;

    // 기존 Polling 서비스 상태 변경 감지
    _pollingService.addListener(_onPollingChanged);

    // 컨트롤러 생성 시 기존 대기 알림 확인
    _onPollingChanged();
  }

  // ==========================================
  // 기본 상태 Getter
  // ==========================================

  bool get isDisposed => _isDisposed;

  bool get isSupported => !_isDisposed && _soundService.isSupported;

  // 153-15-5-4-7-2단계:
  // 현재 관리자 세션의 소리 활성화 상태
  bool get isSoundUnlocked =>
      !_isDisposed && _isSessionSoundUnlocked && _soundService.isUnlocked;

  bool get isSoundUnlocking => !_isDisposed && _soundService.isUnlocking;

  // ==========================================
  // 153-15-5-4-7-2단계:
  // 관리자 소리 활성화 가능 여부
  // ==========================================

  bool get canUnlockSound =>
      !_isDisposed &&
      isSupported &&
      _pollingService.canExposePendingEvents &&
      !isSoundUnlocked &&
      !isSoundUnlocking &&
      !_isAcknowledging;

  AdminNotificationPollingStatus get pollingStatus => _pollingService.status;

  // ==========================================
  // 153-15-5-4-3-1단계:
  // 현재 알림 상태 Getter
  // ==========================================

  // 현재 표시할 알림
  AdminNotificationEvent? get currentEvent =>
      _isDisposed ? null : _currentEvent;

  // 현재 알림 존재 여부
  bool get hasCurrentEvent => !_isDisposed && _currentEvent != null;

  // 153-15-5-4-3-2단계:
  // 현재 추적 중인 이벤트 ID
  int? get trackedEventId => _isDisposed ? null : _trackedEventId;

  // 최초 알림 표시 시간
  DateTime? get firstDisplayedAt => _isDisposed ? null : _firstDisplayedAt;

  // 성공한 음성 재생 시작 횟수
  int get playCount => _isDisposed ? 0 : _playCount;

  // 마지막으로 처리한 재생 일정
  int get lastProcessedSlot => _isDisposed ? -1 : _lastProcessedSlot;

  // 153-15-5-4-4-1단계:
  // 음성 재생 요청 진행 여부
  bool get isPlayingRequest => !_isDisposed && _isPlayingRequest;

  // ==========================================
  // 153-15-5-4-6-1단계:
  // 관리자 알림 확인 상태 Getter
  // ==========================================

  // 관리자 확인 요청 진행 여부
  bool get isAcknowledging => !_isDisposed && _isAcknowledging;

  // 153-15-5-4-6-2단계:
  // 마지막 관리자 알림 확인 오류
  String? get lastAcknowledgeError =>
      _isDisposed ? null : _lastAcknowledgeError;

  // 현재 알림 확인 가능 여부
  bool get canAcknowledgeCurrentEvent =>
      !_isDisposed &&
      !_isAcknowledging &&
      canShowNotification &&
      _pollingService.canAcknowledgeEvents &&
      _currentEvent?.id == _trackedEventId;

  // ==========================================
  // 153-15-5-4-5-1단계:
  // 반복 재생 상태 Getter
  // ==========================================

  // 현재 반복 재생 타이머 동작 여부
  bool get isRepeatTimerActive =>
      !_isDisposed && (_repeatTimer?.isActive ?? false);

  // ==========================================
  // 153-15-5-4-8-3단계:
  // 반복 재생 일정 완료 상태 보호
  // ==========================================

  bool get isRepeatScheduleCompleted {
    if (_isDisposed || _trackedEventId == null || _firstDisplayedAt == null) {
      return false;
    }

    // 모든 재생 일정 처리 완료
    if (_lastProcessedSlot >= maxRepeatSlot) {
      return true;
    }

    // 최대 재생 횟수 도달
    if (_playCount >= maxPlayCount) {
      return true;
    }

    // 마지막 재생 예정 시간과
    // 타이머 지연 허용 범위까지 경과
    return eventElapsedTime >= repeatWindow + repeatExecutionTolerance;
  }

  // ==========================================
  // 153-15-5-4-8-2단계:
  // 시간 주입 기반 이벤트 경과 시간 계산
  // ==========================================

  Duration get eventElapsedTime {
    final firstDisplayedAt = _firstDisplayedAt;

    if (_isDisposed || firstDisplayedAt == null) {
      return Duration.zero;
    }

    final elapsed = _now().difference(firstDisplayedAt);

    // 시스템 시간 변경에 따른 음수 방지
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  // 현재 알림을 포함한 전체 대기 건수
  int get pendingEventCount => _isDisposed ? 0 : _pendingEventCount;

  // 현재 알림을 제외한 추가 대기 건수
  int get remainingEventCount {
    if (_isDisposed || _pendingEventCount == 0) {
      return 0;
    }

    return hasCurrentEvent ? _pendingEventCount - 1 : _pendingEventCount;
  }

  // 관리자 알림 표시 가능 여부
  bool get canShowNotification =>
      isSupported && _pollingService.canExposePendingEvents && hasCurrentEvent;

  // ==========================================
  // 안전한 상태 변경 알림
  // ==========================================

  void _notifySafely() {
    if (_isDisposed) return;

    notifyListeners();
  }

  // ==========================================
  // 153-15-5-4-5-1단계:
  // 반복 재생 타이머 관리
  // ==========================================
  // 153-15-5-4-5-3단계:
  // 기존 타이머 취소 및 예약 무효화
  void _cancelRepeatTimer() {
    _timerVersion++;

    _repeatTimer?.cancel();
    _repeatTimer = null;
  }

  // 특정 재생 일정까지 남은 시간 계산
  Duration? getDelayUntilSlot(int slot) {
    if (_isDisposed ||
        _firstDisplayedAt == null ||
        slot < 0 ||
        slot > maxRepeatSlot) {
      return null;
    }

    final scheduledElapsed = Duration(
      milliseconds: repeatInterval.inMilliseconds * slot,
    );

    final remaining = scheduledElapsed - eventElapsedTime;

    // 이미 지난 재생 일정은 음수 대신 0 반환
    return remaining.isNegative ? Duration.zero : remaining;
  }

  // ==========================================
  // 153-15-5-4-4-1단계:
  // 음성 중단 및 이전 재생 요청 무효화
  // ==========================================

  void _stopSoundPlayback() {
    // 153-15-5-4-5-1단계:
    // 예약된 반복 재생 타이머 취소
    _cancelRepeatTimer();

    // 이전 비동기 재생 요청 무효화
    _requestVersion++;

    _isPlayingRequest = false;

    // 현재 음성 즉시 중단
    _soundService.stop();
  }

  // 현재 유효한 재생 요청인지 확인
  bool _isCurrentPlaybackRequest(int requestVersion, int eventId) {
    return !_isDisposed &&
        requestVersion == _requestVersion &&
        _trackedEventId == eventId &&
        _currentEvent?.id == eventId &&
        canShowNotification;
  }

  // ==========================================
  // 153-15-5-4-4-1단계:
  // 현재 이벤트 최초 음성 자동 재생
  // ==========================================

  // ==========================================
  // 153-15-5-4-5-2단계:
  // 최초 및 반복 음성 공통 재생 처리
  // ==========================================

  Future<void> _playSoundForSlot(int slot) async {
    if (_isDisposed ||
        _isAcknowledging ||
        !canShowNotification ||
        !isSoundUnlocked ||
        isSoundUnlocking ||
        _isPlayingRequest) {
      return;
    }

    // 유효한 재생 일정 확인
    if (slot < 0 || slot > maxRepeatSlot) {
      return;
    }

    // 이미 처리한 일정의 중복 재생 방지
    if (slot <= _lastProcessedSlot) {
      return;
    }

    // 최대 재생 횟수 보호
    if (_playCount >= maxPlayCount) {
      return;
    }

    final event = _currentEvent;

    if (event == null || _trackedEventId != event.id) {
      return;
    }

    final requestVersion = ++_requestVersion;

    // 비동기 요청 전에 재생 일정 기록
    _lastProcessedSlot = slot;
    _isPlayingRequest = true;

    try {
      final future = _soundService.play(event.eventType);

      _notifySafely();

      final result = await future;

      // 이전 이벤트 또는 무효화된 요청 결과 차단
      if (!_isCurrentPlaybackRequest(requestVersion, event.id)) {
        return;
      }

      if (result) {
        _playCount++;

        debugPrint(
          '관리자 알림 음성 재생 성공: '
          'eventId=${event.id}, '
          'slot=$slot, '
          'playCount=$_playCount',
        );
      } else {
        debugPrint(
          '관리자 알림 음성 재생 실패: '
          'eventId=${event.id}, '
          'slot=$slot',
        );
      }
    } catch (error) {
      if (!_isCurrentPlaybackRequest(requestVersion, event.id)) {
        return;
      }

      debugPrint(
        '관리자 알림 음성 재생 오류: '
        '${error.runtimeType}',
      );
    } finally {
      if (_isCurrentPlaybackRequest(requestVersion, event.id)) {
        _isPlayingRequest = false;

        // 다음 반복 재생 일정 확인
        _scheduleNextRepeat();

        _notifySafely();
      }
    }
  }

  // ==========================================
  // 153-15-5-4-5-2단계:
  // 다음 반복 음성 재생 일정 예약
  // ==========================================

  // ==========================================
  // 153-15-5-4-5-3단계:
  // 반복 재생 시간 경계 및 타이머 보호
  // ==========================================

  void _scheduleNextRepeat() {
    _cancelRepeatTimer();

    if (_isDisposed ||
        _isAcknowledging ||
        !canShowNotification ||
        !isSoundUnlocked ||
        isSoundUnlocking ||
        _isPlayingRequest ||
        _playCount >= maxPlayCount) {
      return;
    }

    final eventId = _trackedEventId;

    if (eventId == null ||
        _currentEvent?.id != eventId ||
        _firstDisplayedAt == null) {
      return;
    }

    // 모든 반복 일정이 이미 처리된 경우
    if (_lastProcessedSlot >= maxRepeatSlot) {
      return;
    }

    final elapsed = eventElapsedTime;

    // 마지막 재생 예정 시간이 지난 경우
    // 새로운 반복 재생 예약 금지
    if (elapsed > repeatWindow) {
      _lastProcessedSlot = maxRepeatSlot;
      return;
    }

    int nextSlot = _lastProcessedSlot + 1;

    if (nextSlot < 1) {
      nextSlot = 1;
    }

    // 통신 장애 등으로 지나간 일정은 건너뜀
    while (nextSlot <= maxRepeatSlot) {
      final scheduledElapsed = Duration(
        milliseconds: repeatInterval.inMilliseconds * nextSlot,
      );

      if (scheduledElapsed >= elapsed) {
        break;
      }

      _lastProcessedSlot = nextSlot;
      nextSlot++;
    }

    // 모든 반복 일정 처리 완료
    if (nextSlot > maxRepeatSlot) {
      return;
    }

    final scheduledSlot = nextSlot;

    final scheduledElapsed = Duration(
      milliseconds: repeatInterval.inMilliseconds * scheduledSlot,
    );

    // 동일한 경과 시간 기준으로 예약 시간 계산
    final remaining = scheduledElapsed - elapsed;

    final delay = remaining.isNegative ? Duration.zero : remaining;

    // 현재 음성 요청 및 타이머 예약 번호 저장
    final scheduledVersion = _requestVersion;
    final scheduledTimerVersion = ++_timerVersion;

    _repeatTimer = Timer(delay, () {
      // 이전 타이머가 새로운 타이머 상태를
      // 변경하지 못하도록 먼저 검증
      if (_isDisposed || scheduledTimerVersion != _timerVersion) {
        return;
      }

      _repeatTimer = null;

      // 예약 당시 이벤트 및 요청 상태 검증
      if (scheduledVersion != _requestVersion ||
          _trackedEventId != eventId ||
          _currentEvent?.id != eventId ||
          !canShowNotification) {
        return;
      }

      // 이미 처리된 일정 중복 실행 방지
      if (scheduledSlot <= _lastProcessedSlot) {
        _scheduleNextRepeat();
        _notifySafely();
        return;
      }

      final currentElapsed = eventElapsedTime;

      final lateness = currentElapsed - scheduledElapsed;

      // 시스템 시간 변경 등으로
      // 예정 시간보다 일찍 실행된 경우 재예약
      if (lateness.isNegative) {
        _scheduleNextRepeat();
        _notifySafely();
        return;
      }

      // 허용 범위를 벗어난 지연 재생 차단
      if (lateness >= repeatExecutionTolerance) {
        _lastProcessedSlot = scheduledSlot;

        debugPrint(
          '관리자 알림 지연 재생 건너뜀: '
          'eventId=$eventId, '
          'slot=$scheduledSlot, '
          'delay=${lateness.inMilliseconds}ms',
        );

        _scheduleNextRepeat();
        _notifySafely();

        return;
      }

      // 소리 재생 불가 상태에서는
      // 해당 일정을 건너뛰고 상태 갱신
      if (!isSoundUnlocked ||
          isSoundUnlocking ||
          _isPlayingRequest ||
          _playCount >= maxPlayCount) {
        _lastProcessedSlot = scheduledSlot;

        _scheduleNextRepeat();
        _notifySafely();

        return;
      }

      // 정상적으로 예약된 음성 재생
      unawaited(_playSoundForSlot(scheduledSlot));
    });
  }

  // ==========================================
  // 153-15-5-4-5-2단계:
  // 현재 이벤트 음성 재생 일정 연결
  // ==========================================

  // ==========================================
  // 153-15-5-4-8-3단계:
  // 현재 이벤트 음성 재생 및 일정 종료 보호
  // ==========================================

  void _ensureSoundSchedule() {
    if (_isDisposed || _isAcknowledging || !canShowNotification) {
      return;
    }

    if (_trackedEventId == null || _firstDisplayedAt == null) {
      return;
    }

    // 마지막 재생 허용 시간까지 경과한 경우
    // 소리 활성화 여부와 관계없이 일정 종료
    if (eventElapsedTime >= repeatWindow + repeatExecutionTolerance) {
      final hasChanged =
          _lastProcessedSlot < maxRepeatSlot || isRepeatTimerActive;

      _lastProcessedSlot = maxRepeatSlot;

      _cancelRepeatTimer();

      if (hasChanged) {
        _notifySafely();
      }

      // 마지막 음성이 이미 재생 중이라면
      // 강제로 중단하지 않는다.
      return;
    }

    // 소리 재생 가능 여부 확인
    if (!isSoundUnlocked || isSoundUnlocking || _isPlayingRequest) {
      return;
    }

    // 모든 재생 일정 처리 완료
    if (_playCount >= maxPlayCount || _lastProcessedSlot >= maxRepeatSlot) {
      return;
    }

    // 최초 재생 일정 처리
    if (_lastProcessedSlot < 0) {
      if (eventElapsedTime < repeatInterval) {
        unawaited(_playSoundForSlot(0));

        return;
      }

      // 최초 재생 가능 시간이 지난 경우
      // 최초 재생 일정 건너뛰기
      _lastProcessedSlot = 0;
    }

    // 기존 타이머 중복 예약 방지
    if (isRepeatTimerActive) {
      return;
    }

    final previousSlot = _lastProcessedSlot;
    final previousTimerActive = isRepeatTimerActive;

    // 다음 반복 재생 일정 예약
    _scheduleNextRepeat();

    // 실제 상태 변경 시에만 알림
    if (previousSlot != _lastProcessedSlot ||
        previousTimerActive != isRepeatTimerActive) {
      _notifySafely();
    }
  }

  // ==========================================
  // 153-15-5-4-3-2단계:
  // 이벤트 추적 정보 관리
  // ==========================================

  // ==========================================
  // 153-15-5-4-6-2단계:
  // 신규 이벤트 추적 및 이전 오류 초기화
  // ==========================================

  void _trackEvent(AdminNotificationEvent event) {
    if (_isDisposed) return;

    // 동일한 이벤트는 기존 추적 정보 유지
    if (_trackedEventId == event.id) return;

    // 새로운 이벤트 추적 시작
    _trackedEventId = event.id;

    // 153-15-5-4-8-2단계:
    // 주입된 시간 공급 함수 사용
    _firstDisplayedAt = _now();

    // 신규 이벤트 재생 이력 초기화
    _playCount = 0;
    _lastProcessedSlot = -1;

    // 이전 이벤트 확인 오류 초기화
    _lastAcknowledgeError = null;
  }

  // ==========================================
  // 153-15-5-4-6-2단계:
  // 이벤트 추적 및 확인 오류 초기화
  // ==========================================

  void _resetEventTracking() {
    _trackedEventId = null;
    _firstDisplayedAt = null;

    _playCount = 0;
    _lastProcessedSlot = -1;

    _lastAcknowledgeError = null;
  }

  // 기존 대기열에서 추적 이벤트가 제거되었는지 확인
  void _validateTrackedEvent() {
    final trackedId = _trackedEventId;

    if (trackedId == null) return;

    final stillPending = _pollingService.pendingEvents.any(
      (event) => event.id == trackedId,
    );

    // 기존 대기열에 없는 이벤트는 추적 종료
    if (!stillPending) {
      _resetEventTracking();
    }
  }

  // ==========================================
  // 153-15-5-4-7-1단계:
  // 관리자 알림 세션 종료 상태 판단
  // ==========================================

  bool _isTerminalPollingStatus(AdminNotificationPollingStatus status) {
    return status == AdminNotificationPollingStatus.stopped ||
        status == AdminNotificationPollingStatus.unauthorized ||
        status == AdminNotificationPollingStatus.forbidden;
  }

  // 진행 중인 관리자 확인 요청 무효화
  void _invalidateAcknowledgeRequest() {
    _acknowledgeVersion++;
    _isAcknowledging = false;
  }

  // ==========================================
  // 153-15-5-4-7-2단계:
  // 이전 소리 활성화 요청 무효화
  // ==========================================

  void _invalidateSoundUnlockRequest({bool resetSession = false}) {
    _soundUnlockVersion++;

    // 세션 완전 종료 시 활성화 상태 초기화
    if (resetSession) {
      _isSessionSoundUnlocked = false;
    }
  }

  // ==========================================
  // 153-15-5-4-8-3단계:
  // 소리 활성화 요청 최종 유효성 검증
  // ==========================================

  bool _isCurrentSoundUnlockRequest(int unlockVersion) {
    return !_isDisposed &&
        !_isAcknowledging &&
        unlockVersion == _soundUnlockVersion &&
        isSupported &&
        _pollingService.canExposePendingEvents;
  }

  // ==========================================
  // 153-15-5-4-7-1단계:
  // Polling 상태별 관리자 알림 보호
  // ==========================================

  void _onPollingChanged() {
    if (_isDisposed) return;

    final previousEventId = _currentEvent?.id;
    final previousPendingCount = _pendingEventCount;
    final previousStatus = _lastPollingStatus;
    final previousTrackedEventId = _trackedEventId;
    final previousAcknowledging = _isAcknowledging;
    final previousError = _lastAcknowledgeError;
    final previousTimerActive = isRepeatTimerActive;
    final previousPlayingRequest = _isPlayingRequest;
    // 153-15-5-4-7-2단계:
    // 소리 활성화 상태 변경 감지
    final previousSoundUnlocked = isSoundUnlocked;
    final previousSoundUnlocking = isSoundUnlocking;

    final currentStatus = _pollingService.status;

    _lastPollingStatus = currentStatus;

    // ==========================================
    // 1. 웹 알림 미지원 또는 세션 완전 종료
    // ==========================================

    if (!isSupported || _isTerminalPollingStatus(currentStatus)) {
      _currentEvent = null;
      _pendingEventCount = 0;

      // 현재 음성 및 반복 타이머 중단
      _stopSoundPlayback();

      // 이전 관리자 확인 요청 무효화
      _invalidateAcknowledgeRequest();

      // 153-15-5-4-7-2단계:
      // 세션 종료 시 소리 활성화 상태 초기화
      _invalidateSoundUnlockRequest(resetSession: true);

      // 이전 세션 이벤트 추적 정보 초기화
      _resetEventTracking();
    }
    // ==========================================
    // 2. 일시적인 알림 노출 불가 상태
    // ==========================================
    else if (!_pollingService.canExposePendingEvents) {
      _currentEvent = null;
      _pendingEventCount = 0;

      // 알림 노출 불가 상태로 전환된 경우
      // 음성 및 비동기 요청 즉시 중단
      if (previousStatus != currentStatus ||
          previousEventId != null ||
          _isPlayingRequest ||
          isRepeatTimerActive ||
          isSoundUnlocking ||
          _isAcknowledging) {
        _stopSoundPlayback();
        _invalidateAcknowledgeRequest();

        // 153-15-5-4-7-2단계:
        // 진행 중인 소리 활성화 요청만 무효화
        // 기존 세션 활성화 상태는 유지
        _invalidateSoundUnlockRequest();
      }

      // 일시적인 통신 장애 및 정지 상태에서는
      // 기존 이벤트 추적 정보를 유지한다.
    }
    // ==========================================
    // 3. 정상적인 관리자 알림 노출 상태
    // ==========================================
    else {
      // 정상 상태에서만 기존 대기열 검증
      _validateTrackedEvent();

      _currentEvent = _pollingService.firstPendingEvent;

      _pendingEventCount = _pollingService.pendingEventCount;

      final currentEvent = _currentEvent;

      // 기존 표시 이벤트가 변경되거나 제거된 경우
      // 이전 음성 및 반복 타이머 중단
      if (previousEventId != null && previousEventId != currentEvent?.id) {
        _stopSoundPlayback();
      }

      if (currentEvent != null) {
        // 신규 이벤트만 추적 정보 초기화
        // 동일 이벤트는 기존 재생 이력 유지
        _trackEvent(currentEvent);
      } else {
        // 대기 이벤트가 없으면 추적 종료
        _resetEventTracking();
      }
    }

    // ==========================================
    // 4. 실제 상태 변경 감지
    // ==========================================

    final hasChanged =
        previousEventId != _currentEvent?.id ||
        previousPendingCount != _pendingEventCount ||
        previousStatus != _lastPollingStatus ||
        previousTrackedEventId != _trackedEventId ||
        previousAcknowledging != _isAcknowledging ||
        previousError != _lastAcknowledgeError ||
        previousTimerActive != isRepeatTimerActive ||
        previousPlayingRequest != _isPlayingRequest ||
        previousSoundUnlocked != isSoundUnlocked ||
        previousSoundUnlocking != isSoundUnlocking;

    if (hasChanged) {
      _notifySafely();
    }

    // ==========================================
    // 5. 유효한 이벤트 음성 재생 일정 확인
    // ==========================================

    _ensureSoundSchedule();
  }

  // ==========================================
  // 153-15-5-4-6-1단계:
  // 관리자 알림 확인 처리
  //
  // 현재 음성 즉시 중단
  // 반복 타이머 취소
  // 중복 확인 요청 차단
  // 기존 Polling 서비스 확인 처리
  // 다음 대기 이벤트 순차 처리
  // ==========================================

  // ==========================================
  // 153-15-5-4-6-2단계:
  // 관리자 확인 성공 및 실패 보호
  // ==========================================

  Future<bool> acknowledgeCurrentEvent(int eventId) async {
    if (!canAcknowledgeCurrentEvent) {
      return false;
    }

    final event = _currentEvent;

    if (event == null || event.id != eventId || _trackedEventId != eventId) {
      return false;
    }

    final acknowledgeVersion = ++_acknowledgeVersion;

    // 이전 확인 실패 메시지 초기화
    _lastAcknowledgeError = null;

    // 중복 확인 및 음성 재생 차단
    _isAcknowledging = true;

    // 153-15-5-4-8-3단계:
    // 진행 중인 소리 활성화 요청 무효화
    // 기존 세션의 활성화 상태는 유지
    _invalidateSoundUnlockRequest();

    // 현재 음성 및 반복 타이머 즉시 중단
    _stopSoundPlayback();

    _notifySafely();

    try {
      // 확인 요청 전 현재 상태 재검증
      if (_isDisposed ||
          acknowledgeVersion != _acknowledgeVersion ||
          !canShowNotification ||
          _currentEvent?.id != eventId ||
          !_pollingService.canAcknowledgeEvents) {
        return false;
      }

      // 기존 Polling 서비스 확인 처리
      final result = await _pollingService.acknowledgeEvent(eventId);

      // 무효화된 확인 요청 결과 차단
      if (_isDisposed || acknowledgeVersion != _acknowledgeVersion) {
        return false;
      }

      if (result) {
        // 확인 성공
        // 대기열 변경은 기존 Polling 서비스에서 처리
        debugPrint(
          '관리자 알림 확인 성공: '
          'eventId=$eventId',
        );

        return true;
      }

      // 확인 실패 시 동일 이벤트에만 오류 표시
      if (_trackedEventId == eventId &&
          _currentEvent?.id == eventId &&
          canShowNotification) {
        _lastAcknowledgeError =
            '알림 확인에 실패했습니다. '
            '다시 시도해주세요.';
      }

      debugPrint(
        '관리자 알림 확인 실패: '
        'eventId=$eventId',
      );

      return false;
    } catch (error) {
      if (!_isDisposed && acknowledgeVersion == _acknowledgeVersion) {
        // 이전 이벤트의 오류가 다음 이벤트에
        // 표시되지 않도록 보호
        if (_trackedEventId == eventId &&
            _currentEvent?.id == eventId &&
            canShowNotification) {
          _lastAcknowledgeError =
              '알림 확인 중 오류가 발생했습니다. '
              '다시 시도해주세요.';
        }

        debugPrint(
          '관리자 알림 확인 처리 오류: '
          '${error.runtimeType}',
        );
      }

      return false;
    } finally {
      if (!_isDisposed && acknowledgeVersion == _acknowledgeVersion) {
        // 확인 처리 종료
        _isAcknowledging = false;

        // 기존 Polling 서비스의 최신 상태 반영
        //
        // 성공: 다음 이벤트 처리
        // 실패: 기존 이벤트 추적 유지
        _onPollingChanged();

        // 확인 버튼 및 오류 상태 갱신
        _notifySafely();
      }
    }
  }

  // ==========================================
  // 관리자 알림 소리 활성화
  // ==========================================

  // ==========================================
  // 153-15-5-4-7-2단계:
  // 관리자 소리 활성화 권한 및 세션 보호
  // ==========================================

  Future<bool> unlockSound() async {
    // 정상적인 관리자 세션에서만 허용
    if (_isDisposed ||
        !isSupported ||
        !_pollingService.canExposePendingEvents) {
      return false;
    }

    if (isSoundUnlocked) return true;

    if (!canUnlockSound) return false;

    // 현재 소리 활성화 요청 번호 저장
    final unlockVersion = ++_soundUnlockVersion;

    try {
      // 브라우저 사용자 클릭 권한 유지를 위해
      // 다른 비동기 작업보다 먼저 활성화 요청
      final future = _soundService.unlock();

      _notifySafely();

      final result = await future;

      // 이전 세션 또는 무효화된 요청 결과 차단
      if (!_isCurrentSoundUnlockRequest(unlockVersion)) {
        return false;
      }

      // 현재 관리자 세션의 활성화 상태 반영
      _isSessionSoundUnlocked = result && _soundService.isUnlocked;

      if (isSoundUnlocked) {
        debugPrint('관리자 세션 소리 활성화 완료');

        // 대기 중인 이벤트의 재생 일정 확인
        _ensureSoundSchedule();
      }

      return isSoundUnlocked;
    } catch (error) {
      if (_isCurrentSoundUnlockRequest(unlockVersion)) {
        _isSessionSoundUnlocked = false;

        debugPrint(
          '관리자 소리 활성화 오류: '
          '${error.runtimeType}',
        );
      }

      return false;
    } finally {
      if (_isCurrentSoundUnlockRequest(unlockVersion)) {
        _notifySafely();
      }
    }
  }

  // ==========================================
  // 컨트롤러 종료 및 자원 정리
  // ==========================================

  @override
  void dispose() {
    if (_isDisposed) return;

    _isDisposed = true;

    // 153-15-5-4-7-1단계:
    // 진행 중인 관리자 확인 요청 무효화
    _invalidateAcknowledgeRequest();

    // 153-15-5-4-7-2단계:
    // 소리 활성화 요청 및 세션 상태 초기화
    _invalidateSoundUnlockRequest(resetSession: true);

    // 153-15-5-4-4-1단계:
    // 진행 중인 비동기 재생 요청 무효화
    _stopSoundPlayback();

    // 153-15-5-4-3-1단계:
    // 기존 Polling 서비스 리스너 제거
    _pollingService.removeListener(_onPollingChanged);

    // 현재 알림 상태 초기화
    _currentEvent = null;
    _pendingEventCount = 0;

    // 153-15-5-4-3-2단계:
    // 이벤트 추적 정보 초기화
    _resetEventTracking();

    // 컨트롤러 전용 소리 서비스만 종료
    _soundService.dispose();

    // 기존 Polling 싱글턴 서비스는 종료하지 않음

    super.dispose();
  }
}

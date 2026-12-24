import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/admin_notification_model.dart';
import 'admin_notification_service.dart';
import 'admin_notification_session.dart';

// ==========================================
// 153-15-4-1-3-3단계:
// 웹 관리자 실시간 알림 Polling 서비스
//
// 관리자 로그인 세션 보호
// 최초 알림 기준점 조회
// 3초 주기 신규 알림 조회
// 추가 페이지 연속 조회
// 중복 요청 및 중복 알림 방지
// 통신 실패 후 자동 재시도
// 로그아웃 일시 중단 및 복구
// ==========================================

// ==========================================
// 관리자 알림 조회 상태
// ==========================================

enum AdminNotificationPollingStatus {
  stopped,
  initializing,
  polling,
  retrying,
  paused,
  unauthorized,
  forbidden,
  failed,
}

// ==========================================
// 관리자 알림 Polling 서비스
// ==========================================

class AdminNotificationPollingService extends ChangeNotifier {
  // 앱 전체에서 동일한 서비스 사용
  static final AdminNotificationPollingService instance =
      AdminNotificationPollingService();

  final AdminNotificationService _apiService;
  final bool _isWebEnvironment;
  final Future<AdminNotificationSession?> Function({
    required String expectedMemberId,
    required String expectedToken,
  })
  _captureSession;

  // 실제 운영 환경: 기존 호출 방식 유지
  AdminNotificationPollingService({AdminNotificationService? apiService})
    : _apiService = apiService ?? AdminNotificationService(),
      _isWebEnvironment = kIsWeb,
      _captureSession = AdminNotificationSession.capture;

  // 153-15-4-1-6-5-1단계: VM 자동 테스트 전용 생성자
  @visibleForTesting
  AdminNotificationPollingService.forTesting({
    required AdminNotificationService apiService,
    required bool isWebEnvironment,
    required Future<AdminNotificationSession?> Function({
      required String expectedMemberId,
      required String expectedToken,
    })
    captureSession,
  }) : _apiService = apiService,
       _isWebEnvironment = isWebEnvironment,
       _captureSession = captureSession;

  // 정상 조회 주기
  static const Duration pollingInterval = Duration(seconds: 3);

  // 최대 재시도 간격
  static const int maxRetrySeconds = 30;

  // 현재 관리자 세션
  AdminNotificationSession? _session;

  // 다음 조회 예약
  Timer? _timer;

  // 현재 세션 버전
  int _sessionVersion = 0;

  // 153-15-4-1-3-4-1단계:
  // 최초 관리자 세션 확보 진행 여부
  bool _isStarting = false;

  // 153-15-4-1-5-4-2단계:
  // 최초 관리자 세션 확보 대상 인증정보 보관
  String? _startingMemberId;
  String? _startingToken;

  // 153-15-4-1-3-4-3단계:
  // 로그아웃 일시 중단 이전 조회 상태 보관
  AdminNotificationPollingStatus? _statusBeforePause;

  // 일시 중단 이전 오류 메시지 보관
  String? _errorBeforePause;

  // 실제 조회 진행 여부
  bool _isRequestInProgress = false;

  // 서비스 종료 여부
  bool _isDisposed = false;

  // 연속 조회 실패 횟수
  int _failureCount = 0;

  // 최초 기준점 확보 여부
  bool _hasBaseline = false;

  // 마지막 정상 처리 이벤트 ID
  int _lastEventId = 0;

  // 마지막 오류 메시지
  String? _lastError;

  // 관리자 알림 대기열
  final List<AdminNotificationEvent> _pendingEvents = [];

  // 현재 조회 상태
  AdminNotificationPollingStatus _status =
      AdminNotificationPollingStatus.stopped;

  // ==========================================
  // 외부 상태 조회
  // ==========================================

  AdminNotificationPollingStatus get status => _status;

  bool get isRequestInProgress => _isRequestInProgress;

  bool get hasBaseline => _hasBaseline;

  int get lastEventId => _lastEventId;

  String? get lastError => _lastError;

  int get failureCount => _failureCount;

  // 153-15-4-1-3-5-1단계:
  // 현재 관리자 알림 노출 가능 상태
  bool get canExposePendingEvents => canAcknowledgeEvents;

  // 외부에 노출 가능한 알림 개수
  int get pendingEventCount =>
      canExposePendingEvents ? _pendingEvents.length : 0;

  // 외부에 노출 가능한 알림 존재 여부
  bool get hasPendingEvents =>
      canExposePendingEvents && _pendingEvents.isNotEmpty;

  // 외부 알림 목록 조회
  List<AdminNotificationEvent> get pendingEvents => canExposePendingEvents
      ? List.unmodifiable(_pendingEvents)
      : const <AdminNotificationEvent>[];

  // 외부에 표시할 첫 번째 알림
  AdminNotificationEvent? get firstPendingEvent =>
      hasPendingEvents ? _pendingEvents.first : null;
  bool get isActive =>
      _status == AdminNotificationPollingStatus.initializing ||
      _status == AdminNotificationPollingStatus.polling ||
      _status == AdminNotificationPollingStatus.retrying;

  // 153-15-4-1-5-5단계:
  // 정상 조회 상태에서만 관리자 알림 노출 및 확인 허용
  bool get canAcknowledgeEvents =>
      !_isDisposed &&
      _session != null &&
      _hasBaseline &&
      _status == AdminNotificationPollingStatus.polling;

  // ==========================================
  // 상태 변경 알림
  // ==========================================

  void _notifySafely() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _setStatus(AdminNotificationPollingStatus status, {String? error}) {
    _status = status;
    _lastError = error;

    _notifySafely();
  }

  // ==========================================
  // 현재 세션 및 요청 유효성 확인
  // ==========================================

  bool _isCurrentSession(int version, AdminNotificationSession session) {
    return !_isDisposed &&
        _sessionVersion == version &&
        identical(_session, session);
  }

  bool _canContinue(int version, AdminNotificationSession session) {
    return _isCurrentSession(version, session) && isActive;
  }

  // ==========================================
  // 다음 조회 예약 취소
  // ==========================================

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  // ==========================================
  // 관리자 로그인 후 Polling 시작
  // 최초 세션 확보 중 로그아웃 보호
  // ==========================================

  Future<bool> start({required String memberId, required String token}) async {
    if (!_isWebEnvironment || _isDisposed) {
      return false;
    }

    // 153-15-4-1-5-4-3단계:
    // 로그아웃 일시 중단 상태에서는
    // 일반 start()를 통한 세션 초기화 차단
    if (_status == AdminNotificationPollingStatus.paused) {
      return false;
    }

    // 153-15-4-1-3-5-2단계:
    // 동일 관리자 세션 재시작 및 기준점 초기화 보호
    final isSameSession =
        _session?.matches(expectedMemberId: memberId, expectedToken: token) ==
        true;

    if (isSameSession) {
      // 이미 활성 상태라면 중복 시작하지 않음
      if (isActive) {
        return true;
      }

      // 요청 오류로 중단된 세션은
      // 자동으로 초기화하거나 재시작하지 않음
      if (_status == AdminNotificationPollingStatus.failed) {
        return false;
      }
    }
    // 이전 세션 및 응답 무효화
    final expectedVersion = _sessionVersion + 1;

    stop();

    // stop()의 상태 변경 알림 도중
    // 다른 세션 작업이 시작된 경우 기존 시작 요청 중단
    if (_isDisposed ||
        _sessionVersion != expectedVersion ||
        _status != AdminNotificationPollingStatus.stopped) {
      return false;
    }

    final version = _sessionVersion;
    _isStarting = true;

    // 최초 세션 확보 중 로그아웃 실패 복구용
    _startingMemberId = memberId;
    _startingToken = token;

    try {
      final session = await _captureSession(
        expectedMemberId: memberId,
        expectedToken: token,
      );

      // 세션 확보 도중 로그아웃 또는 계정 변경 보호
      if (_isDisposed || version != _sessionVersion) {
        return false;
      }

      if (session == null) {
        return false;
      }

      _session = session;

      _setStatus(AdminNotificationPollingStatus.initializing);

      // 153-15-4-1-5-5단계:
      // 상태 변경 알림 도중 세션 변경 보호
      if (!_canContinue(version, session)) {
        return false;
      }

      _scheduleNext(Duration.zero);

      return true;
    } finally {
      if (version == _sessionVersion) {
        _isStarting = false;
        _startingMemberId = null;
        _startingToken = null;
      }
    }
  }

  // ==========================================
  // 다음 조회 예약
  // ==========================================

  void _scheduleNext(Duration delay) {
    _cancelTimer();

    if (_isDisposed || !isActive || _session == null) {
      return;
    }

    final version = _sessionVersion;
    final session = _session!;

    _timer = Timer(delay, () {
      _timer = null;

      if (!_canContinue(version, session)) {
        return;
      }

      unawaited(_poll());
    });
  }

  // ==========================================
  // 실제 관리자 알림 조회
  // ==========================================

  Future<void> _poll() async {
    final session = _session;

    if (_isDisposed || !isActive || session == null) {
      return;
    }

    // 이전 요청이 아직 종료되지 않은 경우
    // 신규 HTTP 요청을 시작하지 않음
    if (_isRequestInProgress) {
      _scheduleNext(pollingInterval);
      return;
    }

    final version = _sessionVersion;

    _isRequestInProgress = true;

    Duration? nextDelay;

    try {
      // HTTP 요청 이전 세션 검증
      if (!await _validateSession(version, session)) {
        return;
      }

      if (!_canContinue(version, session)) {
        return;
      }

      // 최초 기준점 조회
      if (!_hasBaseline) {
        final baseline = await _apiService.fetchBaseline(token: session.token);

        // 응답 수신 후 세션 재검증
        if (!await _validateSession(version, session)) {
          return;
        }

        if (!_canContinue(version, session)) {
          return;
        }

        _lastEventId = baseline.lastEventId;
        _hasBaseline = true;
        _failureCount = 0;

        _setStatus(AdminNotificationPollingStatus.polling);

        // 기준점 확보 직후 신규 이벤트 조회
        nextDelay = Duration.zero;

        return;
      }

      // 이번 요청에 사용할 기준점 고정
      final requestedAfterId = _lastEventId;

      final result = await _apiService.fetchEvents(
        token: session.token,
        afterId: requestedAfterId,
      );

      // HTTP 응답 이후 세션 재검증
      if (!await _validateSession(version, session)) {
        return;
      }

      if (!_canContinue(version, session)) {
        return;
      }

      // 신규 알림을 먼저 대기열에 등록
      _enqueueEvents(result.events);

      // 알림 등록 완료 후 기준점 갱신
      _lastEventId = result.lastEventId;

      _failureCount = 0;

      _setStatus(AdminNotificationPollingStatus.polling);

      // 추가 페이지가 있으면 즉시 다음 조회
      // 없으면 정상 3초 주기로 복귀
      nextDelay = result.hasMore ? Duration.zero : pollingInterval;
    } on AdminNotificationException catch (error) {
      // 153-15-4-1-3-4-2단계:
      // API 오류 응답 이후 이전 세션 응답 보호
      if (!_canContinue(version, session)) {
        return;
      }

      // 153-15-4-1-5-5단계:
      // 서버 인증 및 권한 오류는 즉시 세션 종료
      // 저장소 재검증 실패로 종료가 지연되지 않도록 보호
      if (error.requiresStop) {
        _handleApiError(error);
        return;
      }

      // 현재 실제 저장된 로그인 정보 재검증
      if (!await _validateSession(version, session)) {
        return;
      }

      // 세션 검증 도중 로그아웃 및 계정 변경 보호
      if (!_canContinue(version, session)) {
        return;
      }

      // 동일한 관리자 세션에서 발생한 오류만 처리
      _handleApiError(error);
    } catch (error) {
      // 기타 예외 발생 시 이전 세션 응답 보호
      if (!_canContinue(version, session)) {
        return;
      }

      // 현재 실제 저장된 로그인 정보 재검증
      if (!await _validateSession(version, session)) {
        return;
      }

      // 세션 검증 도중 로그아웃 및 계정 변경 보호
      if (!_canContinue(version, session)) {
        return;
      }

      debugPrint(
        '⚠️ 관리자 알림 조회 오류: '
        '${error.runtimeType}',
      );

      _scheduleRetry('관리자 알림 조회 중 오류가 발생했습니다.');
    } finally {
      _isRequestInProgress = false;

      // 이전 세션의 응답으로 새로운 조회 예약 금지
      if (_canContinue(version, session) && nextDelay != null) {
        _scheduleNext(nextDelay);
      }
    }
  }

  // ==========================================
  // 현재 로그인 세션 검증
  // ==========================================

  Future<bool> _validateSession(
    int version,
    AdminNotificationSession session,
  ) async {
    if (!_canContinue(version, session)) {
      return false;
    }

    final result = await session.validate();

    if (!_canContinue(version, session)) {
      return false;
    }

    switch (result) {
      case AdminNotificationSessionStatus.valid:
        return true;

      case AdminNotificationSessionStatus.changed:
        stop();
        return false;

      case AdminNotificationSessionStatus.forbidden:
        _terminateSession(
          AdminNotificationPollingStatus.forbidden,
          '관리자 알림 조회 권한이 없습니다.',
        );
        return false;

      case AdminNotificationSessionStatus.unavailable:
        _scheduleRetry('관리자 로그인 정보를 확인하지 못했습니다.');
        return false;

      case AdminNotificationSessionStatus.unsupported:
        stop();
        return false;
    }
  }

  // ==========================================
  // 신규 알림 대기열 등록
  // ==========================================

  void _enqueueEvents(List<AdminNotificationEvent> events) {
    if (events.isEmpty) {
      return;
    }

    final existingIds = _pendingEvents.map((event) => event.id).toSet();

    for (final event in events) {
      // 이미 처리한 이벤트 제외
      if (event.id <= _lastEventId) {
        continue;
      }

      // 대기열 중복 등록 방지
      if (!existingIds.add(event.id)) {
        continue;
      }

      _pendingEvents.add(event);
    }
  }

  // ==========================================
  // 관리자 알림 확인 처리
  // 현재 관리자 세션 재검증
  // ==========================================

  Future<bool> acknowledgeEvent(int eventId) async {
    final session = _session;

    if (!canAcknowledgeEvents || session == null || _pendingEvents.isEmpty) {
      return false;
    }

    // 현재 대기열 첫 번째 알림만 확인 가능
    if (_pendingEvents.first.id != eventId) {
      return false;
    }

    final version = _sessionVersion;

    // 현재 실제 저장된 관리자 인증정보 확인
    final result = await session.validate();

    // 검증 도중 로그아웃 및 계정 변경 보호
    if (!_isCurrentSession(version, session) || !canAcknowledgeEvents) {
      return false;
    }

    switch (result) {
      case AdminNotificationSessionStatus.valid:
        break;

      case AdminNotificationSessionStatus.changed:
      case AdminNotificationSessionStatus.unsupported:
        stop();
        return false;

      case AdminNotificationSessionStatus.forbidden:
        _terminateSession(
          AdminNotificationPollingStatus.forbidden,
          '관리자 알림 조회 권한이 없습니다.',
        );
        return false;

      case AdminNotificationSessionStatus.unavailable:
        // 153-15-4-1-5-5단계:
        // 기존 대기열은 보존하되 알림 노출 차단
        // 로그인 정보 재검증 및 서버 조회 재시도
        _scheduleRetry('관리자 로그인 정보를 확인하지 못했습니다.');

        return false;
    }

    // 비동기 검증 도중 다른 확인 요청이
    // 먼저 처리되었는지 다시 확인
    if (_pendingEvents.isEmpty || _pendingEvents.first.id != eventId) {
      return false;
    }

    _pendingEvents.removeAt(0);

    _notifySafely();

    return true;
  }

  // ==========================================
  // API 오류 유형별 처리
  // ==========================================

  void _handleApiError(AdminNotificationException error) {
    switch (error.type) {
      case AdminNotificationErrorType.unauthorized:
        _terminateSession(
          AdminNotificationPollingStatus.unauthorized,
          error.message,
        );
        break;

      case AdminNotificationErrorType.forbidden:
        _terminateSession(
          AdminNotificationPollingStatus.forbidden,
          error.message,
        );
        break;

      case AdminNotificationErrorType.badRequest:
        _cancelTimer();

        _setStatus(AdminNotificationPollingStatus.failed, error: error.message);
        break;

      case AdminNotificationErrorType.timeout:
      case AdminNotificationErrorType.network:
      case AdminNotificationErrorType.invalidResponse:
      case AdminNotificationErrorType.server:
        _scheduleRetry(error.message);
        break;
    }
  }

  // ==========================================
  // 일시적인 오류 발생 시 재시도
  // ==========================================

  // ==========================================
  // 153-15-4-1-5-5단계:
  // 일시적인 오류 발생 시 재시도
  // 상태 변경 중 이전 세션 Timer 예약 보호
  // ==========================================

  void _scheduleRetry(String message) {
    final session = _session;

    if (_isDisposed || !isActive || session == null) {
      return;
    }

    final version = _sessionVersion;

    _failureCount++;

    // 3초 → 6초 → 12초 → 24초 → 최대 30초
    final retrySeconds = switch (_failureCount) {
      1 => 3,
      2 => 6,
      3 => 12,
      4 => 24,
      _ => maxRetrySeconds,
    };

    _setStatus(AdminNotificationPollingStatus.retrying, error: message);

    // 상태 변경 알림 도중 로그아웃 또는 계정 변경 보호
    if (!_canContinue(version, session)) {
      return;
    }

    // 기존 기준점 및 알림 대기열 유지
    _scheduleNext(Duration(seconds: retrySeconds));
  }
  // ==========================================
  // 로그아웃 시작 시 즉시 일시 중단
  // ==========================================

  // ==========================================
  // 로그아웃 시작 시 즉시 일시 중단
  // ==========================================

  void pause() {
    if (_isDisposed) {
      return;
    }

    // 153-15-4-1-5-4-2단계:
    // 최초 관리자 세션 확보 중 로그아웃 보호
    // 기존 시작 요청은 무효화하되 복구 정보는 유지
    if (_isStarting && _session == null) {
      _cancelTimer();

      _sessionVersion++;

      _isStarting = false;

      _statusBeforePause = AdminNotificationPollingStatus.initializing;

      _errorBeforePause = null;

      _setStatus(AdminNotificationPollingStatus.paused);

      return;
    }

    // 이미 일시 중단된 상태는 유지
    if (_status == AdminNotificationPollingStatus.paused) {
      return;
    }

    if (_session == null) {
      return;
    }

    // 활성 조회 상태 및 failed 상태에서 일시 중단 허용
    if (!isActive && _status != AdminNotificationPollingStatus.failed) {
      return;
    }

    _cancelTimer();

    // 일시 중단 이전 상태 및 오류 보관
    _statusBeforePause = _status;
    _errorBeforePause = _lastError;

    // 진행 중인 이전 요청 응답 무효화
    _sessionVersion++;

    _isStarting = false;

    // 기준점 및 대기열은 복구를 위해 유지
    _setStatus(AdminNotificationPollingStatus.paused);
  }
  // ==========================================
  // 로그아웃 실패 후 동일 관리자 세션 복구
  // ==========================================

  // ==========================================
  // 로그아웃 실패 후 동일 관리자 세션 복구
  // ==========================================

  // ==========================================
  // 153-15-4-1-5-4-3단계:
  // 로그아웃 실패 후 동일 관리자 세션 복구
  //
  // 기존 세션 및 최초 세션 확보 중단 복구
  // 기존 기준점 및 알림 대기열 보호
  // ==========================================

  Future<bool> resume({
    required String? memberId,
    required String? token,
  }) async {
    if (!_isWebEnvironment ||
        _isDisposed ||
        _status != AdminNotificationPollingStatus.paused) {
      return false;
    }

    final previousSession = _session;

    // 기존 세션 또는 최초 세션 확보 대상 정보 사용
    final recoveryMemberId = previousSession?.memberId ?? _startingMemberId;

    final recoveryToken = previousSession?.token ?? _startingToken;

    if (recoveryMemberId == null ||
        recoveryToken == null ||
        recoveryToken.trim().isEmpty) {
      stop();
      return false;
    }

    // 로그아웃 과정에서 확보한 인증정보가 있다면
    // 기존 Polling 대상과 반드시 일치해야 함
    if ((memberId != null && memberId != recoveryMemberId) ||
        (token != null && token != recoveryToken)) {
      stop();
      return false;
    }

    final version = _sessionVersion;

    AdminNotificationSession? recoveredSession;

    if (previousSession == null) {
      // 최초 관리자 세션 확보 도중 중단된 경우
      recoveredSession = await _captureSession(
        expectedMemberId: recoveryMemberId,
        expectedToken: recoveryToken,
      );

      // 복구 도중 로그아웃 성공 또는 계정 변경 보호
      if (_isDisposed ||
          _sessionVersion != version ||
          _status != AdminNotificationPollingStatus.paused ||
          _session != null) {
        return false;
      }

      // 인증정보 확인 실패 시 알림 노출 금지
      if (recoveredSession == null) {
        return false;
      }
    } else {
      // 기존 관리자 세션 재검증
      final result = await previousSession.validate();

      if (!_isCurrentSession(version, previousSession) ||
          _status != AdminNotificationPollingStatus.paused) {
        return false;
      }

      // 저장소 일시 오류 시 기존 세션 및 대기열 보존
      if (result == AdminNotificationSessionStatus.unavailable) {
        return false;
      }

      if (result == AdminNotificationSessionStatus.forbidden) {
        _terminateSession(
          AdminNotificationPollingStatus.forbidden,
          '관리자 알림 조회 권한이 없습니다.',
        );

        return false;
      }

      if (result != AdminNotificationSessionStatus.valid) {
        stop();
        return false;
      }

      recoveredSession = previousSession;
    }

    // 복구 완료 직전 현재 상태 재확인
    if (_isDisposed ||
        _sessionVersion != version ||
        _status != AdminNotificationPollingStatus.paused) {
      return false;
    }

    // 기존 비동기 복구 요청 무효화
    _sessionVersion++;

    final resumedVersion = _sessionVersion;

    _session = recoveredSession;

    _isStarting = false;
    _startingMemberId = null;
    _startingToken = null;

    // 일시 중단 이전 상태 및 오류 확보
    final previousStatus = _statusBeforePause;
    final previousError = _errorBeforePause;

    _statusBeforePause = null;
    _errorBeforePause = null;

    // 기존 HTTP 400 등으로 중단된 상태는
    // 자동 조회를 임의로 재개하지 않음
    if (previousStatus == AdminNotificationPollingStatus.failed) {
      _setStatus(AdminNotificationPollingStatus.failed, error: previousError);

      return _isCurrentSession(resumedVersion, recoveredSession);
    }

    _failureCount = 0;

    // 153-15-4-1-5-5단계:
    // 로그아웃 실패 복구 직후 기존 알림 노출 차단
    // 서버 권한 재검증 및 정상 응답 수신 후 노출 허용
    // 기존 기준점과 대기열은 그대로 유지
    _setStatus(AdminNotificationPollingStatus.initializing);

    // 상태 변경 알림 도중 세션이 변경된 경우
    // 이전 복구 요청으로 Timer를 예약하지 않음
    if (!_canContinue(resumedVersion, recoveredSession)) {
      return false;
    }

    // 기존 기준점부터 즉시 조회 재개
    // 기준점이 없다면 최초 기준점 조회 진행
    _scheduleNext(Duration.zero);

    return true;
  }

  // ==========================================
  // 인증 또는 권한 오류에 따른 세션 종료
  // ==========================================

  void _terminateSession(
    AdminNotificationPollingStatus status,
    String message,
  ) {
    _cancelTimer();

    _sessionVersion++;

    _isStarting = false;

    _session = null;

    _startingMemberId = null;
    _startingToken = null;

    _statusBeforePause = null;
    _errorBeforePause = null;

    _hasBaseline = false;
    _lastEventId = 0;
    _failureCount = 0;

    _pendingEvents.clear();

    _setStatus(status, error: message);
  }

  // ==========================================
  // 로그아웃 및 계정 변경 시 완전 종료
  // ==========================================

  void stop() {
    _cancelTimer();

    // 이전 요청 응답 무효화
    _sessionVersion++;

    _isStarting = false;

    _session = null;

    _startingMemberId = null;
    _startingToken = null;

    _statusBeforePause = null;
    _errorBeforePause = null;

    _hasBaseline = false;
    _lastEventId = 0;
    _failureCount = 0;

    _pendingEvents.clear();

    // 진행 중인 HTTP 요청 여부는
    // 실제 요청이 종료될 때 finally에서 해제
    _setStatus(AdminNotificationPollingStatus.stopped);
  }

  // ==========================================
  // 서비스 자원 정리
  // ==========================================

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;

    _cancelTimer();

    _sessionVersion++;

    _isStarting = false;

    _session = null;

    _startingMemberId = null;
    _startingToken = null;

    _statusBeforePause = null;
    _errorBeforePause = null;

    _pendingEvents.clear();

    super.dispose();
  }
}

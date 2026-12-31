// ==========================================
// 153-15-6-4-4-9-1단계:
// 내 정보 조회 전용 회원정보 모델
//
// GET /api/members/me 응답 처리
// 기존 회원가입 및 로그인 모델과 독립
// 개인정보 로컬 저장 없음
// ==========================================

class MemberProfile {
  final int memberId;
  final String name;
  final String phoneNumber;

  const MemberProfile({
    required this.memberId,
    required this.name,
    required this.phoneNumber,
  });

  // ==========================================
  // 서버 JSON 응답을 회원정보 모델로 변환
  // ==========================================

  factory MemberProfile.fromJson(Map<String, dynamic> json) {
    final memberId = json['memberId'];
    final name = json['name'];
    final phoneNumber = json['phoneNumber'];

    // 회원번호 유효성 검증
    if (memberId is! int || memberId <= 0) {
      throw const FormatException('회원번호가 올바르지 않습니다.');
    }

    // 회원 이름 유효성 검증
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('회원 이름이 올바르지 않습니다.');
    }

    // 휴대폰 번호 유효성 검증
    if (phoneNumber is! String || phoneNumber.trim().isEmpty) {
      throw const FormatException('휴대폰 번호가 올바르지 않습니다.');
    }

    return MemberProfile(
      memberId: memberId,
      name: name,
      phoneNumber: phoneNumber,
    );
  }
}

import 'dart:typed_data';

import '../../domain/attribution/attribution.dart';
import 'people_models.dart';

/// 服务器说自己会什么。没声明的，页面上就没有入口，也不发送新字段。
abstract final class PeopleFeature {
  static const profiles = 'profiles-v1';
  static const equal = 'book-equal-v1';
  static const people = 'people-v1';
  static const attribution = 'bill-attribution-v1';
  static const leave = 'book-leave-v1';
}

/// 人员信息从哪里来。正式的实现等后端一期完成后接；现在只有预览和测试用的假的。
///
/// 出错时抛 `ApiFailure`，断网也一样；页面照它的话显示。
abstract interface class PeopleSource {
  Set<String> get features;

  /// 和 [after] 一样时返回 null。
  Future<PeopleSnapshot?> people({String? after});

  // 我的资料
  Future<MyProfile> profile();
  Future<MyProfile> rename(String? displayName);
  Future<MyProfile> setAvatar(Uint8List image);
  Future<MyProfile> removeAvatar();
  Future<Uint8List?> avatar(String userId);

  /// 改密码；返回还有几把 AI 密钥能用。
  Future<int> changePassword({required String now, required String next});

  /// 停掉所有 AI 密钥。
  Future<void> stopAiKeys();

  // 我的人物
  Future<List<MyPerson>> persons();
  Future<List<MyPerson>> addPerson(String id, String name);
  Future<List<MyPerson>> editPerson(
    String id, {
    String? name,
    bool? archived,
    (String?,)? linked,
  });

  // 一本账
  Future<void> setMine(String bookId, {bool? openEdits, bool? proxy});
  Future<PeopleInvite> invite(String bookId);
  Future<List<OpenInvite>> invites(String bookId);
  Future<void> withdrawInvite(String bookId, String inviteId);
  Future<void> askToRemove(String bookId, String userId);
  Future<void> answer(String bookId, String requestId, {required bool approve});
  Future<void> withdraw(String bookId, String requestId);
  Future<void> letEdit(String bookId, String userId);
  Future<InvitePreview> preview(String code);
  Future<String> join(String code);
  Future<void> leave(String bookId, LeaveChoice choice);

  /// 迁移时补上的旧账归属，已同步的客户端要单独取一次。
  Future<Map<String, BillAttribution>> attributions(String bookId);
  Future<List<DepartedBill>> departed(String bookId, String departureId);
}

import 'dart:typed_data';

import '../../core/config/data_space.dart';
import '../../domain/attribution/attribution.dart';
import 'people_models.dart';

/// 服务器说自己会什么。没声明的，页面上就没有入口，也不发送新字段。
abstract final class PeopleFeature {
  static const profiles = 'profiles-v1';
  static const equal = 'book-equal-v1';
  static const people = 'people-v1';
  static const attribution = 'bill-attribution-v1';
  static const leave = 'book-leave-v1';
  static const favors = 'favors-v1';
  static const close = 'account-close-grace-v1';
  static const activity = 'book-activity-v1';
}

/// 人员信息从哪里来。正式应用用 `HttpPeopleSource`，预览和测试用内存里假的。
///
/// 出错时抛 `ApiFailure`，断网也一样；页面照它的话显示。
abstract interface class PeopleSource {
  /// 服务器会什么；还没连上时为 null，沿用上次记下的。
  Set<String>? get features;

  /// 以后的请求都是给这个账号的；换了账号，没发完的会停下。
  void bind(DataSpace space);

  /// 和 [after] 一样时返回 null。
  Future<PeopleSnapshot?> people({String? after});

  // 我的资料
  Future<MyProfile> profile();
  Future<MyProfile> rename(String? displayName);
  Future<MyProfile> setAvatar(Uint8List image);
  Future<MyProfile> removeAvatar();
  Future<Uint8List?> avatar(String userId);

  /// 改密码，其他设备随即退出；返回还有几把 AI 密钥能用。
  Future<int> changePassword({
    required String now,
    required String next,
    bool stopAi = false,
  });

  /// 注销会带走什么，和申请注销。申请后这里的登录立刻失效，返回哪天开始清理，
  /// 在那之前可以反悔。
  Future<ClosePreview> closing();
  Future<DateTime> closeAccount({
    required String username,
    required String password,
  });

  // 我的人物
  Future<List<MyPerson>> persons();
  Future<List<MyPerson>> addPerson(String id, String name);
  Future<List<MyPerson>> editPerson(
    String id, {
    String? name,
    bool? archived,
    (String?,)? linked,
  });
  Future<List<MyPerson>> removePerson(String id);

  // 人情，和请不在一本账里的人同意被标上
  Future<FavorChanges> favors({String? after});
  Future<Favor> addFavor(Favor favor);
  Future<Favor> editFavor(Favor favor);
  Future<void> removeFavor(String id);
  Future<KnowLink> askToKnow(String personId);
  Future<void> withdrawKnow(String personId);
  Future<KnowPreview> previewKnow(String code);
  Future<void> acceptKnow(String code);
  Future<List<KnownBy>> knownBy();
  Future<void> stopKnown(String id);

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
  Future<LeavePreview> leaving(String bookId);
  Future<PeopleDeparture> leave(String bookId, LeaveChoice choice);

  /// 迁移时补上的旧账归属，已同步的客户端要单独取一次。
  Future<Map<String, BillAttribution>> attributions(String bookId);
  Future<List<DepartedBill>> departed(String bookId, String departureId);

  /// 最近谁动了什么，从 [before] 往前数；和把误删的一笔找回来，返回新的编号。
  Future<BookNewsPage> news(String bookId, {int? before});
  Future<String> restoreBill(String bookId, String billId);
}

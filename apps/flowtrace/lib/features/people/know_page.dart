import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/people/people_models.dart';
import '../../data/people/people_source.dart';
import '../../ui/ui.dart';
import 'link_page.dart';
import 'people_shell.dart';

/// 有人想在自己的「人物」里标上我：同意之前，对方什么都不会知道。
class KnowPage extends StatefulWidget {
  const KnowPage({required this.app, required this.code, super.key});
  final AppController app;
  final String code;
  @override
  State<KnowPage> createState() => _KnowPageState();
}

class _KnowPageState extends LinkPageState<KnowPage, KnowPreview> {
  @override
  AppController get app => widget.app;
  @override
  String get title => '认识一下';
  @override
  Future<KnowPreview> look(PeopleSource source, String code) =>
      source.previewKnow(code);

  @override
  void initState() {
    super.initState();
    code = widget.code;
  }

  Future<void> _agree(String name) async {
    final done = await perform(
      () => app.people.act((source) => source.acceptKnow(widget.code)),
      done: '好了，$name可以标上你了',
    );
    if (done && mounted) Navigator.pop(context);
  }

  Widget _after() => FtBlock(
    '同意以后',
    children: [
      PeopleSay('对方在自己的人物里看得到你的昵称，知道那个人就是你。'),
      PeopleSay('看不到你的账、余额，也不能替你记账。'),
      PeopleSay('随时可以在“我的 → 人物”里去掉。'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (!signed) {
      return signIn(lead: '有人想标上你', text: '登录以后就能看到是谁', after: _after());
    }
    final found = this.found;
    if (found == null) return unread('这个链接打不开');
    final day = momentWords(
      found.expiresAt,
      DateTime.now().toIso8601String().substring(0, 10),
    );
    return FtTopPage(
      title: title,
      maxWidth: FlowLayout.isWide(context) ? 640 : FlowLayout.page,
      figure: FtTopFigure(
        lead: '${found.name}想标上你',
        text: '在自己的人物里写明那是你，链接到$day有效',
        inline: false,
      ),
      picture: FtFaces(
        people: [
          FtFacing(
            'by',
            found.name,
            FtFace(found.name, photo: found.photo, size: 64),
          ),
          const FtFacing('me', '你', FtFace.blank(size: 64), faint: true),
        ],
      ),
      bottom: FtActionBar(
        button: Row(
          children: [
            Expanded(
              child: FtButton.quiet(
                '不用了',
                key: const Key('know-no'),
                expand: true,
                onPressed: busy ? null : () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: FlowSpace.x3),
            Expanded(
              child: FtButton(
                '同意',
                key: const Key('know-yes'),
                expand: true,
                busy: busy,
                onPressed: busy ? null : () => _agree(found.name),
              ),
            ),
          ],
        ),
      ),
      children: [_after()],
    );
  }
}

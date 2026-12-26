import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../ui.dart';

/// 组件陈列页（路由 `/ui-gallery`，应用里不放入口）。
///
/// 新增组件时在这里加一个示例；做页面时先在这里找现成的控件。
class UiGalleryPage extends StatefulWidget {
  const UiGalleryPage({super.key});
  @override
  State<UiGalleryPage> createState() => _UiGalleryPageState();
}

class _UiGalleryPageState extends State<UiGalleryPage> {
  String _kind = 'expense';
  String _filter = 'all';
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    _photo?.dispose();
    super.dispose();
  }

  final _crop = FtCropController();
  ui.Image? _photo;

  /// 示例照片：上下两块颜色，看得出圈住了哪里。
  ui.Image _sample(FlowTokens t) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(const Rect.fromLTWH(0, 0, 90, 60), Paint()..color = t.surface2)
      ..drawRect(const Rect.fromLTWH(0, 60, 90, 60), Paint()..color = t.line);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(90, 120);
    picture.dispose();
    return image;
  }

  bool _busy = false;
  bool _asking = false, _wipe = false;
  Object? _payer;
  final _unseen = <String>{};
  int? _mark;
  Object? _part, _cup = 'all', _word;
  int? _beat;
  double _limit = 80;
  (int, int) _range = (4, 22);
  int _at = 6, _day = 15;
  bool _open = false;
  String _week = 'mon';
  final _lit = <Object>{'read', 'write'};
  String _option = 'all';
  String _color = FtColorSwatch.palette.first;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    Widget swatch(String name, Color color) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(FlowRadius.glyph),
            border: Border.all(color: t.line),
          ),
        ),
        const SizedBox(height: 4),
        Text(name, style: FlowText.tag.copyWith(color: t.ink2)),
      ],
    );
    return FtPage(
      title: '界面组件',
      children: [
        const FtSectionHeader('颜色令牌', caption: 'context.ft'),
        Padding(
          padding: ftPagePadding(context),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              swatch('ground', t.ground),
              swatch('surface', t.surface),
              swatch('surface2', t.surface2),
              swatch('line', t.line),
              swatch('ink', t.ink),
              swatch('ink2', t.ink2),
              swatch('ink3', t.ink3),
              swatch('accent', t.accent),
              swatch('income', t.income),
              swatch('danger', t.danger),
            ],
          ),
        ),
        const FtSectionHeader('账本颜色', caption: 'FtColorSwatch'),
        Padding(
          padding: ftPagePadding(context),
          child: Wrap(
            children: [
              for (final color in FtColorSwatch.palette)
                FtColorSwatch(
                  color,
                  selected: _color == color,
                  onTap: () => setState(() => _color = color),
                ),
            ],
          ),
        ),
        const FtSectionHeader('顶部和走势线', caption: 'FtTopArea / FtTrace'),
        FtTopArea(
          child: Padding(
            padding: ftPagePadding(context, top: 14, bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              verticalDirection: VerticalDirection.up,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: FtOptions<String>(
                    options: const [
                      FtOption('all', '全部'),
                      FtOption('food', '餐饮', detail: '1,038'),
                      FtOption('home', '居住', detail: '2,800'),
                    ],
                    selected: _option,
                    onSelected: (value) => setState(() => _option = value),
                  ),
                ),
                FtTrace(
                  data: const FtTraceData(
                    id: 'gallery',
                    slots: 12,
                    upto: 8,
                    values: [0, 8, 20, 24, 40, 46, 60, 64, 72],
                    before: [0, 4, 10, 30, 34, 38, 50, 58, 66, 70, 78, 84, 88],
                    limit: 100,
                    pace: true,
                    beforeText: '11月',
                    limitText: '预算 100',
                    firstText: '1日 8',
                  ),
                  height: 124,
                  mark: _mark,
                  semanticLabel: '示例走势',
                  describe: (slot) => slot == null ? '到今天 72' : '第 $slot 天',
                  onPick: (slot, done) => setState(() => _mark = slot),
                ),
                const FtTopFigure(
                  lead: '花了',
                  value: '72.00',
                  text: '比11月同期多 6.00',
                ),
              ],
            ),
          ),
        ),
        const FtSectionHeader('流水', caption: 'FtDayBlock / FtBillLine'),
        const FtDayBlock(
          day: '24',
          word: '周四',
          children: [
            FtBillLine(title: '地铁', detail: '交通', amount: '4.00', yuan: 4),
            FtBillLine(title: '午饭', detail: '餐饮', amount: '29.00', yuan: 29),
            FtBillLine(title: '晚饭', detail: '餐饮', amount: '238.00', yuan: 238),
            FtBillLine(
              title: '房租',
              detail: '居住',
              amount: '2,800.00',
              yuan: 2800,
            ),
            FtBillLine(
              title: '收到红包',
              amount: '+200.00',
              yuan: 200,
              tone: FtTone.income,
            ),
            FtBillLine(
              title: '开关面板',
              detail: '装修，没写谁付',
              amount: '215.00',
              yuan: 215,
              faint: true,
            ),
            FtBillLine(
              title: '定制柜尾款',
              detail: '阿宁的快照',
              amount: '3,200.00',
              yuan: 3200,
              hollow: true,
            ),
          ],
        ),
        const FtSectionHeader('等你看一眼', caption: 'FtAsks / FtAsk'),
        FtAsks(
          children: [
            FtAsk(
              text: '3 笔记成你付的',
              value: '978.00',
              open: _asking,
              onTap: () => setState(() => _asking = !_asking),
              children: [
                FtAskRow(
                  title: '踢脚线',
                  detail: '阿宁记，12月14日',
                  warning: '金额改过，看看对不对',
                  amount: '640.00',
                  answers: [
                    FtAnswer('没错', onPressed: () {}),
                    FtAnswer('不是我付的', onPressed: () {}),
                  ],
                ),
              ],
            ),
            FtAsk(text: '合租还没核对完，没算进来', onTap: () {}),
          ],
        ),
        const FtSectionHeader('人', caption: 'FtFace'),
        Padding(
          padding: ftPagePadding(context),
          child: const Wrap(
            spacing: FlowSpace.x3,
            children: [
              FtFace('xiaoman', size: 56),
              FtFace('aning', size: 56),
              FtFace('ajie', size: 56),
              FtFace.person('mom', size: 56),
              FtFace.blank(size: 56),
            ],
          ),
        ),
        FtTopArea(
          child: FtPad(
            top: FlowSpace.x5,
            bottom: FlowSpace.x5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FtColumns(
                  selected: _payer,
                  onSelected: (who) => setState(() => _payer = who),
                  columns: const [
                    FtColumn('me', '我', 1, text: '8,620'),
                    FtColumn('aning', '阿宁', .6, text: '5,340'),
                    FtColumn(
                      'mom',
                      '妈妈',
                      .3,
                      text: '2,400',
                      fill: FtFill.outline,
                    ),
                    FtColumn(
                      'none',
                      '没写',
                      .1,
                      text: '800',
                      fill: FtFill.hatched,
                    ),
                  ],
                ),
                const SizedBox(height: FlowSpace.x5),
                const FtFaces(
                  people: [
                    FtFacing('mom', '妈妈', FtFace.person('mom', size: 56)),
                    FtFacing('new', '加一个', FtFace.blank(size: 56), faint: true),
                  ],
                ),
              ],
            ),
          ),
        ),
        FtNotice(
          leading: const FtFace('ajie'),
          title: '阿杰想请一个人加入',
          detail: '你点头后，邀请才能用',
          answers: [
            FtAnswer('同意', onPressed: () {}),
            FtAnswer('不同意', onPressed: () {}),
          ],
        ),
        for (final (wipe, title, note) in const [
          (false, '回到我的账本', '你的花销和账户余额都不变'),
          (true, '一笔勾销', '从你这里删掉，不能找回'),
        ])
          FtWay(
            title: title,
            note: note,
            selected: _wipe == wipe,
            onTap: () => setState(() => _wipe = wipe),
            child: FtChoice('新建一本“装修”', selected: true, onTap: () {}),
          ),
        const Padding(
          padding: EdgeInsets.all(FlowSpace.x5),
          child: Center(child: FtQr('https://example.test/', says: '示例二维码')),
        ),
        Padding(
          padding: const EdgeInsets.all(FlowSpace.x5),
          child: Center(
            child: FtCrop(
              image: _photo ??= _sample(t),
              controller: _crop,
              size: 160,
            ),
          ),
        ),
        const FtSectionHeader('看哪些账本', caption: 'showFtPanel / FtBookPick'),
        FtBookPick(
          books: [
            for (final (id, name, note) in const [
              ('home', '日常', null),
              ('deco', '装修', '和阿宁一起'),
              ('trip', '国庆旅行', '已归档'),
            ])
              FtBookChoice(id, name, note: note, on: !_unseen.contains(id)),
          ],
          onToggle: (id) => setState(
            () => _unseen.remove(id) || _unseen.length == 2 || _unseen.add(id),
          ),
          onOnly: (id) => setState(
            () => _unseen
              ..clear()
              ..addAll({'home', 'deco', 'trip'}.difference({id})),
          ),
          onAll: () => setState(_unseen.clear),
        ),
        const FtSectionHeader(
          '记账表单',
          caption: 'FtCell / FtInputCell / FtKeypad',
        ),
        Padding(
          padding: ftPagePadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FtCell(label: '日期', value: '今天', onTap: () {}),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FtCell(
                      label: '账户',
                      empty: '不关联',
                      active: true,
                      onTap: () {},
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FtInputCell(
                label: '备注',
                controller: _note,
                lines: 3,
                hint: '买了什么',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  FtChoice('午饭', detail: '29', onTap: () {}),
                  FtChoice('出差', selected: true, onTap: () {}),
                ],
              ),
              FtKeypad(
                onKey: (_) {},
                done: '完成',
                onDone: () {},
                again: '再记',
                onAgain: () {},
              ),
            ],
          ),
        ),
        const FtSectionHeader('大数字', caption: 'FtHeroBlock'),
        FtHeroBlock(
          children: [
            const FtHeroNumber(label: '12月支出', prefix: '¥', value: '5,039.10'),
            const SizedBox(height: FlowSpace.x4),
            const FtKeyValues([
              FtKeyValue('收入', '12,200.00', tone: FtTone.income),
              FtKeyValue('结余', '7,160.90'),
            ]),
            const SizedBox(height: FlowSpace.x5),
            const FtMeter(value: .84, left: '预算 6,000.00', right: '还剩 960.90'),
            const SizedBox(height: FlowSpace.x4),
            const FtMeter(
              value: 1.2,
              over: true,
              left: '预算 6,000.00',
              right: '超出 1,200.00',
            ),
          ],
        ),
        const FtSectionHeader('账单行', caption: 'FtDayHeader / FtLedgerRow'),
        const FtDayHeader(
          title: '今天',
          caption: '12月20日 周日',
          trailing: '支出 48.00　收入 200.00',
        ),
        FtLedgerRow(
          leading: FtGlyph.of('餐饮'),
          title: '餐饮',
          subtitle: '早午餐 · 微信零钱',
          trailing: const FtAmount('−48.00'),
          onTap: () {},
        ),
        FtLedgerRow(
          leading: FtGlyph.of('工资', glyph: '薪', tone: FtGlyphTone.income),
          title: '工资',
          subtitle: '12月工资 · 招行储蓄卡',
          trailing: const FtAmount('+12,000.00', tone: FtTone.income),
          onTap: () {},
        ),
        FtLedgerRow(
          leading: FtGlyph.of('购物'),
          title: '购物',
          tag: '退款',
          subtitle: '原支出 11月11日 衣服',
          trailing: const FtAmount('+408.20', tone: FtTone.refund),
          highlight: true,
          divider: false,
          onTap: () {},
        ),
        const FtSectionHeader('菜单', caption: 'FtMenuButton'),
        FtListItem(
          title: '更多操作',
          subtitle: '开启液态玻璃后，菜单是一小块玻璃',
          trailing: FtMenuButton<int>(
            tooltip: '示例菜单',
            onSelected: (_) {},
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1, child: Text('编辑')),
              PopupMenuItem(value: 2, child: Text('复制')),
            ],
          ),
        ),
        const FtSectionHeader('字标', caption: 'FtGlyph'),
        Padding(
          padding: ftPagePadding(context),
          child: const Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FtGlyph('餐', size: FtGlyphSize.small),
              FtGlyph('交'),
              FtGlyph('薪', tone: FtGlyphTone.income),
              FtGlyph('购', tone: FtGlyphTone.accent),
              FtGlyph('宵', tone: FtGlyphTone.pending),
              FtGlyph('钱', size: FtGlyphSize.large),
              FtGlyph('', icon: Icons.swap_horiz_rounded),
            ],
          ),
        ),
        const FtSectionHeader('按钮', caption: 'FtButton'),
        Padding(
          padding: ftPagePadding(context),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FtButton('导入 105 笔', onPressed: () {}),
              FtButton.quiet('撤销这次导入', onPressed: () {}),
              FtButton.text(
                '复制诊断信息',
                icon: Icons.copy_rounded,
                onPressed: () {},
              ),
              FtButton.danger(
                '删除',
                icon: Icons.delete_outline_rounded,
                onPressed: () {},
              ),
              FtButton('正在导入…', busy: true, onPressed: () {}),
              const FtButton('请先完成上方选择', onPressed: null),
            ],
          ),
        ),
        const FtSectionHeader(
          '选择',
          caption: 'FtSegmented / FtFilterChip / FtPillButton / FtTag',
        ),
        Padding(
          padding: ftPagePadding(context, bottom: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FtSegmented<String>(
              segments: const [
                ('expense', '支出'),
                ('income', '收入'),
                ('transfer', '转账'),
              ],
              selected: _kind,
              onChanged: (v) => setState(() => _kind = v),
            ),
          ),
        ),
        FtChipRow(
          children: [
            for (final (key, label, count) in const [
              ('all', '全部', 105),
              ('expense', '支出', 97),
              ('income', '收入', 5),
              ('refund', '退款', 3),
            ])
              FtFilterChip(
                label,
                count: count,
                selected: _filter == key,
                onTap: () => setState(() => _filter = key),
              ),
          ],
        ),
        Padding(
          padding: ftPagePadding(context, top: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FtPillButton('今天', onTap: () {}),
              FtPillButton('微信零钱', onTap: () {}),
              FtPillButton('更多', icon: Icons.tune_rounded, onTap: () {}),
              const FtTag('同名'),
              const FtTag('将新建', tone: FtTagTone.accent),
              const FtTag('有冲突', tone: FtTagTone.danger),
              const FtTag('已关联', tone: FtTagTone.income),
            ],
          ),
        ),
        const FtSectionHeader(
          '标签与条件',
          caption: 'FtTagChip / FtConditionChip / FtNoteField',
        ),
        FtChipRow(
          children: [
            FtTagChip('出差', color: '#2279D7', selected: true, onTap: () {}),
            FtTagChip('待报销', color: '#FF8800', onTap: () {}),
            FtTagChip('标签', create: true, onTap: () {}),
            FtConditionChip(
              '11月1日 – 11月30日',
              hint: '上个月',
              onTap: () {},
              onRemove: () {},
            ),
          ],
        ),
        Padding(
          padding: ftPagePadding(context, top: 12),
          child: FtNoteField(controller: _note, hint: '备注，输入 # 加标签'),
        ),
        const FtSectionHeader(
          '一页的顶部',
          caption:
              'FtTopPage 里放一张图：FtBand / FtRiver / FtBeat / FtStairs / FtCups / FtStems / FtWave / FtLamps',
        ),
        FtTopArea(
          child: Padding(
            padding: ftPagePadding(context, top: 14, bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FtSearchField(controller: _note, hint: '搜账单'),
                const SizedBox(height: FlowSpace.x5),
                FtBand(
                  parts: const [
                    FtBandPart('home', '居住', 28),
                    FtBandPart('buy', '购物', 9),
                    FtBandPart('food', '餐饮', 10),
                  ],
                  selected: _part,
                  onSelected: (value) => setState(() => _part = value),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtRiver(
                  parts: const [
                    FtRiverPart('home', '居住', 28, amount: '2,800', yuan: 2800),
                    FtRiverPart('food', '餐饮', 10, amount: '1,038', yuan: 1038),
                    FtRiverPart('buy', '购物', 9, amount: '917', yuan: 917),
                    FtRiverPart('go', '交通', 1, amount: '106', yuan: 106),
                  ],
                  selected: _part,
                  onTap: (value) =>
                      setState(() => _part = value == _part ? null : value),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtBeat(
                  rows: const [
                    FtBeatRow('food', '餐饮', {
                      0: .2,
                      2: .3,
                      5: .6,
                      9: .3,
                      13: .7,
                    }),
                    FtBeatRow('buy', '购物', {4: .8, 11: .7}),
                    FtBeatRow('home', '居住', {0: 1}),
                  ],
                  slots: 20,
                  upto: 15,
                  at: _beat,
                  selected: _part,
                  ticks: const {0: '1日', 9: '10日'},
                  label: '看哪一天',
                  describe: (at) => at == null ? '整段时间' : '${at + 1}日',
                  onAt: (at) => setState(() => _beat = at),
                  onRow: (value) =>
                      setState(() => _part = value == _part ? null : value),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtStairs(
                  from: 4872,
                  fromText: '4,872',
                  toText: '5,484',
                  fromName: '11月',
                  toName: '12月',
                  steps: const [
                    FtStair('food', '餐饮', 611, text: '+611'),
                    FtStair('buy', '购物', 99, text: '+99'),
                    FtStair('go', '交通', -98, text: '−98'),
                  ],
                  selected: _part,
                  onSelected: (value) => setState(() => _part = value),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtCups(
                  cups: [
                    FtCup(
                      'all',
                      '全部',
                      54 / _limit,
                      text: '${(5400 / _limit).round()}%',
                    ),
                    const FtCup('food', '餐饮', .87, text: '87%'),
                    const FtCup('buy', '购物', 1.1, text: '110%'),
                    const FtCup('go', '交通', .1, text: '10%'),
                  ],
                  due: .8,
                  dueText: '今天该到 80%',
                  selected: _cup,
                  onSelected: (value) => setState(() => _cup = value),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtStems(
                  slots: 30,
                  label: '哪些日子有账',
                  ticks: const {0: '12月1日', 14: '15日'},
                  stems: [
                    for (var i = 0; i < 30; i += 2)
                      (slot: i, size: .2 + (i % 7) / 10, strong: i > 8),
                  ],
                  range: _range,
                  onRange: (from, to) => setState(() => _range = (from, to)),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtWave(
                  values: const [40, 38, 52, 50, 47, 60, 58],
                  at: _at,
                  label: '余额',
                  describe: (i) => '第 ${i + 1} 天',
                  onAt: (i) => setState(() => _at = i),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtLamps(
                  lamps: [
                    for (final (value, tag) in const [
                      ('read', '账单'),
                      ('write', '记账'),
                      ('delete', '删除'),
                    ])
                      FtLamp(
                        value,
                        tag,
                        on: _lit.contains(value),
                        says: tag,
                        fixed: value == 'read',
                      ),
                  ],
                  onToggle: (value) => setState(
                    () => _lit.contains(value)
                        ? _lit.remove(value)
                        : _lit.add(value),
                  ),
                ),
                const SizedBox(height: FlowSpace.x5),
                FtShelf(
                  onAdd: () {},
                  children: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FtSpine(
                        name: '日常生活',
                        weight: 1,
                        selected: true,
                        onTap: () {},
                      ),
                      const SizedBox(width: 5),
                      FtSpine(
                        name: '旅行',
                        weight: .3,
                        selected: false,
                        onTap: () {},
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: FlowSpace.x5),
                const FtSweep(),
              ],
            ),
          ),
        ),
        FtSplit(
          columns: [
            [
              FtBlock(
                '正文里的一段',
                note: 'FtBlock / FtLine / FtMore',
                children: [
                  FtLine(
                    title: '餐饮',
                    note: '12 笔',
                    amount: '1,038.00',
                    yuan: 1038,
                    expanded: _open,
                    onTap: () => setState(() => _open = !_open),
                  ),
                  FtMore(
                    open: _open,
                    child: FtBoard(
                      child: FtDoing(
                        children: [
                          FtButton.quiet('改名', onPressed: () {}),
                          FtButton.danger('删除', onPressed: () {}),
                        ],
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: FlowSpace.x3),
                    child: FtMiniBand(
                      parts: [(part: .4, tone: FtBandTone.plain, faded: false)],
                      track: true,
                    ),
                  ),
                  FtLimit(
                    used: 54,
                    limit: _limit,
                    scale: 100,
                    least: 30,
                    label: '每月最多',
                    value: '${_limit.round()}',
                    usedText: '已经花了 54',
                    onChanged: (value) => setState(() => _limit = value),
                  ),
                  FtWords(
                    words: const [
                      FtWord('rent', '房租', yuan: 2800),
                      FtWord('lunch', '午饭', yuan: 185, count: 7),
                      FtWord('metro', '地铁', yuan: 24, count: 6),
                    ],
                    selected: _word,
                    onTap: (value) =>
                        setState(() => _word = value == _word ? null : value),
                  ),
                  const FtDotStrip(at: {0, 4, 9, 12}, slots: 20, upto: 15),
                  const FtWeekBars(
                    days: [
                      (name: '一', text: '85', value: 85),
                      (name: '六', text: '244', value: 244),
                      (name: '日', text: '120', value: 120),
                    ],
                  ),
                  FtMonthTable(
                    months: const [
                      (value: '11', name: '11月', here: false),
                      (value: '12', name: '12月', here: true),
                    ],
                    rows: const [
                      (
                        value: 'food',
                        name: '餐饮',
                        cells: [
                          (text: '893', yuan: 893),
                          (text: '1,038', yuan: 1038),
                        ],
                      ),
                    ],
                    total: const [
                      (text: '893', yuan: 893),
                      (text: '1,038', yuan: 1038),
                    ],
                    onMonth: (_) {},
                  ),
                  FtTiles(
                    children: [
                      FtTile(
                        lead: true,
                        label: '从钱迹导入',
                        value: '大约一分钟',
                        onTap: () {},
                      ),
                      FtTile(label: '分类', value: '15 个', onTap: () {}),
                      FtTile(label: '标签', value: '6 个', onTap: () {}),
                    ],
                  ),
                ],
              ),
            ],
            [
              FtBlock(
                '选一个',
                note: 'FtOptionItem / FtDayPick',
                children: [
                  FtOptionItem<String>(
                    title: '每周从',
                    value: _week,
                    options: const [
                      FtOption('mon', '周一'),
                      FtOption('sun', '周日'),
                    ],
                    onChanged: (value) => setState(() => _week = value),
                  ),
                  FtDayPick(
                    selected: _day,
                    onSelected: (value) => setState(() => _day = value),
                  ),
                  const FtSecret(label: '只给看一次', value: 'preview-7Q2mX4kP'),
                  FtVersus(
                    sides: [
                      FtVersusSide(
                        who: '这台设备上',
                        title: '午饭',
                        amount: '29.00',
                        yuan: 29,
                        action: '留这个',
                        onTap: () {},
                      ),
                      FtVersusSide(
                        who: '服务器上',
                        title: '午饭',
                        amount: '32.00',
                        yuan: 32,
                        action: '留这个',
                        onTap: () {},
                      ),
                    ],
                  ),
                  const FtSample(
                    lead: '花了',
                    value: '238.00',
                    children: [Text('平安夜晚饭')],
                  ),
                  const FtFoot('一页最后的说明。'),
                ],
              ),
            ],
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: FlowSpace.x4),
          child: FtSelectionBar(
            label: '已选 3 笔',
            onClear: () {},
            actions: [FtButton.text('移动', onPressed: () {})],
          ),
        ),
        const FtSectionHeader('柱状图', caption: 'FtBarChart'),
        Padding(
          padding: ftPagePadding(context),
          child: FtBarChart(
            bars: [
              for (var i = 0; i < 31; i++)
                FtBar(
                  value: i > 19
                      ? 0
                      : const [
                              8,
                              0,
                              38,
                              64,
                              23,
                              459,
                              168,
                              9,
                              28,
                              89,
                              27,
                              37,
                              331,
                              68,
                              217,
                              46,
                              29,
                              162,
                              2800,
                              187,
                            ][i] *
                            100.0,
                  label: '12月${i + 1}日',
                  valueText:
                      '¥${const [8, 0, 38, 64, 23, 459, 168, 9, 28, 89, 27, 37, 331, 68, 217, 46, 29, 162, 2800, 187][i > 19 ? 0 : i]}.00',
                  axisLabel: i % 7 == 0 ? '${i + 1}日' : null,
                  highlight: i == 19,
                  future: i > 19,
                ),
            ],
            tickFormat: (v) => (v / 100).round().toString(),
          ),
        ),
        const FtSectionHeader('排行', caption: 'FtRankItem'),
        Padding(
          padding: ftPagePadding(context),
          child: const Column(
            children: [
              FtRankItem(
                glyph: '住',
                name: '居住',
                amount: '2,800.00',
                share: '56%',
                ratio: 1,
                first: true,
              ),
              FtRankItem(
                glyph: '购',
                name: '购物',
                amount: '917.00',
                share: '18%',
                ratio: .33,
              ),
            ],
          ),
        ),
        const FtSectionHeader('列表组', caption: 'FtGroup / FtListItem'),
        FtGroup(
          children: [
            FtListItem(
              feature: true,
              leading: const FtGlyph('钱', size: FtGlyphSize.large),
              title: '从钱迹导入',
              subtitle: '把以前的账单搬进流迹，大约一分钟',
              onTap: () {},
            ),
            FtListItem(title: '当前账本', value: '日常生活', onTap: () {}),
            FtListItem(title: '退出登录', danger: true, onTap: () {}),
          ],
        ),
        const FtSectionHeader(
          '流程与反馈',
          caption: 'FtStepBar / FtProgressList / FtBanner / FtSyncBadge',
        ),
        Padding(
          padding: ftPagePadding(context, bottom: 16),
          child: const FtStepBar(steps: ['选择文件', '核对分类', '确认导入'], current: 1),
        ),
        Padding(
          padding: ftPagePadding(context, bottom: 8),
          child: const FtProgressList(
            progress: .72,
            items: [
              ('上传文件', FtProgressState.done),
              ('读取账单　105 笔', FtProgressState.done),
              ('对照你的分类', FtProgressState.running),
            ],
          ),
        ),
        FtBanner(
          message: '刚从钱迹导入 105 笔账单',
          action: '撤销',
          onAction: () {},
          onClose: () {},
        ),
        Padding(
          padding: ftPagePadding(context),
          child: const Wrap(
            spacing: 12,
            children: [
              FtSyncBadge(state: FtSyncState.synced, text: '已同步'),
              FtSyncBadge(state: FtSyncState.pending, text: '1 笔待同步'),
              FtSyncBadge(state: FtSyncState.offline, text: '离线 · 3 笔待同步'),
              FtSyncBadge(state: FtSyncState.attention, text: '2 笔需要核对'),
            ],
          ),
        ),
        const FtSectionHeader(
          '弹层与提示',
          caption: 'showFtSheet / showFtConfirm / showFtToast',
        ),
        Padding(
          padding: ftPagePadding(context),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FtButton.quiet(
                '打开选择器',
                onPressed: () => showFtSheet<void>(
                  context,
                  title: '「宵夜」对应到',
                  builder: (sheet) => Column(
                    children: [
                      FtPickItem(
                        leading: const FtGlyph(
                          '宵',
                          size: FtGlyphSize.small,
                          tone: FtGlyphTone.pending,
                        ),
                        title: '新建分类「宵夜」',
                        subtitle: '支出分类，导入时一起创建',
                        selected: true,
                        onTap: () => Navigator.pop(sheet),
                      ),
                      const FtPickGroup('相近'),
                      FtPickItem(
                        leading: const FtGlyph('餐', size: FtGlyphSize.small),
                        title: '餐饮',
                        onTap: () => Navigator.pop(sheet),
                      ),
                    ],
                  ),
                ),
              ),
              FtButton.quiet(
                '确认对话框',
                onPressed: () => showFtConfirm(
                  context,
                  title: '撤销这次导入？',
                  message: '会删除这次导入的 105 笔账单和新建的分类。',
                  confirm: '撤销导入',
                ),
              ),
              FtButton.quiet(
                '轻提示',
                busy: _busy,
                onPressed: () => showFtToast(
                  context,
                  '已记一笔 · 餐饮 −32.50',
                  action: '撤销',
                  onAction: () => setState(() => _busy = false),
                ),
              ),
            ],
          ),
        ),
        const FtSectionHeader('空状态', caption: 'FtEmpty'),
        FtEmpty(
          label: '11月',
          title: '这个月还没有账单',
          message: '以前在钱迹记过账？把导出的文件导入进来，历史账单就都在这里了。',
          action: '从钱迹导入',
          onAction: () {},
          secondary: '记一笔',
          onSecondary: () {},
        ),
      ],
    );
  }
}

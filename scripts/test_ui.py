"""只读写专用测试包。以 UiTest 的组件 ID、页面文字和落盘记录验证完整路径。"""
import json
import os
import re
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

root = Path(__file__).resolve().parents[1]
main_bundle = json.loads((root / 'AppScope/app.json5').read_text())['app']['bundleName']
bundle = main_bundle + '.uitest'
directory = 'data/storage/el2/base/haps/entry/files'
snapshot = directory + '/snapshot.json'
sample = (root.parent / 'yingjian-core/docs/p1/sample.json').read_bytes()


def hdc(*args):
    result = subprocess.check_output(['hdc', '-t', os.environ['OHOS_DEVICE'], *map(str, args)], text=True, timeout=20)
    if '[Fail]' in result:
        raise RuntimeError(result)
    return result.strip()


def shell(*args):
    return hdc('shell', *args)


def event(*args):
    shell('uitest', 'uiInput', *args)


def nodes(tree):
    yield tree['attributes']
    for child in tree['children']:
        yield from nodes(child)


def center(node):
    left, top, right, bottom = map(int, re.findall(r'-?\d+', node['bounds']))
    return (left + right) // 2, (top + bottom) // 2


class DeviceCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # 首次安装后启动 Ability，创建 filesDir。
        shell('aa', 'start', '-a', 'EntryAbility', '-b', bundle, '-W')

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)

    def stop(self):
        shell('aa', 'force-stop', bundle)

    def start(self):
        result = shell('aa', 'start', '-a', 'EntryAbility', '-b', bundle)
        self.assertIn('successfully', result)

    def reset(self, data=sample):
        self.stop()
        if data is None:
            shell('-b', bundle, 'rm', '-f', snapshot)
        else:
            self.write(data)
        self.start()

    def write(self, data):
        src = self.base / 'input.json'
        src.write_bytes(data)
        hdc('file', 'send', '-b', bundle, src, snapshot)

    def read(self):
        dst = self.base / 'actual.json'
        hdc('file', 'recv', '-b', bundle, snapshot, dst)
        return dst.read_bytes()

    def payload(self):
        return json.loads(self.read())

    def dump(self):
        local = self.base / 'layout.json'
        remote = '/data/local/tmp/yingjian-journal-test.json'
        shell('uitest', 'dumpLayout', '-p', remote)
        hdc('file', 'recv', remote, local)
        return list(nodes(json.loads(local.read_text())))

    def find(self, key, limit=7, kind=None):
        until = time.monotonic() + limit
        while True:
            views = self.dump()
            for v in views:
                if (v['id'] == key or v['text'] == key) and (kind is None or v['type'] == kind):
                    return v
            if time.monotonic() > until:
                visible = [(x['id'], x['text'][:30]) for x in views if x['text']][:12]
                self.fail(f'找不到 {key}, 当前页面 {visible}')
            time.sleep(0.12)

    def find_prefix(self, prefix, limit=6):
        until = time.monotonic() + limit
        while True:
            for v in self.dump():
                if (v.get('id') or '').startswith(prefix):
                    return v
            if time.monotonic() > until:
                self.fail(f'找不到前缀 {prefix} 的节点')
            time.sleep(0.12)

    def wait_detail_closed(self, limit=6):
        until = time.monotonic() + limit
        while time.monotonic() < until:
            if not any((v.get('id') or '') == 'detailStage' for v in self.dump()):
                time.sleep(0.15)
                return
            time.sleep(0.1)

    def openMore(self):
        if not any(v['id'] == 'layout-wall' for v in self.dump()):
            self.tap('more')
        self.find('layout-tickets', kind='MenuItem')

    def tap(self, key):
        event('click', *center(self.find(key)))

    def swipe(self, area, direction):
        x0, y0, x1, y1 = map(int, re.findall(r'-?\d+', area['bounds']))
        x, y = center(area)
        if direction == 'left':
            event('swipe', x1 - 90, y, x0 + 90, y, 2200)
        else:
            event('swipe', x, y1 - 200, x, y0 + 200, 3200)
        time.sleep(0.5)


class Journal(DeviceCase):
    def test_read_failures(self):
        too_new = b'{"schema":7,"records":[]}'
        self.reset(too_new)
        self.find('这份存档由新版影见创建，请更新应用后再读取。')
        self.assertEqual(self.read(), too_new)
        self.write(b'{')
        self.tap('retry')
        self.find('存档格式无法识别。原文件已保留，请检查后重试。')
        self.assertEqual(self.read(), b'{')
        self.write(sample)
        self.tap('retry')
        self.find('film-p01')

    def test_layout(self):
        self.reset()
        self.find('counts')
        labels = [v['text'] for v in self.dump()]
        for text in ['36', '11', '8', '16 部', '约 ¥914']:
            self.assertIn(text, labels)
        self.openMore()
        self.tap('layout-tickets')
        self.find('No.')
        self.stop()
        self.start()
        self.find('No.')
        self.openMore()
        self.assertEqual(self.find('layout-tickets')['selected'], 'true')
        self.assertEqual(self.find('layout-wall')['selected'], 'false')
        self.tap('layout-wall')
        self.find('film-p02')

    def test_theme_menu(self):
        self.reset()
        self.openMore()
        self.tap('menuTheme')
        self.find('menuTheme-0', kind='MenuItem')
        original = next(v['id'] for v in self.dump()
                        if v['id'].startswith('menuTheme-') and v['selected'] == 'true')
        target = 'menuTheme-2' if original == 'menuTheme-1' else 'menuTheme-1'
        self.tap(target)
        self.openMore()
        self.tap('menuTheme')
        selected = self.find(target, kind='MenuItem')['selected']
        self.tap(original)
        self.assertEqual(selected, 'true')

    def test_month_menu(self):
        self.reset()
        self.tap('months-2026')
        self.tap('2026 年 7 月')
        self.find('film-p09')
        self.tap('film-p09')
        self.find('9 / 36')
        self.find('2026.07.？')
        self.tap('back')
        self.find('film-p09')

    def test_ticket_edge_tap_with_timeline(self):
        self.reset()
        self.openMore()
        self.tap('layout-tickets')
        self.find('No.')
        feed = self.find('feed')
        _, top, _, bottom = map(int, re.findall(r'-?\d+', feed['bounds']))
        x, mid = center(feed)
        height = bottom - top
        event('swipe', x, bottom - height // 5, x, top + height // 5, height // 2)
        time.sleep(.5)
        views = self.dump()
        thumb = next((v for v in views if v['id'] == 'timeline'), None)
        self.assertIsNotNone(thumb, '点票根时年份浮标应可见')
        edge, thumb_y = center(thumb)
        # 在年份浮标正下方点票根条码，打开和返回都应落在原场次。
        cards = [v for v in views if v['id'].startswith('film-')]
        card = min(cards, key=lambda v: (abs(center(v)[0] - edge), abs(center(v)[1] - mid)))
        y = center(card)[1]
        self.assertGreater(y, thumb_y + height // 10)
        event('click', edge, y)
        self.assertEqual(self.find('pageNumber')['text'], f"{int(card['id'][-2:])} / 36")
        event('keyEvent', 'Back')
        self.wait_detail_closed()
        self.assertAlmostEqual(center(self.find(card['id']))[1], y, delta=2)
        self.openMore()
        self.tap('layout-wall')

    def test_drag_timeline_to_oldest_year(self):
        self.reset()
        feed = self.find('feed')
        self.swipe(feed, 'up')
        x, y = center(self.find('timeline'))
        bottom = int(re.findall(r'-?\d+', feed['bounds'])[-1])
        event('swipe', x, y, x, bottom - 100, 1800)
        self.find('film-p36')

    def test_accessible_date_and_price(self):
        data = json.loads(sample)
        data['records'] = [item for item in data['records'] if item['id'] in ('p09', 'p11')]
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        for key, date, price in [('p09', '2026年7月，日期未记录', '未记录'), ('p11', '2026年5月17日，周日', '0元')]:
            self.tap('film-' + key)
            window = self.find('detailScroll-' + key)['hostWindowId']
            tree = shell(f"hidumper -s WindowManagerService -a '-w {window} -inspector'")
            labels = re.findall(r'accessibilityText: ([^\n]+)', tree)
            self.assertIn('日期，' + date, labels)
            self.assertIn('票价，' + price, labels)
            self.tap('back')
            self.find('film-' + key)

    def test_edit_swipe_return(self):
        self.reset()
        self.tap('film-p02')
        self.find('2 / 36')
        self.find('雾港来信')
        self.tap('edit')
        self.tap('monthOnly')
        self.tap('save')
        self.find('2 / 36')
        self.find('2026.12.？')
        rows = self.payload()['records']
        self.assertEqual(next(r['date'] for r in rows if r['id'] == 'p02'), '2026.12.?')
        self.swipe(self.find('details'), 'left')
        self.find('3 / 36')
        self.find('夏日终曲')
        event('keyEvent', 'Back')
        self.find('film-p03')

    def test_form_early_back(self):
        self.reset()
        origin = self.find('add')['bounds']
        for button, content in [('add', 'save'), ('menuSettings', 'settingsScroll')]:
            if button == 'menuSettings':
                self.openMore()
            self.tap(button)
            event('keyEvent', 'Back')
            time.sleep(.6)
            self.assertEqual(self.find('add')['bounds'], origin)
            self.assertFalse(any(v['id'] == content for v in self.dump()))
        self.tap('stats')
        self.find('statsPager')

    def test_detail_early_back_and_immediate_next(self):
        self.reset()
        self.tap('film-p02')
        # 入场尚未结束（不等 300ms）即触发系统返回，应当即时反向并释放飞行卡片。
        event('keyEvent', 'Back')
        deadline = time.time() + 6
        while time.time() < deadline:
            vs = self.dump()
            if not any(v.get('id') == 'detailStage' for v in vs):
                break
            time.sleep(0.08)
        self.find('feed', limit=6)
        # 从当前屏幕真实可见的首页卡片中选一张相邻卡立即打开，不假设固定网格行。
        vs = self.dump()
        candidates = []
        for v in vs:
            vid = v.get('id') or ''
            if vid.startswith('film-') and float(v.get('opacity') or 1) > 0.05:
                x, y = center(v)
                if 60 < y < 2700:
                    candidates.append((y, vid, (x, y)))
        candidates.sort()
        other = [c for c in candidates if c[1] != 'film-p02']
        chosen = other[0] if other else (candidates[0] if candidates else None)
        self.assertIsNotNone(chosen, f'首页无可见卡片: {[v.get("id") for v in vs][:40]}')
        event('click', chosen[2][0], chosen[2][1])
        # 立刻连续横翻再返回，验证过期动画不改写新场次、隐藏来源卡全部恢复。
        self.find('detailStage')
        event('swipe', 1080, 1600, 180, 1600, 14)
        self.find('pageNumber')
        event('keyEvent', 'Back')
        deadline = time.time() + 6
        while time.time() < deadline:
            vs = self.dump()
            if not any(v.get('id') == 'detailStage' for v in vs):
                break
            time.sleep(0.08)
        vs = self.dump()
        self.assertFalse(any(v.get('id') == 'detailStage' for v in vs))
        lifted = [v.get('id') for v in vs
                  if (v.get('id') or '').startswith('wall-') and str(v.get('opacity', v.get('Opacity', '1'))) == '0']
        self.assertEqual(lifted, [], f'返回后来源卡仍处于隐藏态: {lifted}')

    def test_reopen_during_return(self):
        self.reset()
        self.openMore()
        self.tap('layout-wall')
        time.sleep(.5)
        same = center(self.find('film-p01'))
        other = center(self.find('film-p02'))
        self.tap('film-p01')
        self.find('1 / 36')
        bx, by = center(self.find('back'))
        for (x, y), number in [(same, 1), (other, 2)]:
            time.sleep(.6)
            shell(f'uitest uiInput click {bx} {by}; sleep .1; uitest uiInput click {x} {y}')
            time.sleep(.75)
            self.assertEqual(self.find('pageNumber')['text'], f'{number} / 36')
            self.assertFalse(any(v.get('id') == 'detailFlyingPoster' for v in self.dump()))
        self.tap('back')
        self.wait_detail_closed()
        self.assertFalse(any(v.get('id') == 'detailStage' for v in self.dump()))

    def test_tap_return_during_ticket_entry(self):
        self.reset()
        self.openMore()
        self.tap('layout-tickets')
        time.sleep(.6)
        # 首页统计键与详情返回键共用顶栏左侧的位置。
        bx, by = center(self.find('stats'))
        # 覆盖展开前段，以及按下返回时仍在展开、抬手时已展开的交接点。
        for delay in (0.06, 0.31):
            x, y = center(self.find('film-p01'))
            shell(f'uitest uiInput click {x} {y}; sleep {delay}; uitest uiInput click {bx} {by}')
            self.wait_detail_closed()
            ids = {v.get('id') for v in self.dump()}
            self.assertIn('feed', ids)
            self.assertTrue(ids.isdisjoint({'detailStage', 'detailFlyingPoster', 'statsPager'}), delay)
        self.openMore()
        self.tap('layout-wall')

    def test_pull_during_entry(self):
        self.reset()
        for layout in ('tickets', 'wall'):
            self.openMore()
            self.tap('layout-' + layout)
            time.sleep(.5)
            stats = self.find('stats')
            _, top, _, bottom = map(int, re.findall(r'-?\d+', stats['bounds']))
            height = bottom - top
            x, y = center(self.find('feed'))
            start = center(stats)[1]
            # 浮动顶栏与正在展开的纸面都可以作为下拉起点。
            for origin, distance, speed in [(start, 4 * height, 2400), (y, height, 450)]:
                sx, sy = center(self.find('film-p01'))
                shell(f'uitest uiInput click {sx} {sy}; uitest uiInput swipe {x} {origin} {x} {origin + distance} {speed}')
                time.sleep(.55)
                ids = {v['id'] for v in self.dump()}
                self.assertNotIn('detailFlyingPoster', ids, layout)
                if origin == start:
                    self.assertNotIn('detailStage', ids, layout)
                else:
                    self.assertIn('title-p01', ids, layout)
                    self.swipe(self.find('details'), 'left')
                    self.find('2 / 36')
                    event('swipe', x, y, x, y + 4 * height, 2400)
                    self.wait_detail_closed()
                    self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()), layout)

    def test_short_pull_then_swipe_and_return(self):
        self.reset()
        self.tap('film-p02')
        self.find('2 / 36')
        time.sleep(.5)
        poster = self.find('detailPoster-p02')
        x, y = center(poster)
        # 返回键高 44 vp，慢拉一个按钮高度应回弹。
        _, top, _, bottom = map(int, re.findall(r'-?\d+', self.find('back')['bounds']))
        event('swipe', x, y, x, y + bottom - top, 450)
        time.sleep(.4)
        # 居中海报的左右边界可能落在半像素上。
        after = self.find('detailPoster-p02')
        for before, current in zip(re.findall(r'-?\d+', poster['bounds']), re.findall(r'-?\d+', after['bounds'])):
            self.assertAlmostEqual(int(before), int(current), delta=1)
        self.assertFalse(any(v['id'] == 'detailFlyingPoster' for v in self.dump()))
        self.swipe(self.find('details'), 'left')
        self.find('3 / 36')
        self.tap('back')
        self.wait_detail_closed()
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()))
        self.tap('film-p02')
        self.find('2 / 36')

    def test_detail_scroll_survives_paging_away(self):
        self.reset()
        self.tap('film-p01')
        self.find('1 / 36')
        time.sleep(.55)
        x0, y0, x1, y1 = map(int, re.findall(r'-?\d+', self.find('details')['bounds']))
        x, y = (x0 + x1) // 2, (y0 + y1) // 2
        start = center(self.find('title-p01'))[1]
        event('swipe', x, y, x, y - (y1 - y0) // 6, 700)
        time.sleep(.7)
        scrolled = center(self.find('title-p01'))[1]
        self.assertLess(scrolled, start - 60)
        # 连翻两次让第一场离开三页窗口，再从第三场退回。
        # 正文内右滑翻页，左侧 36 vp 内的右滑是返回。
        left, right = x0 + (x1 - x0) // 5, x1 - 90
        for a, b, number in [(right, left, 2), (right, left, 3), (left, right, 2), (left, right, 1)]:
            event('swipe', a, y, b, y, 2200)
            self.find(f'{number} / 36')
            time.sleep(.4)
        self.assertAlmostEqual(center(self.find('title-p01'))[1], scrolled, delta=4)

    def test_detail_edge_back(self):
        self.reset()
        self.tap('film-p02')
        self.find('2 / 36')
        time.sleep(.55)
        x, y = center(self.find('details'))
        left, _, right, _ = map(int, re.findall(r'-?\d+', self.find('back')['bounds']))
        button = right - left
        edge = button * 2 // 3
        event('swipe', edge, y, edge + button, y, 450)
        time.sleep(.45)
        self.find('2 / 36')
        self.assertFalse(any(v['id'] == 'detailFlyingPoster' for v in self.dump()))
        event('swipe', edge, y, x, y, 1600)
        self.wait_detail_closed()
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()))
        self.find('film-p02')

    def test_pull_from_header_after_scrolling(self):
        self.reset()
        self.tap('film-p01')
        self.find('1 / 36')
        time.sleep(.55)
        x, y = center(self.find('details'))
        _, top, _, bottom = map(int, re.findall(r'-?\d+', self.find('back')['bounds']))
        height = bottom - top
        before = center(self.find('title-p01'))[1]
        event('swipe', x, y, x, y - 3 * height, 650)
        time.sleep(.6)
        self.assertLess(center(self.find('title-p01'))[1], before - height)
        # 在正文内向下滑只会滚动正文，从固定顶栏下拉才返回。
        event('swipe', x, y, x, y + height, 450)
        time.sleep(.55)
        self.assertLess(center(self.find('title-p01'))[1], before)
        bar = (top + bottom) // 2
        event('swipe', x, bar, x, bar + 4 * height, 2100)
        self.wait_detail_closed()
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()))
        self.find('film-p01')

    def test_pull_keeps_visible_home_still_after_paging(self):
        self.reset()
        y = center(self.find('counts'))[1]
        self.tap('film-p02')
        self.find('2 / 36')
        time.sleep(.5)
        self.swipe(self.find('details'), 'left')
        self.find('3 / 36')
        x, mid = center(self.find('details'))
        event('swipe', x, mid // 2, x, mid + mid // 2, 2200)
        self.wait_detail_closed()
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()))
        self.assertAlmostEqual(center(self.find('counts'))[1], y, delta=2)

    def test_back_reveals_adjacent_row_after_search(self):
        self.reset()
        self.tap('search')
        self.find('query')
        self.tap('toolBack')
        self.find('counts')
        self.tap('film-p02')
        self.find('2 / 36')
        time.sleep(.5)
        for number in (3, 4):
            self.swipe(self.find('details'), 'left')
            self.find(f'{number} / 36')
        self.tap('back')
        self.wait_detail_closed()
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()))
        self.tap('film-p04')
        self.find('4 / 36')

    def test_detail_swipe_from_hero_fallback_keeps_home_position(self):
        self.reset()
        hero = self.find_prefix('hero-')
        before_y = center(self.find('counts'))[1]
        event('click', *center(hero))
        self.find('pageNumber')
        time.sleep(0.6)
        first_page = self.find('pageNumber')['text']
        self.swipe(self.find('details'), 'left')
        time.sleep(0.5)
        if self.find('pageNumber')['text'] == first_page:
            box = self.find('details')['bounds']
            l, t, r, b = map(int, re.findall(r'-?\d+', box))
            event('swipe', l + (r - l) // 5, (t + b) // 2, r - 90, (t + b) // 2, 2200)
            time.sleep(0.5)
        self.assertNotEqual(self.find('pageNumber')['text'], first_page, '横翻后场次页码未变化')
        self.tap('back')
        until = time.monotonic() + 6
        while time.monotonic() < until:
            if not any(v['id'] == 'detailStage' for v in self.dump()):
                break
            time.sleep(0.1)
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()), '不可见来源退出后详情未关闭')
        self.assertFalse(any(v['id'] == 'detailFlyingPoster' for v in self.dump()), '不可见来源退出后残留飞行封面')
        after_y = center(self.find('counts'))[1]
        self.assertLess(abs(after_y - before_y), 8, '不可见来源退出导致底页位置跳动')

    def test_poster_columns(self):
        self.reset()
        self.openMore()
        self.tap('layout-wall')
        self.openMore()
        self.tap('posterColumns')
        self.find('posterColumns-0')
        options = {v['id'] for v in self.dump() if v.get('id', '').startswith('posterColumns-')}
        count = 2 if 'posterColumns-2' in options else 5
        choice = f'posterColumns-{count}'
        self.assertIn(choice, options)
        self.tap(choice)
        try:
            for restart in (False, True):
                if restart:
                    self.stop()
                    self.start()
                self.find('film-p01')
                time.sleep(.5)
                cards = {v['id']: center(v) for v in self.dump() if v.get('id', '').startswith('film-')}
                row = [key for key, (_, y) in cards.items() if y == cards['film-p01'][1]]
                self.assertCountEqual(row, [f'film-p{i:02}' for i in range(1, count + 1)])
            self.openMore()
            self.tap('layout-tickets')
            self.openMore()
            self.assertFalse(any(v.get('id') == 'posterColumns' for v in self.dump()))
        finally:
            self.openMore()
            self.tap('layout-wall')
            self.openMore()
            self.tap('posterColumns')
            selected = self.find(choice)['selected']
            self.tap('posterColumns-0')
            self.assertEqual(selected, 'true')

    def test_year_jump_and_layout_anchor(self):
        self.reset()
        top = center(self.find('counts'))[1]
        toolbar = center(self.find('more'))[1]
        self.openMore()
        self.tap('jumpYear')
        self.tap('menuYear-2024')
        self.assertGreater(center(self.find('year-2024'))[1], toolbar)
        self.openMore()
        self.tap('jumpYear')
        self.tap('menuYear-2019')
        self.find('film-p35')
        self.openMore()
        self.tap('layout-tickets')
        self.find('film-p35')
        self.tap('film-p35')
        self.find('35 / 36')
        event('keyEvent', 'Back')
        self.find('film-p35')
        self.openMore()
        self.tap('layout-wall')
        # 回归断言：滚动后由票根逆切回海报墙，ListItem 必须全部保持可点击且能立刻打开详情。
        time.sleep(0.5)
        vs = self.dump()
        disabled_items = [v.get('bounds') for v in vs if v.get('type') == 'ListItem' and v.get('enabled') != 'true']
        self.assertEqual(disabled_items, [], f'tickets→wall 逆切后存在禁用 ListItem: {disabled_items}')
        cards = [v for v in vs if (v.get('id') or '').startswith('film-') and 400 < center(v)[1] < 2400]
        self.assertTrue(cards, 'tickets→wall 逆切后未找到可见海报卡')
        event('click', *center(cards[0]))
        self.find('detailStage', limit=6)
        event('keyEvent', 'Back')
        self.wait_detail_closed(limit=6)
        self.openMore()
        self.tap('jumpYear')
        self.tap('menuTop')
        self.assertEqual(center(self.find('counts'))[1], top)

    def test_preserve_corrections(self):
        fixtures = root.parent / 'yingjian-core/fixtures'
        cases = json.loads((fixtures / 'library_coordinates.json').read_text())
        inputs = {source: dict(json.loads(sample), schema=4, cinemaCorrections=points)
                  for source, points in cases.items()}
        for source in ('ios', 'web'):
            inputs[source + '.map'] = json.loads((fixtures / 'device_exchange' / (source + '.map.json')).read_text())
        for source, data in inputs.items():
            with self.subTest(source=source):
                points = data['cinemaCorrections']
                self.reset(json.dumps(data, ensure_ascii=False).encode())
                self.tap('film-p02')
                self.tap('edit')
                self.tap('monthOnly')
                self.tap('save')
                self.find('2026.12.？')
                saved = self.payload()
                self.assertEqual(saved['schema'], 4)
                self.assertEqual(saved['cinemaCorrections'], points)

    def test_delete_and_undo(self):
        data = json.loads(sample)
        fields = [dict(name='同行人', value='小林')]
        data['schema'] = 6
        next(r for r in data['records'] if r['id'] == 'p01')['customFields'] = fields
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.tap('film-p01')
        self.find('1 / 36')
        self.swipe(self.find('details'), 'up')
        self.tap('delete-p01')
        self.tap('删除')
        undo = self.find('undo')
        removed = self.payload()
        self.assertEqual(len(removed['records']), 35)
        tombstone = next(t for t in removed['tombstones'] if t['id'] == 'p01')
        # 删除后详情走统一退场归位，退场期间底层 UndoBar 会被详情覆盖；等详情完全关闭后再点撤销。
        self.wait_detail_closed()
        undo = self.find('undo')
        event('click', *center(undo))
        self.find('film-p01')
        restored = self.payload()
        self.assertEqual(len(restored['records']), 36)
        self.assertEqual(restored['tombstones'], [])
        movie = next(r for r in restored['records'] if r['id'] == 'p01')
        self.assertGreater(movie['updatedAt'], tombstone['deletedAt'])
        self.assertEqual(movie['customFields'], fields)
        self.assertEqual(restored['schema'], 6)

    def test_write_failure(self):
        self.reset()
        self.tap('film-p01')
        self.tap('edit')
        self.tap('monthOnly')
        shell('-b', bundle, 'rm', snapshot)
        shell('-b', bundle, 'mkdir', snapshot)
        try:
            self.tap('save')
            self.find('操作未完成')
            self.tap('返回')
            self.find('2026年12月')
        finally:
            shell('-b', bundle, 'rmdir', snapshot)
            self.write(sample)
        self.tap('save')
        self.find('1 / 36')
        self.assertEqual(self.payload()['records'][0]['date'], '2026.12.?')

    def test_add_and_continue(self):
        self.reset(None)
        self.tap('emptyAdd')
        self.assertEqual(self.find('save')['enabled'], 'false')
        self.tap('sampleTitle')
        self.find('P11Movie')
        self.tap('monthOnly')
        area = next(v for v in self.dump() if v['type'] == 'Scroll' and v['scrollable'] == 'true')
        self.swipe(area, 'up')
        self.tap('saveNext')
        self.find('已添加《P11Movie》，接着记下一张')
        first = self.payload()['records'][0]
        self.assertTrue(first['date'].endswith('.?'))
        self.tap('sampleTitle')
        self.find('P11Movie')
        self.tap('monthOnly')
        self.tap('save')
        self.tap('仍要添加')
        self.find('film-' + first['id'])
        self.stop()
        self.start()
        self.find('film-' + first['id'])
        self.assertEqual(len(self.payload()['records']), 2)


if __name__ == '__main__':
    unittest.main(verbosity=2)

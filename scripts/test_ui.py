"""只读写专用测试包。以 UiTest 的组件 ID、页面文字和落盘记录验证完整路径。"""
import json
import os
import re
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

bundle = 'app.yingjian.harmony.uitest'
directory = 'data/storage/el2/base/haps/entry/files'
snapshot = directory + '/snapshot.json'
root = Path(__file__).resolve().parents[1]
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
        too_new = b'{"schema":6,"records":[]}'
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
        self.tap('layout')
        self.find('No.')
        self.stop()
        self.start()
        self.find('No.')
        self.tap('layout')
        self.find('film-p02')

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

    def test_year_jump_and_layout_anchor(self):
        self.reset()
        top = center(self.find('counts'))[1]
        toolbar = center(self.find('years'))[1]
        self.tap('years')
        self.tap('2024 年   ·   4 部')
        self.assertGreater(center(self.find('year-2024'))[1], toolbar)
        self.tap('years')
        self.tap('2019 年   ·   2 部')
        self.find('film-p35')
        self.tap('layout')
        self.find('film-p35')
        self.tap('film-p35')
        self.find('35 / 36')
        event('keyEvent', 'Back')
        self.find('film-p35')
        self.tap('layout')
        self.tap('years')
        self.tap('回到顶部')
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
        self.reset()
        self.tap('film-p01')
        self.find('1 / 36')
        self.swipe(self.find('details'), 'up')
        self.tap('delete-p01')
        self.tap('删除')
        undo = self.find('undo')
        removed = self.payload()
        self.assertEqual(len(removed['records']), 35)
        tombstone = next(t for t in removed['tombstones'] if t['id'] == 'p01')
        event('click', *center(undo))
        self.find('film-p01')
        restored = self.payload()
        self.assertEqual(len(restored['records']), 36)
        self.assertEqual(restored['tombstones'], [])
        movie = next(r for r in restored['records'] if r['id'] == 'p01')
        self.assertGreater(movie['updatedAt'], tombstone['deletedAt'])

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

"""统计、分享卡片、放映和场次返回。只操作独立数据包。"""
import json
import re
import struct
import subprocess
import time
import unittest

from test_data import DataCase, ui

cards = ui.directory.removesuffix('files') + 'cache/Cards'


class Review(DataCase):
    def seek(self, key, year=0):
        for _ in range(9):
            views = self.dump()
            body = next(v for v in views if v['id'] == f'statsBody-{year}')
            left, top, right, bottom = map(int, re.findall(r'-?\d+', body['bounds']))
            node = next((v for v in views if v['id'] == key), None)
            if node and top + 12 < ui.center(node)[1] < bottom - 12:
                return node
            x = (left + right) // 2
            h = bottom - top
            ui.event('swipe', x, bottom - h // 6, x, top + h // 3, 1400)
            time.sleep(.45)
        self.fail(f'未滚动到 {key}')

    def metrics(self, values):
        self.find('metric-0')
        labels = {v['id']: v['text'] for v in self.dump()}
        for i, n in enumerate(values):
            self.assertEqual(labels[f'metric-{i}'].split()[-1], str(n))

    def test_same_cinema_name_opens_the_ranked_city(self):
        data = json.loads(ui.sample)
        data['records'] = [data['records'][i] for i in (0, 1, 7)]
        data['records'][1]['cinema'] = data['records'][0]['cinema']
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.steps('stats')
        self.metrics([3, 2, 2, 2])
        self.seek('rank-1')
        self.steps('rank-1')
        self.find('cinemaRecords')
        self.find('上海')
        self.find('1 场')
        self.swipe(self.find('cinemaRecords'), 'up')
        self.find('result-p02')
        self.assertNotIn('result-p01', {v['id'] for v in self.dump()})

    def test_overview_trend_format_and_cinema(self):
        self.reset()
        self.steps('stats')
        self.metrics([36, 30, 11, 8])
        self.find('NT$330')
        texts = {v['text'] for v in self.dump()}
        for label in ['¥1700.50', '29 场有票价', '¥58.6', 'HK$285', 'HK$95', 'JP¥4000', 'JP¥2000', 'NT$330']:
            self.assertIn(label, texts)
        self.seek('metricMode-1')
        self.steps('metricMode-1')
        self.seek('trend-7')
        self.steps('trend-7')
        self.find('2026 年 · 16 场 · ¥660')
        self.seek('format-0')
        self.steps('format-0')
        self.assertEqual('36%', self.find('formatValue')['text'])
        self.steps('format-0')
        self.assertEqual('36', self.find('formatValue')['text'])
        self.seek('rank-0')
        self.steps('rank-0')
        self.find('cinemaRecords')
        self.find('万达影城（CBD店）')
        self.steps('toolBack')
        self.seek('monthly-10')
        self.steps('monthly-10')
        self.assertIn('11 月 · 7 场', self.find('monthly-value')['text'])

    def test_year_tabs_follow_pager(self):
        def visible_tabs():
            views = self.dump()
            bar = next(v for v in views if v['id'] == 'statsYears')
            left, top, right, bottom = map(int, re.findall(r'-?\d+', bar['bounds']))
            tabs = [v for v in views if v['id'].startswith('stats-')]
            self.assertTrue(tabs)
            widths = []
            for tab in tabs:
                x0, y0, x1, y1 = map(int, re.findall(r'-?\d+', tab['bounds']))
                self.assertTrue(left <= x0 < x1 <= right and top < y0 < y1 < bottom, tab['bounds'])
                self.assertAlmostEqual(y0 - top, bottom - y1, delta=2)
                widths.append(x1 - x0)
            self.assertLessEqual(max(widths) - min(widths), 2)
            return tabs

        self.reset()
        self.steps('stats')
        self.find('metric-0')
        tabs = visible_tabs()
        years = ['0'] + sorted({item['date'][:4] for item in json.loads(ui.sample)['records']}, reverse=True)
        self.assertEqual([v['id'] for v in tabs], ['stats-' + year for year in years[:len(tabs)]])
        # 保持手指按下，正文跨过半屏时标签就应更新。
        pager = self.find('statsPager')
        left, top, right, bottom = map(int, re.findall(r'-?\d+', pager['bounds']))
        margin = (right - left) // 6
        y = (top + bottom) // 2
        drag = f'uinput -T -m {right - margin} {y} {left + margin} {y} -k 2200 540'
        with subprocess.Popen(['hdc', '-t', self.device, 'shell', drag], stdout=subprocess.DEVNULL) as gesture:
            time.sleep(.9)
            selected = [v['id'] for v in visible_tabs() if v['selected'] == 'true']
            self.assertIsNone(gesture.poll())
            self.assertEqual(selected, ['stats-' + years[1]])
        self.find('statsBody-' + years[1])
        # 滑到当前可见范围以外，选中的年份应跟随正文移入栏内。
        if len(tabs) < len(years):
            self.steps(tabs[-1]['id'])
            self.find('statsBody-' + years[len(tabs) - 1])
            self.swipe(self.find('statsPager'), 'left')
            year = years[len(tabs)]
            self.find(f'statsBody-{year}')
            self.assertEqual([v['id'] for v in visible_tabs() if v['selected'] == 'true'], [f'stats-{year}'])

    def test_fast_year_selection(self):
        self.reset()
        self.steps('stats')
        self.find('metric-0')
        tabs = [v for v in self.dump() if v['id'].startswith('stats-')]
        self.assertGreaterEqual(len(tabs), 2)
        # 跨过相邻缓存页再回到同一年，核对卡片内容与报告入口。
        middle = tabs[len(tabs) // 2]
        taps = [tabs[-1], tabs[1], tabs[-1], middle, tabs[0], middle, tabs[1], tabs[0], tabs[-1]]
        ui.shell('; '.join('uinput -T -c %d %d 32' % ui.center(tab) for tab in taps))
        year = tabs[-1]['id'].split('-')[1]
        self.find('statsBody-' + year)
        selected = [v['id'] for v in self.dump() if v['id'].startswith('stats-') and v['selected'] == 'true']
        self.assertEqual(selected, ['stats-' + year])
        records = [r for r in json.loads(ui.sample)['records'] if r['date'].startswith(year + '.')]
        self.assertEqual(self.find('metric-0')['text'].split()[-1], str(len(records)))
        cny = sum(r['price'] or 0 for r in records if r['currency'] == 'CNY')
        self.find('¥' + (str(int(cny)) if cny == int(cny) else f'{cny:.2f}'))
        self.steps('annual')
        self.find(year + ' 年度报告')

    def test_annual_year_keyboard(self):
        self.reset()
        self.steps('stats', 'annual')
        self.find('rendered', 12)
        for _ in range(7):
            ui.event('keyEvent', 2049)  # Tab
            focused = [v['id'] for v in self.dump() if v.get('focused') == 'true' and v['id']]
            self.assertNotIn('toolBack', focused)
            self.assertNotIn('statsPager', focused)
            if 'pickYear' in focused:
                break
        else:
            self.fail('键盘焦点未到达年度报告的年份按钮')
        ui.event('keyEvent', 2054)  # Enter
        self.find('2024 年', kind='Option')
        ui.event('keyEvent', 'Back')
        time.sleep(.5)
        self.assertEqual('true', self.find('pickYear')['focused'])

    def test_year_scope_rewatch_and_calendar(self):
        self.reset()
        self.steps('stats')
        self.find('metric-0')
        self.swipe(self.find('statsPager'), 'left')
        self.find('statsBody-2026')
        self.assertEqual('true', self.find('stats-2026')['selected'])
        self.metrics([16, 15, 10, 8])
        self.find('¥659.50')
        self.seek('yoy', 2026)
        self.find('↑8 (+100%)')
        self.find('↑¥250 (+61%)')
        self.seek('rewatch-0', 2026)
        self.steps('rewatch-0', 'result-p02')
        self.find('1 / 2')
        self.swipe(self.find('details'), 'left')
        self.find('2 / 2')
        self.find('title-p08')
        self.steps('back')
        time.sleep(.35)
        self.steps('toolBack')
        self.seek('activeDays', 2026)
        self.assertIn('共观影 15 天', self.find('activeDays')['text'])
        self.seek('day-7-1', 2026)
        self.steps('day-7-1')
        self.find('7 月 1 日 · 未观影')
        self.steps('day-12-22')
        self.find('12 月 22 日 · 1 场')
        self.steps('dayFilm-p02')
        self.find('1 / 1')
        self.find('title-p02')

    def png(self, height=0):
        self.find('rendered', 12)
        name = ui.shell('-b', ui.bundle, 'ls', '-t', cards).split()[0]
        file = self.base / name
        ui.hdc('file', 'recv', '-b', ui.bundle, cards + '/' + name, file)
        data = file.read_bytes()
        self.assertTrue(data.startswith(b'\x89PNG\r\n\x1a\n'))
        w, h = struct.unpack('>II', data[16:24])
        self.assertEqual(1200, w)
        if height:
            self.assertEqual(height, h)
        return h, data

    def current_style(self):
        sel = [v['id'] for v in self.dump() if v['id'] in ('style-0', 'style-1') and v.get('selected') == 'true']
        self.assertEqual(len(sel), 1, f'分享主题分段选中态异常: {sel}')
        return int(sel[0].split('-')[1])

    def current_layout(self):
        sel = [v['id'] for v in self.dump() if v['id'] in ('layout-0', 'layout-1') and v.get('selected') == 'true']
        self.assertEqual(len(sel), 1, f'分享横竖版分段选中态异常: {sel}')
        return int(sel[0].split('-')[1])

    def test_custom_fields_are_opt_in(self):
        data = json.loads(ui.sample)
        data['schema'] = 6
        data['records'][1]['customFields'] = [dict(name='同行人', value='小林'), dict(name='同行人', value='小艺\n小安')]
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.steps('film-p02', 'share')
        _, hidden = self.png(2238)
        self.steps('shareFields', '同行人 · 小艺 小安')
        self.png(2421)
        self.steps('shareFields', '✓ 同行人 · 小艺 小安')
        self.assertEqual(hidden, self.png(2238)[1])
        self.steps('shareFields', '同行人 · 小林', 'layout-1')
        self.png(672)
        self.steps('shareDone', 'share')
        self.png(2238)

    def test_six_images_and_year_switch(self):
        self.reset()
        self.steps('film-p02', 'share')
        initial = self.current_style()
        other = 1 - initial
        _, before = self.png(2238)
        self.steps(f'style-{other}')
        self.assertNotEqual(before, self.png(2238)[1])
        other_layout = 1 - self.current_layout()
        self.steps(f'layout-{other_layout}')
        _, switched = self.png(630)
        self.steps(f'style-{initial}')
        self.assertNotEqual(switched, self.png(630)[1])
        self.steps('shareDone', 'back')
        self.wait_detail_closed()
        self.steps('stats', 'stats-2026', 'annual')
        self.find('2026 年度报告')
        cur_annual = self.current_style()
        _, before_annual = self.png(3310)
        # 年报滚到中段后切换样式，应留在同一段内容。
        report = self.find('rendered')
        x, y = ui.center(report)
        top = int(re.findall(r'-?\d+', report['bounds'])[1])
        ui.event('swipe', x, y, x, y - (y - top) // 2, 900)
        time.sleep(.7)
        scrolled = self.find('rendered')['bounds']
        self.assertLess(int(re.findall(r'-?\d+', scrolled)[1]), top - 10)
        self.steps(f'style-{1 - cur_annual}')
        self.assertNotEqual(before_annual, self.png(3310)[1])
        self.assertEqual(self.find('rendered')['bounds'], scrolled)
        self.steps('pickYear')
        ui.event('click', *ui.center(self.find('2024 年', kind='Option')))
        self.find('2024 年度报告')
        # 年报切年份后手动选择的主题分段保持不重置，同时新一年报告图正常重绘。
        self.assertEqual(1 - cur_annual, self.current_style())
        self.assertNotEqual(before_annual, self.png()[1])
        self.assertFalse(any(v['type'] == 'Option' for v in self.dump()))

    def test_growing_ticket_and_poster_wall(self):
        data = json.loads(ui.sample)
        data['records'][1]['note'] *= 15
        data['posters'] = {}
        for i, record in enumerate(data['records'][:12]):
            title = record['title']
            match = dict(id=1000+i, title=title, year=2026, poster='/night.png' if i % 2 else '/dawn.png')
            data['posters'][title + '|2026'] = dict(match=match, updatedAt=1)
        self.reset(json.dumps(data).encode())
        self.steps('film-p02', 'share')
        self.assertGreater(self.png()[0], 2238)
        self.steps('shareDone', 'back')
        time.sleep(.35)
        self.steps('stats', 'annual')
        # 每行四张，八张上限，片墙标题和两行图高共 300 vp。
        self.png(3310 + 300 * 3)

    def test_screening_countdown(self):
        data = json.loads(ui.sample)
        data['records'][0].update(date='2099.12.25', year=2099)
        self.reset(json.dumps(data).encode())
        self.steps('film-p01', 'playCurrent')
        self.find('screening')
        ui.event('keyEvent', 2050)  # 空格暂停，固定待看场次
        self.assertEqual('银河漫游', self.find('playTitle')['text'])
        self.assertTrue(self.find('playCaption')['text'].startswith('待看 · '))
        self.steps('flip')
        self.find('ticketBack')
        self.find('轻点翻回')

    def test_year_flip_scrub_and_keyboard(self):
        self.reset()
        self.steps('play-2026', 'pause')
        self.assertEqual('银河漫游', self.find('playTitle')['text'])
        ui.event('keyEvent', 2015)  # 方向键右
        self.find('雾港来信')
        ui.event('keyEvent', 2054)  # 回车
        self.find('ticketBack')
        ui.event('keyEvent', 2070)  # Esc
        time.sleep(.55)
        self.assertFalse(any(v['id'] == 'ticketBack' for v in self.dump()))
        self.steps('shuffle')
        self.assertEqual('雾港来信', self.find('playTitle')['text'])
        self.steps('shuffle')
        bar = self.find('scrubber')
        x, y = ui.center(bar)
        right = int(re.findall(r'\d+', bar['bounds'])[2])
        ui.event('swipe', x, y, right - 1, y, 850)
        self.find('风的方向')
        self.steps('next')
        self.assertEqual('银河漫游', self.find('playTitle')['text'])
        self.steps('flip')
        self.find('ticketBack')
        ui.event('keyEvent', 'Back')
        time.sleep(.55)
        self.find('screening')
        ui.event('keyEvent', 2070)
        self.find('stats')

    def test_flip_reverse_and_change_film(self):
        self.reset()
        self.steps('play-2026', 'pause')
        x, y = ui.center(self.find('flip'))
        ui.event('doubleClick', x, y)
        time.sleep(.5)
        self.assertFalse(any(v['id'] == 'ticketBack' for v in self.dump()))
        self.assertEqual('银河漫游', self.find('playTitle')['text'])
        self.tap('flip')
        self.find('ticketBack')
        self.tap('next')
        self.find('雾港来信')
        time.sleep(.5)
        self.assertFalse(any(v['id'] == 'ticketBack' for v in self.dump()))
        ui.event('keyEvent', 'Back')
        self.find('stats')

    def test_from_current_and_shuffle(self):
        self.reset()
        if any(v.get('text') == 'No.' for v in self.dump()):
            self.steps('more', 'layout-wall')
        self.steps('film-p01')
        self.find('1 / 36')
        self.swipe(self.find('details'), 'left')
        self.find('2 / 36')
        self.steps('playCurrent', 'pause')
        self.assertEqual('雾港来信', self.find('playTitle')['text'])
        self.steps('closePlay')
        self.find('2 / 36')
        x, y = ui.center(self.find('detailScroll-p02'))
        ui.event('swipe', x, y // 2, x, y + y // 2, 2250)
        time.sleep(.65)
        self.find('film-p02')
        self.steps('more', '随机放映', 'pause')
        current = self.find('playTitle')['text']
        self.steps('flip')
        self.find('ticketBack')
        self.steps('flip', 'shuffle')
        self.assertEqual(current, self.find('playTitle')['text'])
        self.swipe(self.find('stage'), 'left')
        self.find('screening')
        self.steps('closePlay')
        self.find('stats')

    def test_playback_lifecycle(self):
        self.reset()
        home = {key: self.find(key)['bounds'] for key in ('stats', 'counts', 'add')}
        self.steps('more', '全部放映')
        self.find('screening')
        self.assertEqual('银河漫游', self.find('playTitle')['text'])
        def locks():
            dump = ui.shell("hidumper -s PowerManagerService -a '-r'")
            return set(re.findall(r'type=SCREEN name=(windowLock_\S+).*state=1', dump))
        active = locks()
        self.assertTrue(active)
        time.sleep(3.6)
        self.assertFalse(any(v['id'] == 'pause' for v in self.dump()))
        self.find('雾港来信', limit=5)
        ui.event('keyEvent', 2054)
        self.find('ticketBack')
        time.sleep(6.2)
        self.assertEqual('雾港来信', self.find('playTitle')['text'])
        ui.event('keyEvent', 2054)
        time.sleep(.5)
        ui.event('keyEvent', 'Home')
        time.sleep(1)
        self.assertFalse(active & locks())
        time.sleep(5.6)
        self.start()
        self.assertEqual('雾港来信', self.find('playTitle')['text'])
        ui.event('keyEvent', 2050)  # 空格
        self.assertTrue(locks())
        time.sleep(6.2)
        self.assertEqual('雾港来信', self.find('playTitle')['text'])
        self.steps('closePlay')
        self.find('stats')
        self.assertFalse(active & locks())
        for key, bounds in home.items():
            self.assertEqual(bounds, self.find(key)['bounds'], key)


if __name__ == '__main__':
    unittest.main(verbosity=2)

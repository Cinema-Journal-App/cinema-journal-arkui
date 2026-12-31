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
    def seek(self, key, panel='statsTrend'):
        for _ in range(9):
            views = self.dump()
            body = next(v for v in views if v['id'] == panel)
            left, top, right, bottom = map(int, re.findall(r'-?\d+', body['bounds']))
            node = next((v for v in views if v['id'] == key), None)
            if node and top + 12 < ui.center(node)[1] < bottom - 12:
                return node
            x = (left + right) // 2
            h = bottom - top
            ui.event('swipe', x, bottom - h // 6, x, top + h // 3, 1400)
            time.sleep(.45)
        self.fail(f'未滚动到 {key}')

    def summary(self, count, films, cinemas):
        self.find('statsPager')
        self.assertEqual(self.find('statsCount')['text'], str(count))
        self.assertIn(f'{films} 部影片 · {cinemas} 家影院', self.find('statsSubtitle')['text'])

    def test_same_cinema_name_opens_the_ranked_city(self):
        data = json.loads(ui.sample)
        data['records'] = [data['records'][i] for i in (0, 1, 7)]
        data['records'][1]['cinema'] = data['records'][0]['cinema']
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.steps('stats')
        self.summary(3, 2, 2)
        self.steps('statsTab-1')
        self.seek('rank-1', 'statsTaste')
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
        self.summary(36, 30, 11)
        self.steps('metricMode-1', 'trend-7')
        self.find('2026 年 · 16 场 · ¥660')
        self.steps('trend-clear')
        self.seek('monthly-10')
        self.steps('monthly-10')
        self.assertIn('11 月 · 7 场', self.find('monthly-value')['text'])
        self.steps('monthly-10')
        self.assertNotIn('monthly-clear', {v['id'] for v in self.dump()})
        self.steps('statsTab-1', 'segment-0')
        self.assertEqual('true', self.find('segment-0')['selected'])
        self.assertIn('36%', self.find('format-0')['text'])
        self.steps('format-0')
        self.assertEqual('13 场', self.find('statsResultCount')['text'])
        self.steps('toolBack')
        self.seek('rank-0', 'statsTaste')
        self.steps('rank-0')
        self.find('cinemaRecords')
        self.find('万达影城（CBD店）')
        self.steps('toolBack', 'statsTab-2')
        self.find('NT$330')
        texts = {v['text'] for v in self.dump()}
        for label in ['¥1700.50', '29 场有票价', '¥58.6', 'HK$285', 'HK$95', 'JP¥4000', 'JP¥2000', 'NT$330']:
            self.assertIn(label, texts)
        self.steps('bill-2026')
        self.summary(16, 15, 10)
        self.steps('price-最低票价')
        self.find('title-p11')

    def test_chart_gestures_and_pager(self):
        self.reset()
        self.steps('stats')
        self.find('statsPager')
        x, y = ui.center(self.find('trend-7'))
        left, _ = ui.center(self.find('trend-0'))
        drag = f'uinput -T -g {x} {y} {left} {y} 1200 3600'
        with subprocess.Popen(['hdc', '-t', self.device, 'shell', drag], stdout=subprocess.DEVNULL) as gesture:
            time.sleep(.5)
            self.assertIn('2026 年 ·', self.find('trend-value')['text'])
            time.sleep(1.1)
            self.assertNotIn('2026 年', self.find('trend-value')['text'])
            self.assertIsNone(gesture.poll())
        self.assertIn('峰值', self.find('trend-value')['text'])
        self.swipe(self.find('trend'), 'left')
        self.assertEqual('true', self.find('statsTab-1')['selected'])
        self.swipe(self.find('statsPager'), 'left')
        self.assertEqual('true', self.find('statsTab-2')['selected'])
        self.steps('statsTab-0')
        self.find('trend')

    def test_year_menu_and_cached_selection(self):
        self.reset()
        self.steps('stats', 'statsTab-1')
        for year, count in [('2026 年', 6), ('全部年份', 13), ('2026 年', 6)]:
            self.steps('statsYears', year)
            self.assertIn(f'{count} 场', self.find('format-0')['text'])
        self.summary(16, 15, 10)
        self.steps('format-0')
        self.assertEqual('6 场', self.find('statsResultCount')['text'])
        self.steps('toolBack', 'annual')
        self.find('2026 年度报告')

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
        self.steps('trend-7', 'trendInspect')
        self.summary(16, 15, 10)
        self.assertIn('¥659.50', self.find('statsSubtitle')['text'])
        self.seek('yoy')
        self.find('↑8 (+100%)')
        self.find('↑¥250 (+61%)')
        self.steps('trend-11', 'trendInspect')
        self.find('12 月 18 日 · 1 场')
        self.steps('statsTab-1')
        self.seek('rewatch-0', 'statsTaste')
        self.steps('rewatch-0', 'result-p02')
        self.find('1 / 2')
        self.swipe(self.find('details'), 'left')
        self.find('2 / 2')
        self.find('title-p08')
        self.steps('back')
        time.sleep(.35)
        self.steps('toolBack')
        self.steps('statsTab-2')
        self.assertIn('共观影 15 天', self.find('activeDays')['text'])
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
        self.steps('stats', 'statsYears', '2026 年', 'annual')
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

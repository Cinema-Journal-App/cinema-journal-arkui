"""在独立测试包中检查影院整理、地图与校正。"""
import json
import os
import re
import unittest
from pathlib import Path
from test_data import DataCase, core, ui

cbd = '万达影城（CBD店）'
variant = '万达影城(CBD店)'
controls = json.loads((core / 'docs/p1.1/controls/cinemas.json').read_text())


def seed(rows):
    return json.dumps(dict(schema=3, records=rows, tombstones=[], posters={}, cinemaCorrections={}), ensure_ascii=False).encode()


class Cinemas(DataCase):
    def test_cleanup_with_one_cinema(self):
        self.reset(seed(json.loads(ui.sample)['records'][:1]))
        self.steps('cinemas', 'mergeList')
        self.find('没有待确认的影院')
        self.steps('toolBack', 'mostVisited')
        self.find('cinemaMenu')

    def test_filters_and_manual_merge(self):
        rows = json.loads(ui.sample)['records'][:3]
        self.reset(seed(rows))
        self.steps('cinemas', 'chain-万达')
        self.find('cinemaRow-p02')
        self.assertNotIn('cinemaRow-p03', {v['id'] for v in self.dump()})
        self.steps('city-北京')
        self.find('1 家影院')
        self.assertNotIn('cinemaRow-p03', {v['id'] for v in self.dump()})
        self.steps('chain-万达')
        self.find('2 家影院')
        self.steps('cinemaRow-p01', 'cinemaMenu', '并入其他影院')
        self.find('mergeInto-p03')
        self.assertNotIn('mergeInto-p02', {v['id'] for v in self.dump()})
        self.steps('mergeInto-p03', 'previewCinema', 'commitCinema')
        self.find('venueVisitCount')
        cinemas = {r['id']: r['cinema'] for r in self.payload()['records']}
        self.assertEqual(cinemas['p01'], rows[2]['cinema'])
        self.assertEqual(cinemas['p02'], rows[1]['cinema'])
        self.steps('toolBack')
        self.find('1 家  ·  2 场')
        self.steps('allCities')
        self.find('cinemaRow-p02')
        self.find('cinemaRow-p01')
        self.assertNotIn('cinemaRow-p03', {v['id'] for v in self.dump()})

    def test_fill_unknown(self):
        self.reset(seed([json.loads(ui.sample)['records'][8]]))
        self.steps('cinemas', 'cinemaRow-p09')
        for value in ['月光影院', '上海']:
            self.put('fields.json', dict(newVenueValue=value))
            self.steps('locate', 'fill-newVenueValue', 'previewCinema', 'commitCinema')
            self.find('venueVisitCount')
        record = self.payload()['records'][0]
        self.assertEqual((record['id'], record['cinema'], record['region']), ('p09', '月光影院', '上海'))
        self.steps('toolBack', 'venueMap')
        self.find('1 座城市')
        self.find('上海')

    def test_city_scope_and_move(self):
        data = json.loads(ui.sample)
        data['records'].append(dict(data['records'][0], id='elsewhere', region='上海'))
        data['schema'] = 4
        data['cinemaCorrections']['北京\n' + variant] = dict(
            updatedAt=1700000000100, location=dict(name='手动校正', address='建国路', latitude=39.909, longitude=116.475))
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.steps('cinemas', 'mergeList', 'ignore-p01')
        self.find('restoreMerges')
        self.restart()
        self.steps('cinemas', 'mergeList', 'restoreMerges', 'propose-p01', 'previewCinema')
        self.find('将修改 1 场')
        self.find('目标影院已有 8 场，原记录保留。')
        self.steps('commitCinema')
        self.find('没有待确认的影院')
        self.steps('toolBack', 'mostVisited')
        self.find('9 场')
        for action, value in [('修改城市', '天津'), ('修改影院名', '海河影城')]:
            self.put('fields.json', dict(newVenueValue=value))
            self.steps('cinemaMenu', action, 'fill-newVenueValue', 'previewCinema', 'commitCinema')
            self.find(value)
        saved = self.payload()
        self.assertEqual(sum(1 for r in saved['records'] if r['region'] == '天津' and r['cinema'] == '海河影城'), 9)
        self.assertEqual(next(r['cinema'] for r in saved['records'] if r['id'] == 'elsewhere'), cbd)
        corrections = saved['cinemaCorrections']
        self.assertEqual(corrections['天津\n海河影城']['location']['address'], '建国路')
        self.assertIsNone(corrections['北京\n' + cbd].get('location'))
        self.assertIsNone(corrections['北京\n' + variant].get('location'))

    def test_city_markers_and_history(self):
        self.reset()
        self.steps('cities')
        self.find('8 座城市')
        self.find('35 场')
        start = ui.center(self.find('pin-北京'))
        x, y = ui.center(self.find('mapCanvas'))
        ui.event('swipe', x - 120, y - 80, x + 120, y + 80, 1300)
        moved = ui.center(self.find('pin-北京'))
        self.assertGreater(moved[0], start[0] + 80)
        self.steps('fitMap')
        self.assertEqual(ui.center(self.find('pin-北京')), start)
        # 把北京拖到标题栏中央，标记须留在按钮下方，仍能进入城市。
        toolbar = self.find('mapBack')
        target_y = ui.center(toolbar)[1]
        ui.event('swipe', x - 120, y - 80, x - 120 + x - start[0], y - 80 + target_y - start[1], 1300)
        pin_top = int(re.findall(r'\d+', self.find('pin-北京')['bounds'])[1])
        self.assertGreater(pin_top, int(re.findall(r'\d+', toolbar['bounds'])[3]))
        self.steps('pin-北京')
        self.assertEqual(self.find('cityCaption')['text'], '北京')
        self.steps('mapBack', 'fullMap', 'fullMap', 'mapPanel', 'mapPanel', 'mapPanel', 'pin-北京')
        self.find('8 场 · 自动匹配')
        self.find('5 场 · 需要确认位置')
        self.steps('mapVenue-p01')
        self.find('北京 建国路')
        self.steps('visit-p01', 'result-p01')
        self.find('1 / 8')
        self.steps('back', 'toolBack', 'mapBack')
        self.find('8 座城市')
        self.assertFalse(self.payload()['cinemaCorrections'])
        self.put('places.offline', b'1')
        self.restart()
        self.steps('cities', 'map-北京')
        self.find('8 场 · 自动匹配')

    def test_offline_pin_and_reset(self):
        self.put('places.offline', b'1')
        self.reset()
        self.steps('cities', 'map-北京')
        self.find('8 场 · 地点服务暂不可用')
        self.steps('visit-p01', 'locate')
        ui.event('click', *ui.center(self.find('mapCanvas')))
        self.find('gcj')
        self.steps('savePlace')
        self.find('已校正 · 查看或更改位置')
        original = self.payload()['cinemaCorrections']['北京\n' + cbd]
        self.assertAlmostEqual(original['location']['latitude'], 39.9, delta=.2)
        for field in ('latitude', 'longitude'):
            self.assertEqual(original['location'][field], round(original['location'][field], 7))
        self.restart()
        self.steps('cinemas', 'mostVisited', 'locate', 'resetPlace', '确认恢复')
        self.find('查看或校正影院位置')
        reset = self.payload()['cinemaCorrections']['北京\n' + cbd]
        self.assertIsNone(reset.get('location'))
        self.assertGreater(reset['updatedAt'], original['updatedAt'])
        ui.shell('-b', ui.bundle, 'rm', ui.directory + '/places.offline')
        self.steps('toolBack', 'toolBack', 'cities', 'map-北京')
        self.find('8 场 · 自动匹配')

    def test_android_dav_reset(self):
        self.dav()
        received = core / 'fixtures/device_exchange'
        self.server.path.write_bytes((received / 'android.venues.enc').read_bytes())
        self.connect()
        self.find('syncSuccess')
        self.steps('panelBack')
        self.find('film-p01')
        original = json.loads((received / 'android.venues.json').read_text())['cinemaCorrections']
        self.assertEqual(self.payload()['cinemaCorrections'], original)
        self.steps('cities', 'map-北京', 'visit-p01', 'locate', 'resetPlace', '确认恢复')
        self.find('查看或校正影院位置')
        self.steps('toolBack', 'mapBack', 'mapBack', 'homeSync')
        self.wait_events([('PUT', 204)])
        changes = self.payload()['cinemaCorrections']
        key = '北京\n中国电影资料馆艺术影院'
        self.assertIsNone(changes[key].get('location'))
        self.assertGreater(changes[key]['updatedAt'], original[key]['updatedAt'])
        self.assertEqual({k: changes[k] for k in original if k != key}, {k: v for k, v in original.items() if k != key})
        if 'YJ_EXCHANGE' in os.environ:
            (Path(os.environ['YJ_EXCHANGE']) / 'harmony.reset.enc').write_bytes(self.server.path.read_bytes())

    def test_four_cities(self):
        rows = [dict(json.loads(ui.sample)['records'][i], region=c['city'], cinema=c['name'])
                for i, c in enumerate(controls)]
        self.reset(seed(rows))
        self.steps('cities')
        for i, c in enumerate(controls):
            self.put('fields.json', dict(latitude=str(c['latitude']), longitude=str(c['longitude']), venueAddress=c['city']))
            self.steps('map-' + c['city'], 'visit-' + rows[i]['id'], 'locate',
                       'fill-latitude', 'fill-longitude', 'fill-venueAddress', 'savePlace')
            self.find('已校正 · 查看或更改位置')
            self.steps('toolBack', 'mapBack')
        self.steps('mapBack', 'more', '设置')
        backup = self.backup()
        self.assertEqual(backup['schema'], 4)
        for c in controls:
            loc = backup['cinemaCorrections'][c['city'] + '\n' + c['name']]['location']
            self.assertEqual(loc, {k: c[k] for k in ['latitude', 'longitude', 'name']} | {'address': c['city']})
        if 'YJ_EXCHANGE' in os.environ:
            (Path(os.environ['YJ_EXCHANGE']) / 'harmony.venues.json').write_bytes(self.exported())


if __name__ == '__main__':
    unittest.main(verbosity=2)

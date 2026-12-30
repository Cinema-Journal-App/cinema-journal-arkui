"""在独立数据测试包中运行搜索、资料、海报和片名纠错用例。"""
import json
import time
import unittest
from test_data import DataCase, core, ui

samples = core / 'fixtures/discovery'
journal = (samples / 'journal.json').read_bytes()
cache = ui.directory.removesuffix('files') + 'cache'


class Discovery(DataCase):
    def reveal_filter_chip(self, nid):
        """横向筛选 Scroll 右侧 chip 先横滑完整露出再点；只改内容偏移，不改 filters 外框与筛选条件。"""
        import re as _re
        def rect(v):
            return [int(x) for x in _re.findall(r'-?\d+', v['bounds'])[:4]]
        for _ in range(10):
            vs = self.dump()
            fb = next((v for v in vs if v['id'] == 'filters'), None)
            if fb is None:
                return
            b = rect(fb)
            left_edge, right_edge = max(b[0], 0), min(b[2], 1280)
            node = next((v for v in vs if v['id'] == nid), None)
            if node is not None:
                nb = rect(node)
                if nb[0] >= left_edge and nb[2] <= right_edge and nb[2] - nb[0] > 20:
                    return
            cy = (b[1] + b[3]) // 2
            if node is not None and rect(node)[0] < left_edge:
                ui.event('swipe', int(b[0] + (b[2] - b[0]) * 0.14), cy, int(b[0] + (b[2] - b[0]) * 0.86), cy, 1600)
            else:
                ui.event('swipe', int(b[0] + (b[2] - b[0]) * 0.86), cy, int(b[0] + (b[2] - b[0]) * 0.18), cy, 1600)
            time.sleep(0.35)

    def tap(self, key):
        if isinstance(key, str) and key.startswith('filter-'):
            import re as _re
            vs = self.dump()
            fb = next((v for v in vs if v['id'] == 'filters'), None)
            node = next((v for v in vs if v.get('id') == key), None)
            fully = False
            if fb is not None and node is not None:
                fb_b = [int(x) for x in _re.findall(r'-?\d+', fb['bounds'])[:4]]
                nb = [int(x) for x in _re.findall(r'-?\d+', node['bounds'])[:4]]
                fully = nb[0] >= fb_b[0] and nb[2] <= min(fb_b[2], 1280)
            if fb is not None and not fully:
                self.reveal_filter_chip(key)
        return super().tap(key)

    def has_file(self, path, limit=8):
        until = time.monotonic() + limit
        while time.monotonic() < until:
            if ui.shell('-b', ui.bundle, 'ls', path) == path:
                return
            time.sleep(.1)
        self.fail(f'缺少 {path}')

    def film_keys(self, key='fixture'):
        self.put('fields.json', dict(tmdb=key, omdb='fixture', posterQuery='Across'))
        self.steps('film-p01', 'detailPoster-p01', 'posterKeys', 'fill-tmdb', 'fill-omdb', 'panelDone')

    def test_filter_by_same_name_branch(self):
        data = json.loads(ui.sample)
        data['records'] = [data['records'][i] for i in (0, 1, 7)]
        name = data['records'][0]['cinema']
        data['records'][1]['cinema'] = name
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.steps('search', 'filter-影院', '上海 · ' + name)
        self.find('result-p02')
        self.assertEqual([v['id'] for v in self.dump() if v['id'].startswith('result-')], ['result-p02'])
        self.steps('filter-地区', '北京')
        self.find('result-p08')
        self.assertEqual([v['id'] for v in self.dump() if v['id'].startswith('result-')], ['result-p01', 'result-p08'])

    def test_search_custom_fields_from_ios(self):
        self.reset((core / 'fixtures/custom_fields.ios.json').read_bytes())
        self.put('fields.json', dict(query='同行人 Yui 2027'))
        self.steps('search', 'fill-query')
        self.find('result-custom-abc')
        self.assertEqual([v['id'] for v in self.dump() if v['id'].startswith('result-')], ['result-custom-abc'])

    def test_combined_sort_edit(self):
        self.reset()
        self.put('fields.json', dict(query='北京 万达'))
        self.steps('search', 'suggest-北京')
        self.find('14 场')
        self.steps('filter-地区', '全部城市', 'fill-query')
        self.find('9 场')
        self.steps('filter-年份', '2026 年')
        self.find('4 场')
        self.assertEqual([v['id'] for v in self.dump() if v['id'].startswith('result-')],
                         ['result-p01', 'result-p08', 'result-p12', 'result-p13'])
        self.steps('filter-排序', '最早观影', 'resultLayout', 'result-p13')
        self.find('1 / 4')
        self.swipe(self.find('details'), 'left')
        self.find('2 / 4')
        self.find('向北的路')
        self.steps('edit', 'monthOnly', 'save')
        self.find('2 / 4')
        self.find('2026.04.？')
        self.assertEqual(next(r['date'] for r in self.payload()['records'] if r['id'] == 'p12'), '2026.04.?')
        self.swipe(self.find('details'), 'left')
        self.find('雾港来信')
        self.swipe(self.find('details'), 'left')
        self.find('银河漫游')
        self.swipe(self.find('details'), 'left')
        self.find('4 / 4')
        self.steps('back')
        self.find('4 场')
        self.find('2026 年')
        self.find('最早观影')
        self.assertEqual(self.find('query')['text'], '北京 万达')
        self.put('fields.json', dict(query='无此电影'))
        self.steps('fill-query', 'resetAll')
        self.find('suggest-北京')
        self.steps('toolBack')
        self.find('No.')

    def test_filter_change_exit_keeps_search_anchor(self):
        self.reset()
        self.put('fields.json', dict(query='北京 万达'))
        self.steps('search', 'suggest-北京')
        self.find('14 场')
        self.steps('filter-地区', '全部城市', 'fill-query')
        self.find('9 场')
        self.steps('filter-年份', '2026 年')
        self.find('4 场')
        card = next(v for v in self.dump() if v['id'].startswith('result-'))
        ui.event('click', *ui.center(card))
        self.find('pageNumber')
        time.sleep(0.7)
        self.swipe(self.find('details'), 'left')
        time.sleep(0.5)
        self.steps('back')
        until = time.monotonic() + 6
        while time.monotonic() < until:
            if not any(v['id'] == 'detailStage' for v in self.dump()):
                break
            time.sleep(0.12)
        self.assertFalse(any(v['id'] == 'detailStage' for v in self.dump()), '筛选来源详情退出后未关闭')
        self.find('4 场')
        self.find('2026 年')
        self.assertEqual(self.find('query')['text'], '北京 万达')
        for v in self.dump():
            if v['id'].startswith('result-'):
                self.assertGreater(float(v.get('opacity', '1')), 0.95, '退出后搜索结果卡被残留隐藏')

    def test_empty_to_format_and_scroll_back(self):
        self.reset()
        self.put('fields.json', dict(query='没有这个片名'))
        self.steps('search', 'suggest-北京', 'fill-query')
        self.find('resetAll')
        self.put('fields.json', dict(query='万达'))
        self.steps('fill-query')
        self.find('9 场')
        self.steps('filter-制式')
        ui.event('click', *ui.center(self.find('IMAX 激光', kind='Option')))
        self.find('8 场')
        self.steps('resultLayout')
        for _ in range(3):
            if any(n['id'] == 'result-p32' for n in self.dump()):
                break
            self.scroll(panel='results')
        self.steps('result-p32')
        self.find('8 / 8')
        self.steps('back')
        self.find('result-p32')
        self.assertEqual(self.find('query')['text'], '万达')
        self.find('IMAX 激光')
        self.assertFalse(any(n['id'] == 'result-p01' for n in self.dump()))

    def test_cinema_and_photo_delete_undo(self):
        self.reset()
        self.put('fields.json', dict(query='北京 万达'))
        self.steps('search', 'fill-query')
        self.find('9 场')
        self.assertFalse(any(n['id'] == 'photos' for n in self.dump()))
        self.steps('cinema-万达影城（CBD店）')
        self.find('8 场')
        self.steps('result-p01')
        self.find('1 / 8')
        self.steps('back', 'toolBack')
        self.find('9 场')
        self.steps('toolBack')
        directory = ui.directory + '/TicketPhotos'
        ui.shell('-b', ui.bundle, 'mkdir', '-p', directory)
        ui.hdc('file', 'send', '-b', ui.bundle, samples / 'night.png', directory + '/p08.jpg')
        self.steps('search', 'photos')
        self.find('1 场')
        self.steps('result-p08')
        self.find('1 / 1')
        for _ in range(3):
            if any(v['id'] == 'delete-p08' for v in self.dump()):
                break
            self.scroll(panel='detailScroll-p08')
        self.steps('delete-p08', '删除')
        self.find('没有符合条件的记录')
        self.tap('undo')
        self.find('result-p08')

    def test_rename_and_migrate(self):
        self.reset(journal)
        self.put('fields.json', dict(titleQuery='夜航', newTitle='夜航笔记'))
        self.steps('titles', 'ignoreFix')
        self.find('restoreIgnored')
        self.steps('ignoreReview')
        self.find('恢复已忽略的 2 条')
        self.find('没发现问题')
        self.restart()
        self.steps('titles')
        self.find('恢复已忽略的 2 条')
        self.steps('restoreIgnored', 'keep-雾港来信', 'unify')
        self.assertIn('合并后共 2 场', self.find('titlePreview')['text'])
        self.steps('confirmRename', 'fill-titleQuery', 'title-夜航手记', 'fill-newTitle')
        self.assertIn('将改动 1 场', self.find('titlePreview')['text'])
        self.steps('confirmRename')
        self.find('title-夜航笔记')
        data = self.payload()
        self.assertEqual([r['title'] for r in data['records']].count('雾港来信'), 2)
        self.assertEqual(data['posters']['夜航笔记|2026']['match']['id'], 7403)

    def test_invalid_key_can_be_retested(self):
        self.reset(journal)
        self.film_keys('invalid')
        self.find('TMDB Key 无效，请到设置中检查。')
        self.steps('posterErrorKeys', 'checkTmdb')
        self.find('TMDB 不认这个 Key，请检查后重新填写')
        self.put('fields.json', dict(tmdb='fixture'))
        self.steps('fill-tmdb', 'checkTmdb')
        self.find('可以用')
        self.steps('panelDone')
        self.find('candidate-7401')
        self.steps('toolBack')
        self.find('2026 年上映')
        self.assertEqual(self.payload()['posters']['银河漫游|2026']['updatedAt'], 0)
        self.scroll(panel='detailScroll-p01')
        self.steps('retryFilm-p01', 'edit')
        self.find('title')

    def test_poster_changes_reach_existing_tiles(self):
        self.reset(journal)
        self.film_keys()
        self.steps('candidate-7402')
        self.find('2024 年上映')
        self.steps('back')
        self.find('poster-342/night.png')
        self.steps('search', 'suggest-北京')
        self.find('poster-342/night.png')
        self.steps('result-p01', 'detailPoster-p01', 'candidate-7401')
        self.find('2026 年上映')
        self.steps('back')
        self.find('poster-342/dawn.png')
        self.steps('toolBack')
        self.find('poster-342/dawn.png')

    def test_manual_wins_and_cache_survives_offline(self):
        self.reset(journal)
        self.put('auto.hold', b'1')
        self.film_keys()
        self.has_file(ui.directory + '/auto.started')
        for name in ('night.png', 'dawn.png'):
            self.has_file(cache + '/Posters/w154/' + name)
        self.steps('fill-posterQuery', 'submitQuery', 'candidate-7402')
        self.find('2024 年上映')
        ui.shell('-b', ui.bundle, 'rm', ui.directory + '/auto.hold')
        self.has_file(ui.directory + '/auto.finished')
        self.has_file(cache + '/Posters/w500/night.png')
        self.scroll(panel='detailScroll-p01')
        for label in ('叶远舟', 'Across the Milky Way', '8.4', '8.2', '94%', '79', 'link-豆瓣'):
            self.find(label)
        chosen = self.payload()['posters']['银河漫游|2026']
        self.assertEqual(chosen['match']['id'], 7402)
        self.assertGreater(chosen['updatedAt'], 0)
        self.put('film.offline', b'1')
        self.restart()
        self.steps('film-p01')
        self.scroll(panel='detailScroll-p01')
        self.find('叶远舟')
        self.find('94%')
        self.assertFalse(any(n['id'] == 'retryFilm-p01' for n in self.dump()))
        for name in ('tmdb-7402.json', 'omdb-tt0740200.json'):
            local = self.base / name
            remote = cache + '/FilmInfo/' + name
            ui.hdc('file', 'recv', '-b', ui.bundle, remote, local)
            saved = json.loads(local.read_text())
            saved['time'] = 0
            local.write_text(json.dumps(saved, ensure_ascii=False))
            ui.hdc('file', 'send', '-b', ui.bundle, local, remote)
        self.restart()
        self.steps('film-p01')
        self.scroll(panel='detailScroll-p01')
        self.find('TMDB 暂时无法连接，请检查网络后重试。')
        self.find('叶远舟')
        self.find('94%')
        self.steps('changePoster-p01', 'textOnly')
        self.find('已选择文字海报。点「手动匹配」可重新选择影片。')
        self.assertFalse(any(n['id'] == 'retryFilm-p01' for n in self.dump()))
        entry = self.payload()['posters']['银河漫游|2026']
        self.assertIsNone(entry['match'])
        self.assertGreater(entry['updatedAt'], 0)


if __name__ == '__main__':
    unittest.main(verbosity=2)

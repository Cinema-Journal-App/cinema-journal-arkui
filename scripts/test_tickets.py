"""识票专项包仅替换相册选图和 OCR 行，识码、图片处理、网络、表单与存储走正式实现。"""
import base64
import json
import subprocess
import time
import unittest
from pathlib import Path

from test_data import DataCase, core, ui

ui.bundle = ui.main_bundle + '.tickets'
photos = ui.directory + '/TicketPhotos'
cache = ui.directory.rsplit('/', 1)[0] + '/cache'
samples = core / 'fixtures/tickets'


class Tickets(DataCase):
    def text_boxes(self, boxes, name='lines', tilt=0):
        lines = []
        for box in boxes:
            x, y, w, h = (box[k] for k in ('x', 'y', 'width', 'height'))
            corners = [(x, y), (x + w, y + tilt), (x + w, y + h + tilt), (x, y + h)]
            lines.append(dict(value=box['text'], words=[], cornerPoints=[dict(x=a, y=b) for a, b in corners]))
        path = self.base / (name + '.json')
        path.write_text(json.dumps(dict(value='', blocks=[dict(value='', lines=lines)]), ensure_ascii=False))
        ui.hdc('file', 'send', '-b', ui.bundle, path, cache + '/' + path.name)

    def sample(self, name='month', tilt=0):
        self.put('sample.jpg', (samples / (name + '.jpg')).read_bytes())
        self.text_boxes(json.loads((samples / (name + '.lines.json')).read_text()), tilt=tilt)

    def album(self, name='month', expected='本机识别完成'):
        self.sample(name)
        self.steps('scan-album')
        self.find(expected, 15)

    def image(self, record_id):
        dst = self.base / 'archived.jpg'
        ui.hdc('file', 'recv', '-b', ui.bundle, photos + '/' + record_id + '.jpg', dst)
        self.pixels(dst, 'original')
        return dst.read_bytes()

    def pixels(self, path, mode):
        subprocess.run(['swift', Path(__file__).with_name('ticket-pixels.swift'), path, mode], check=True)

    def files(self):
        return ui.shell('-b', ui.bundle, 'ls', photos).split()

    def swipe_form(self, *, to_cinema=False):
        area = next(v for v in self.dump() if v['type'] == 'Scroll' and v['scrollable'] == 'true')
        if to_cinema:
            x, y = ui.center(area)
            ui.event('swipe', x, y + y // 3, x, y - y // 6, 700)
            time.sleep(.5)
        else:
            self.swipe(area, 'up')

    def test_quick_entry_and_settings(self):
        self.reset()
        ui.event('longClick', *ui.center(self.find('add')))
        self.find('扫描纸质票')
        self.find('从相册识票')
        self.steps('手动录入')
        self.album()
        self.steps('scanSettings')
        self.find('localEngine')
        self.steps('visionMode云端 AI')
        self.find('provider')
        self.steps('visionMode本机识别', 'panelDone')
        self.find('晚风吹过')
        self.find('complete')
        self.find('original')

    def test_clearing_city_keeps_other_branch_separate(self):
        data = json.loads(ui.sample)
        data['records'] = [data['records'][i] for i in (0, 1, 7)]
        data['records'][1]['cinema'] = data['records'][0]['cinema']
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.put('fields.json', {'region': ''})
        self.steps('film-p02', 'edit')
        self.find('fill-cinema')
        self.swipe_form(to_cinema=True)
        self.assertEqual(self.find('region')['text'], '上海')
        self.steps('fill-region', 'save')
        self.find('edit')
        cities = {r['id']: r['region'] for r in self.payload()['records']}
        self.assertEqual(cities, {'p01': '北京', 'p02': '', 'p08': '北京'})

    def test_custom_fields(self):
        self.reset()
        self.steps('film-p02', 'edit')
        self.swipe_form()
        self.steps('addCustomField')
        key = self.find_prefix('customName-')['id'].split('-')[-1]
        self.put('fields.json', {f'customName-{key}': ' 映后交流 ', f'customValue-{key}': '主创见面\n第二场'})
        self.steps(f'fill-customName-{key}')
        self.assertEqual('false', self.find('save')['enabled'])
        self.steps(f'fill-customValue-{key}', 'save')
        self.find('title-p02')
        self.restart()
        row = next(r for r in self.payload()['records'] if r['id'] == 'p02')
        self.assertEqual([dict(name='映后交流', value='主创见面\n第二场')], row['customFields'])
        self.steps('add')
        self.swipe_form()
        self.steps('映后交流')
        self.assertNotIn('主创见面', self.find_prefix('customValue-')['text'])
        self.steps('cancel', 'film-p02', 'edit')
        self.swipe_form()
        self.steps(self.find_prefix('removeCustom-')['id'], 'save')
        self.find('title-p02')
        row = next(r for r in self.payload()['records'] if r['id'] == 'p02')
        self.assertNotIn('customFields', row)

    def test_complete_and_revert(self):
        data = json.loads(ui.sample)
        old = next(r for r in data['records'] if r['id'] == 'p09')
        data['schema'] = 6
        old.update(hall='原有影厅', note='保留备注', customFields=[dict(name='同行人', value='小林')])
        self.reset(json.dumps(data, ensure_ascii=False).encode())
        self.steps('add')
        self.album()
        self.find('mark-title')
        self.find('mark-date')
        self.steps('original', 'closePhoto', 'complete')
        self.find('补全记录')
        self.assertFalse(any(n['id'] == 'mark-title' for n in self.dump()))
        self.steps('undoComplete')
        self.find('mark-title')
        self.steps('complete', 'save')
        self.find('counts')
        rows = self.payload()['records']
        self.assertEqual(len(rows), 36)
        row = next(r for r in rows if r['id'] == 'p09')
        self.assertEqual((row['date'], row['seat'], row['hall'], row['note'], row['price']),
                         ('2026.07.18', '6排9座', '原有影厅', '保留备注', 68))
        self.assertEqual(old['customFields'], row['customFields'])
        self.image('p09')
        self.assertNotIn('TicketPhotos', self.read().decode())
        self.steps('search', 'photos')
        self.find('1 场')
        self.steps('result-p09')
        self.scroll(panel='detailScroll-p09')
        self.steps('archivedTicket-p09', 'closePhoto', 'edit', 'removePhoto', 'cancel')
        self.image('p09')
        self.steps('edit', 'removePhoto', 'save')
        self.find('details')
        self.assertEqual(self.files(), [])
        ui.event('keyEvent', 'Back')
        self.find('没有符合条件的记录')

    def test_centered_paper(self):
        self.steps('emptyAdd')
        self.album('camera')
        self.find('月光邮局')
        self.assertEqual(self.find('mark-title')['text'], '?')
        self.steps('save')
        self.find('counts')
        row, = self.payload()['records']
        self.assertEqual((row['title'], row['date'], row['seat']), ('月光邮局', '2026.10.08', '6排9座'))

    def test_hall_and_seat_under_separate_headings(self):
        self.steps('emptyAdd')
        self.put('sample.jpg', (samples / 'month.jpg').read_bytes())
        rows = [
            ('片名：雾港来信（国语）', 40, 40), ('示例影城（海滨店）', 40, 110),
            ('放映日期：20261004', 40, 180), ('影厅', 40, 250), ('座位', 440, 250),
            ('杜比影院', 40, 320), ('C排7号', 440, 320), ('服务费 5元', 40, 390),
            ('票价 68元', 40, 460), ('实付 0元', 40, 530)
        ]
        lines = [dict(text=text, x=x, y=y, width=320, height=42) for text, x, y in rows]
        # 转正后看清了日期和厅名，座位只在原图中读到。
        original = [b for b in lines if not b['text'].startswith(('放映日期', '杜比影院'))]
        self.text_boxes(original, tilt=90)
        self.text_boxes([b for b in lines if b['text'] != 'C排7号'], 'aligned')
        self.steps('scan-album')
        self.find('本机识别完成', 15)
        self.steps('save')
        self.find('counts')
        row, = self.payload()['records']
        self.assertEqual((row['title'], row['date'], row['cinema']),
                         ('雾港来信', '2026.10.04', '示例影城（海滨店）'))
        self.assertEqual((row['hall'], row['seat'], row['price']), ('杜比影院', 'C排7座', 0))
        self.image(row['id'])

    def test_failed_second_read_keeps_original_lines(self):
        self.steps('emptyAdd')
        # 负倾角触发转正，不提供第二次识别结果。
        self.sample(tilt=-105)
        self.steps('scan-album')
        self.find('本机识别完成', 15)
        self.steps('save')
        self.find('counts')
        row, = self.payload()['records']
        self.assertEqual((row['title'], row['date'], row['seat'], row['price']),
                         ('晚风吹过', '2026.07.18', '6排9座', 68))

    def test_rotated_and_replace(self):
        self.steps('emptyAdd')
        self.album('turned')
        self.find('月光邮局')
        self.steps('save')
        self.find('counts')
        row, = self.payload()['records']
        self.assertEqual((row['title'], row['date']), ('月光邮局', '2026.10.08'))
        original = self.image(row['id'])
        self.steps('film-' + row['id'], 'edit')
        self.sample()
        self.steps('scan-album')
        self.find('已选择新原图')
        self.find('月光邮局')
        self.assertEqual(original, self.image(row['id']))
        self.steps('save')
        self.find('details')
        self.assertNotEqual(original, self.image(row['id']))
        self.assertEqual(self.payload()['records'], [row])
        self.restart()
        self.steps('more', '设置')
        self.find('photos')
        self.assertTrue(any(v['text'].startswith('1 张 · ') for v in self.dump()))
        backup = self.backup()
        self.assertEqual(backup['records'], [row])
        self.assertNotIn('TicketPhotos', json.dumps(backup))

    def test_photo_deletion_after_undo_window(self):
        self.reset()
        ui.shell('-b', ui.bundle, 'mkdir', '-p', photos)
        for key in ('p01', 'p02'):
            ui.hdc('file', 'send', '-b', ui.bundle, samples / 'month.jpg', photos + '/' + key + '.jpg')

        def remove(key):
            self.steps('film-' + key)
            self.scroll(panel='detailScroll-' + key)
            if not any(v['id'] == 'delete-' + key for v in self.dump()):
                self.scroll(panel='detailScroll-' + key)
            self.steps('delete-' + key, '删除')
            self.find('undo')
            self.assertIn(key + '.jpg', self.files())

        remove('p01')
        self.steps('undo')
        self.find('film-p01')
        self.assertCountEqual(self.files(), ['p01.jpg', 'p02.jpg'])
        remove('p01')
        self.steps('dismissUndo')
        self.assertEqual(self.files(), ['p02.jpg'])
        remove('p02')
        until = time.monotonic() + 8
        while self.files() and time.monotonic() < until:
            time.sleep(.25)
        self.assertEqual(self.files(), [])

    def test_retry_and_learn(self):
        self.steps('emptyAdd')
        self.album()
        self.put('fields.json', {'cinema': '南城影院'})
        self.swipe_form(to_cinema=True)
        self.steps('fill-cinema')
        self.find('南城影院')
        self.assertFalse(any(n['id'] == 'mark-cinema' for n in self.dump()))
        self.put('TicketPhotos', b'block')
        self.steps('save')
        self.find('记录已保存')
        saved = self.read()
        row, = json.loads(saved)['records']
        ui.shell('-b', ui.bundle, 'rm', photos)
        self.steps('重试原图')
        self.find('counts')
        self.assertEqual(self.read(), saved)
        self.assertEqual(self.files(), [row['id'] + '.jpg'])
        self.image(row['id'])
        self.restart()
        self.steps('add')
        self.album()
        self.steps('cinemaChoice')
        self.swipe_form(to_cinema=True)
        self.find('示例影城（测试广场店）')
        self.steps('cancel', 'add')
        self.album()
        self.find('cinemaChoice')

    def test_skip_and_continue(self):
        self.steps('emptyAdd')
        self.album()
        self.put('TicketPhotos', b'block')
        self.swipe_form()
        if not any(v['id'] == 'saveNext' for v in self.dump()):
            self.swipe_form()
        self.steps('同行人')
        value = self.find_prefix('customValue-')['id']
        self.put('fields.json', {value: '小林'})
        self.steps('fill-' + value)
        self.swipe_form()
        self.steps('saveNext', '跳过')
        self.find('已添加《晚风吹过》，接着记下一张')
        ui.shell('-b', ui.bundle, 'rm', photos)
        self.assertFalse(any(n['id'] == 'original' for n in self.dump()))
        self.album('turned')
        self.steps('archive', 'save')
        self.find('counts')
        rows = self.payload()['records']
        self.assertEqual(2, len(rows))
        self.assertEqual([('晚风吹过', [dict(name='同行人', value='小林')])],
                         [(r['title'], r['customFields']) for r in rows if 'customFields' in r])
        self.steps('search')
        self.find('filters')
        self.assertFalse(any(n['id'] == 'photos' for n in self.dump()))

    def cloud(self):
        self.dav()
        self.fields['visionModel'] = 'screen-vl'
        self.put('fields.json', self.fields)
        self.steps('emptyAdd', 'scanIntroSettings', 'visionMode云端 AI', 'provider', '自定义（OpenAI 兼容）',
                   'fill-baseURL', 'fill-visionKey', 'fill-visionModel', 'panelDone')
        self.find('scan-album')

    def test_cloud_mask_and_archive(self):
        self.cloud()
        self.album(expected='AI 识别完成')
        self.wait_events([('POST', 200)])
        request, = self.server.tickets
        self.assertEqual(request['model'], 'screen-vl')
        image, text = request['messages'][0]['content']
        self.assertIn('晚风吹过', text['text'])
        self.assertIn('6排9座', text['text'])
        mime, body = image['image_url']['url'].split(',', 1)
        self.assertEqual(mime, 'data:image/jpeg;base64')
        uploaded = self.base / 'upload.jpg'
        uploaded.write_bytes(base64.b64decode(body))
        self.pixels(uploaded, 'masked')
        self.find('inspect')
        self.find('mark-date')
        self.steps('save')
        self.find('counts')
        row, = self.payload()['records']
        self.assertEqual((row['title'], row['date'], row['seat']), ('晚风吹过', '2026.07.18', 'A3'))
        self.assertIsNone(row['price'])
        self.assertNotIn('sample-vision', self.read().decode())
        self.image(row['id'])

    def test_detection_and_cancel(self):
        self.cloud()
        marker = self.base / 'failure'
        for kind in ('detect', 'bounds'):
            marker.write_text(kind)
            ui.hdc('file', 'send', '-b', ui.bundle, marker, cache + '/failure')
            self.album()
            self.find('票码遮盖失败，图片未上传')
        self.assertEqual(self.server.tickets, [])
        ui.shell('-b', ui.bundle, 'rm', cache + '/failure')
        self.server.reject = 504
        self.album()
        self.find('云端未能完成识别，请检查网络后重试')
        self.wait_events([('POST', 504)])
        self.server.reject = 401
        self.album()
        self.find('识票 Key 无效，请检查识别设置')
        self.wait_events([('POST', 401)])
        self.server.reject = 0
        self.server.reading.clear()
        self.server.release.clear()
        self.steps('rescan')
        self.assertTrue(self.server.reading.wait(8))
        self.steps('cancelScan')
        self.server.release.set()
        self.find('已取消识别，可手动填写或重识。')
        self.steps('save')
        self.find('counts')
        row, = self.payload()['records']
        self.assertEqual((row['title'], row['seat']), ('晚风吹过', '6排9座'))


if __name__ == '__main__':
    unittest.main(verbosity=2)

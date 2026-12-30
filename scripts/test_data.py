"""专项包在独立沙箱读写样本，网络只连接本机网盘和模型目录。"""
import csv
import io
import json
import os
import subprocess
import sys
import time
import unittest

import test_ui as ui

core = ui.root.parent / 'yingjian-core'
sys.path.insert(0, str(core / 'scripts'))
from device_dav import device_dav

ui.bundle = ui.main_bundle + '.data'
cases = json.loads((core / 'fixtures/backup_transfer_cases.json').read_text())
android = core / 'fixtures/device_exchange'


class DataCase(ui.DeviceCase):
    @classmethod
    def setUpClass(cls):
        cls.device = os.environ['OHOS_DEVICE']

    def setUp(self):
        super().setUp()
        app = ui.root / 'build' / ui.bundle.rsplit('.', 1)[1] / 'entry/build/default/outputs/default/entry-default-unsigned.hap'
        # 每个场景使用空白的 Asset Store 与偏好，保留正式应用和离线片库测试包。
        if ui.bundle in ui.shell('bm', 'dump', '-a'):
            subprocess.run(['devecocli', 'device', 'app', 'uninstall', '--device', self.device,
                            '--bundle', ui.bundle], check=True, stdout=subprocess.DEVNULL)
        subprocess.run(['devecocli', 'device', 'app', 'install', '--device', self.device, str(app)],
                       check=True, stdout=subprocess.DEVNULL)
        self.start()
        self.find('emptySync')
        self.addCleanup(self.stop)

    def dav(self):
        server = device_dav(self.base)
        self.addCleanup(server.__exit__, None, None, None)
        self.server = server.__enter__()
        address = '127.0.0.1:%d' % self.server.server_port
        port = 'tcp:%d' % self.server.server_port
        ui.hdc('rport', port, port)
        self.addCleanup(ui.hdc, 'fport', 'rm', port, port)
        self.fields = dict(davUrl='http://' + address + '/dav', davUser='u', davPassword='p',
                           davPhrase='journal-test', baseURL='http://' + address + '/v1',
                           visionKey='sample-vision', tmdb='edited-tmdb', omdb='')
        self.put('fields.json', self.fields)

    def put(self, name, value):
        src = self.base / name
        src.write_bytes(value if isinstance(value, bytes) else json.dumps(value, ensure_ascii=False).encode())
        ui.hdc('file', 'send', '-b', ui.bundle, src, ui.directory + '/' + name)

    def exported(self, suffix='json'):
        file = 'output.' + suffix
        ui.hdc('file', 'recv', '-b', ui.bundle, ui.directory + '/' + file, self.base / file)
        return (self.base / file).read_bytes()

    def steps(self, *buttons):
        for name in buttons:
            self.tap(name)
            time.sleep(.25)

    def scroll(self, down=True, panel='settingsScroll'):
        area = self.find(panel)
        if down:
            self.swipe(area, 'up')
        else:
            x, y = ui.center(area)
            ui.event('swipe', x, y // 2, x, y + y // 2, 2900)
            time.sleep(.55)

    def restart(self):
        self.stop()
        self.start()
        self.find('more')

    def wait_events(self, expected, limit=12):
        until = time.monotonic() + limit
        while time.monotonic() < until:
            if self.server.events[-len(expected):] == expected:
                return
            time.sleep(.15)
        self.fail(f'期望网盘请求 {expected}，实际为 {self.server.events}')

    def connect(self, *options):
        self.steps('emptySync', 'fill-davUrl', 'fill-davUser', 'fill-davPassword', 'fill-davPhrase')
        self.scroll(True, 'panelScroll')
        self.steps(*options, 'syncNow')

    def backup(self):
        self.steps('backup', '选择位置')
        self.find('已导出影见完整备份。')
        return json.loads(self.exported())


class Settings(DataCase):
    def test_custom_fields_backup_and_csv(self):
        sample = (core / 'fixtures/custom_fields.ios.json').read_bytes()
        self.reset(sample)
        expected = {r['title']: r.get('customFields') for r in json.loads(sample)['records']}
        self.steps('more', '设置')
        full = self.backup()
        self.assertEqual(6, full['schema'])
        self.assertEqual(expected, {r['title']: r.get('customFields') for r in full['records']})
        self.steps('exportCsv')
        self.find('已导出观影数据库。')
        self.put('input.csv', self.exported('csv'))
        self.steps('importFile', 'replace', '确认替换')
        self.find('已替换为 2 场。')
        self.assertEqual(expected, {r['title']: r.get('customFields') for r in self.payload()['records']})

    def test_transfer(self):
        self.reset()
        self.steps('more', '设置')
        self.put('input.json', (android / 'android.backup.json').read_bytes())
        self.steps('importFile')
        self.assertIn('有效 2 场', self.find('importSummary')['text'])
        self.steps('replace', '返回', 'panelDone')
        self.assertEqual(self.read(), ui.sample)
        self.steps('importFile', 'merge')
        self.find('新增 2 场，跳过重复 0 场。')
        self.assertEqual(len(self.payload()['records']), 38)
        self.steps('importFile', 'merge')
        self.find('新增 0 场，跳过重复 2 场。')
        self.steps('importFile', 'replace', '确认替换')
        self.find('已替换为 2 场。')
        disk = self.payload()
        self.assertEqual(len(disk['records']), 2)
        self.assertGreaterEqual(len(disk['tombstones']), 37)
        self.assertNotIn('backup-key', self.read().decode())
        self.restart()
        self.steps('more', '设置')
        full = self.backup()
        self.assertEqual((full['_type'], full['version'], full['schema']), ('yingjian-backup', 1, 4))
        self.assertNotIn('apiKeys', full)
        self.assertEqual(full['settings'], cases['ios']['settings'])
        self.assertEqual(full['records'], disk['records'])
        for key in ('posters', 'cinemaCorrections', 'tombstones'):
            self.assertEqual(full[key], disk[key])
        self.steps('exportJson')
        self.find('已导出观影数据库。')
        rows = json.loads(self.exported())
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[1]['note'], cases['ios']['records'][1]['note'])
        self.steps('exportCsv')
        self.find('已导出观影数据库。')
        data = self.exported('csv')
        self.assertTrue(data.startswith(b'\xef\xbb\xbf'))
        table = list(csv.DictReader(io.StringIO(data.decode('utf-8-sig'))))
        self.assertEqual(table[1]['备注'], rows[1]['note'])
        self.put('input.csv', data)
        self.steps('importFile', 'merge')
        self.find('新增 0 场，跳过重复 2 场。')

    def test_services_and_rollback(self):
        self.dav()
        self.steps('more', '设置')
        self.scroll()
        self.steps('vision', 'visionMode云端 AI', 'provider', '自定义（OpenAI 兼容）',
                   'fill-baseURL', 'fill-visionKey', 'checkVision')
        self.steps('从 2 个可用模型中选择', 'model-beta', 'panelDone')
        self.assertEqual(self.server.events, [('GET', 200)])
        self.scroll(False)
        self.put('input.json', cases['ios'])
        self.steps('importFile')
        ui.shell('-b', ui.bundle, 'mkdir', ui.snapshot)
        try:
            self.steps('merge')
            self.find('操作未完成')
            self.steps('返回', 'panelDone')
        finally:
            ui.shell('-b', ui.bundle, 'rmdir', ui.snapshot)
        self.restart()
        self.steps('more', '设置')
        before = self.backup()['settings']
        self.assertNotIn('tmdbKey', before)
        self.assertEqual(before['visionProvider'], 'custom')
        self.assertEqual(before['visionModels']['custom'], 'model-beta')
        self.steps('importFile', 'merge')
        self.find('新增 2 场，跳过重复 0 场。已保留本机自定义网关。')
        self.put('input.json', cases['web'])
        self.steps('importFile', 'replace', '确认替换')
        self.find('transferNotice')
        full = self.backup()
        self.assertEqual(len(full['records']), len(cases['web']['records']))
        self.assertEqual(full['settings']['visionCustomBaseURL'], self.fields['baseURL'])
        self.assertEqual(full['settings']['tmdbKey'], 'tmdb-backup-key')
        self.assertNotIn('sample-vision', json.dumps(full))

    def test_conflict_and_account(self):
        self.dav()
        self.server.path.write_bytes((android / 'android.snapshot.json.enc').read_bytes())
        self.connect('syncKeys')
        self.find('syncSuccess')
        self.steps('panelBack')
        self.find('film-id-2')
        self.restart()
        self.steps('more', '设置')
        full = self.backup()
        self.assertEqual(full['settings']['omdbKey'], 'omdb-backup-key')
        self.assertNotIn('journal-test', json.dumps(full))
        self.scroll()
        self.steps('movieKeys', 'fill-tmdb', 'fill-omdb', 'panelDone')
        self.scroll(False)
        disk = self.payload()
        self.assertTrue(disk['localOMDb']['cleared'])
        self.assertGreater(disk['localTMDB']['updatedAt'], 0)
        self.assertNotIn('apiKeys', disk)
        self.assertNotIn('edited-tmdb', self.read().decode())
        self.server.tag = 'W/"weak"'
        self.steps('quickSync')
        self.find('网盘只读。服务器没有提供可用的 ETag，已停止上传，本机修改仍保留。')
        self.assertFalse(any(method == 'PUT' for method, _ in self.server.events))
        self.server.tag = '"rev-0"'
        self.server.conflicts = 3
        self.steps('quickSync')
        self.find('网盘连续三次发生冲突，本机修改已保留，请重新同步。')
        self.assertEqual(self.server.events.count(('PUT', 412)), 3)
        self.assertEqual(self.payload(), disk)
        self.steps('quickSync')
        self.wait_events([('PUT', 204)])
        self.fields['davUser'] = 'other'
        self.put('fields.json', self.fields)
        self.steps('webdav', 'fill-davUser', 'panelDone')
        self.find('webdav')
        self.assertNotIn('localOMDb', self.payload())
        self.assertEqual(self.payload()['localTMDB']['updatedAt'], 0)
        self.assertEqual(self.payload()['records'], disk['records'])

    def test_late_get(self):
        self.dav()
        self.server.path.write_bytes((android / 'android.snapshot.json.enc').read_bytes())
        self.server.release.clear()
        self.connect('syncKeys')
        self.assertTrue(self.server.reading.wait(6))
        self.scroll(False, 'panelScroll')
        self.fields['davUser'] = 'other'
        self.put('fields.json', self.fields)
        self.steps('fill-davUser', 'panelDone')
        self.find('emptyAdd')
        self.server.release.set()
        self.wait_events([('GET', 200)])
        self.steps('homeSync')
        self.wait_events([('MKCOL', 401)])
        self.steps('homeSync')
        self.find('网盘拒绝访问，请检查用户名、应用密码和目录权限。')
        self.steps('panelBack')
        self.find('emptyAdd')
        self.assertFalse(any(method == 'PUT' for method, _ in self.server.events))

    def test_edit_while_deleted_on_another_device(self):
        self.dav()
        self.server.path.write_bytes((android / 'android.snapshot.json.enc').read_bytes())
        self.connect()
        self.find('syncSuccess')
        self.steps('panelBack')
        self.scroll(True, 'feed')
        self.server.path.write_bytes((android / 'deleted.snapshot.json.enc').read_bytes())
        self.server.reading.clear()
        self.server.release.clear()
        self.steps('homeSync', 'film-id-2', 'edit')
        self.assertTrue(self.server.reading.wait(6))
        self.server.release.set()
        self.find('draftNotice')
        self.steps('save')
        self.find('1 / 1')
        disk = self.payload()
        copy = next(r for r in disk['records'] if r['title'] == '花样年华')
        self.assertNotEqual(copy['id'], 'id-2')
        self.assertEqual(copy['note'], cases['ios']['records'][1]['note'])
        self.assertIn('id-2', [t['id'] for t in disk['tombstones']])

    def test_offline_and_retry(self):
        self.dav()
        self.server.path.write_bytes((android / 'android.snapshot.json.enc').read_bytes())
        self.fields['davPhrase'] = 'wrong'
        self.put('fields.json', self.fields)
        self.connect()
        self.find('无法读取网盘数据，请核对同步口令或检查文件是否损坏。')
        self.fields['davPhrase'] = 'journal-test'
        self.put('fields.json', self.fields)
        self.steps('fill-davPhrase', 'panelDone')
        self.find('emptyAdd')
        port = 'tcp:%d' % self.server.server_port
        ui.hdc('fport', 'rm', port, port)
        try:
            self.steps('homeSync')
            self.find('homeSync')
            time.sleep(1)
        finally:
            ui.hdc('rport', port, port)
        self.steps('homeSync')
        self.find('未能连接网盘，请检查网络和服务器地址后重试。')
        self.scroll(True, 'panelScroll')
        self.steps('syncNow')
        self.find('syncSuccess')
        self.steps('panelBack')
        self.find('counts')
        self.assertEqual(len(self.payload()['records']), 2)

    def test_auto_sync(self):
        self.dav()
        self.server.path.write_bytes((android / 'android.snapshot.json.enc').read_bytes())
        self.server.release.clear()
        self.connect('autoSync')
        self.assertTrue(self.server.reading.wait(6))
        self.steps('panelBack', 'emptyAdd', 'sampleTitle', 'save')
        self.find('counts')
        self.assertEqual(len(self.payload()['records']), 1)
        self.server.release.set()
        self.wait_events([('GET', 200)])
        self.find('3')
        self.assertEqual(len(self.payload()['records']), 3)
        self.assertNotIn('localTMDB', self.payload())
        self.wait_events([('PUT', 204)])
        self.server.events.clear()
        self.restart()
        self.wait_events([('MKCOL', 405), ('GET', 200)])
        self.steps('more', '设置')
        self.assertNotIn('tmdbKey', self.backup()['settings'])
        self.steps('panelDone')
        self.server.events.clear()
        self.scroll(False, 'feed')
        self.wait_events([('MKCOL', 405), ('GET', 200)])


if __name__ == '__main__':
    unittest.main(verbosity=2)

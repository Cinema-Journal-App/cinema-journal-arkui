#!/usr/bin/env python3
"""在 build 下给设备验证、系统分享和界面测试分别建立独立的应用沙箱。"""
import argparse
import json
import shutil
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('kind', choices=['probe', 'sender', 'uitest', 'data', 'tickets', 'benchmark'])
parser.add_argument('--release', action='store_true')
args = parser.parse_args()
kind = args.kind
root = Path(__file__).resolve().parents[1]
core = root.parent / 'yingjian-core'
out = root / 'build' / kind
out.mkdir(parents=True, exist_ok=True)
if not (core / 'dist/harmony/index.d.ts').exists():
    subprocess.run(['scripts/build-harmony.sh', '--build-only'], cwd=core, check=True)
subprocess.run(['python3', 'scripts/prepare.py'], cwd=root, check=True)

for f in ['oh-package.json5', 'hvigorfile.ts', 'build-profile.json5']:
    shutil.copy2(root / f, out / f)
for folder in ['AppScope', 'hvigor', 'entry']:
    shutil.copytree(root / folder, out / folder, dirs_exist_ok=True,
                    ignore=shutil.ignore_patterns('build', '.preview', '.cxx', 'oh_modules'))


def write(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + '\n')


main = out / 'entry/src/main'
app = out / 'AppScope/app.json5'
profile = json.loads(app.read_text())
profile['app']['bundleName'] += '.' + kind
write(app, profile)
if kind in ('uitest', 'data', 'tickets') and not args.release:
    # 设备测试通过 ArkUI 控制器输入片名，避免依赖模拟器的软键盘配置。
    form = main / 'ets/components/Editor.ets'
    code = form.read_text().replace('@Styles', 'const titleInput = new TextInputController()\n\n@Styles')
    code = code.replace("TextInput({ text: this.fieldText,",
                        "TextInput({ controller: this.keyName === 'title' ? titleInput : undefined, text: this.fieldText,")
    code = code.replace('}).id(this.keyName)', '}).enableKeyboardOnFocus(false).id(this.keyName)')
    code = code.replace("this.heading('影片')",
                        "Button('填入样例片名').id('sampleTitle').onClick((): void => { titleInput.addText('P11Movie') })")
    if kind == 'tickets':
        code = "import { fillField } from './DeviceFiles'\n" + form.read_text()
        code = code.replace('struct FormEntry {', 'struct FormEntry {\n  private input = new TextInputController()\n  private area = new TextAreaController()')
        code = code.replace('TextInput({ text: this.fieldText,', 'TextInput({ controller: this.input, text: this.fieldText,')
        code = code.replace('TextArea({ text: this.fieldText,', 'TextArea({ controller: this.area, text: this.fieldText,')
        code = code.replace('}).id(this.keyName)', '}).enableKeyboardOnFocus(false).id(this.keyName)')
        code = code.replace('Text(this.caption)', """Text(this.caption)
            .id('fill-' + this.keyName).onClick((): void => {
              fillField(this.getUIContext().getHostContext() as common.UIAbilityContext, this.keyName,
                this.multiline ? this.area : this.input, this.fieldText.length)
            })""")
        model = main / 'ets/model'
        tickets = model / 'TicketForm.ets'
        tickets.write_text(tickets.read_text().replace('return selectTicket()', "return loadTicket(host.filesDir + '/sample.jpg')"))
        recognition = model / 'TicketRecognition.ets'
        source = recognition.read_text().replace('export async function findCodes(', 'async function scanCodes(')
        source = source.replace('ready = await textRecognition.init()', 'ready = true')
        source = source.replace('if (ready) { await textRecognition.release() }', '')
        source = source.replace('textRecognition.recognizeText({ pixelMap: pixels })', "ticketLines('lines')")
        source = source.replace('textRecognition.recognizeText({ pixelMap: upright })', "ticketLines('aligned')")
        imports, body = source.split('\n\n', 1)
        recognition.write_text(imports + '\n' + (root / 'scripts/DeviceTickets.ets').read_text() + '\n' + body)
    form.write_text(code)
    if kind in ('data', 'tickets'):
        components = main / 'ets/components'
        shutil.copy2(root / 'scripts/DeviceFiles.ets', components)
        shutil.copytree(core / 'fixtures/discovery', main / 'resources/rawfile/discovery', dirs_exist_ok=True)
        # 地点服务返回同名异地分店，城市判断与缓存仍由正式实现负责。
        search = main / 'ets/model/PlaceSearch.ets'
        source = search.read_text().replace("import { site } from '@kit.MapKit'", "import { fileIo } from '@kit.CoreFileKit'")
        start = source.index('    const request: site.SearchByTextParams')
        end = source.index('  async resolve(', start)
        search.write_text(source[:start] + """    if (fileIo.accessSync(this.host.filesDir + '/places.offline')) { throw new Error('Offline') }
    const name = text.slice(text.indexOf(' ') + 1)
    const options: CinemaPoint[] = [{ name: name, address: '上海', latitude: 31.22, longitude: 121.51 }]
    if (text.startsWith('北京 万达')) {
      options.push({ name: name, address: '北京 建国路', latitude: 39.909, longitude: 116.475 })
    }
    return options
  }

""" + source[end:])
        canvas = components / 'MapCanvas.ets'
        canvas.write_text(canvas.read_text().replace(
            "return !!this.center && this.locator.service === 'huawei' && !this.locator.huaweiDenied && !this.nativeFailed", 'return false'))
        # 用本地图片和共享核心的 Photon 响应验证街道图、地点检索及坐标，专项包不连接公共地图服务。
        write(main / 'resources/rawfile/discovery/places.json',
              json.loads((core / 'fixtures/place_search.json').read_text())['response'])
        streets = components / 'OpenStreetMap.ets'
        source = streets.read_text()
        start = source.index('      const result = await request.request')
        end = source.index('      try {\n        const pixels', start)
        streets.write_text(source[:start] + """      const manager = this.getUIContext().getHostContext()!.resourceManager
      const bytes = await manager.getRawFileContent('discovery/dawn.png')
      const source = image.createImageSource(bytes.buffer as ArrayBuffer)
""" + source[end:])
        shutil.copy2(root / 'scripts/DeviceFilms.ets', main / 'ets/model')
        index = main / 'ets/pages/Index.ets'
        source = "import { installFixtures } from '../model/DeviceFilms'\n" + index.read_text()
        index.write_text(source.replace("this.journal.load()", """installFixtures(this.getUIContext().getHostContext() as common.UIAbilityContext)
    this.journal.load()""", 1))
        remote = main / 'ets/model/RemoteTransport.ets'
        source = "import { fixtureResponse } from './DeviceFilms'\n" + remote.read_text()
        remote.write_text(source.replace("    const req = new rcp.Request", """    if (message.url.startsWith('https://photon.komoot.io/') ||
      message.url.startsWith('https://api.tmdb.org/') || message.url.startsWith('https://www.omdbapi.com/')) {
      return fixtureResponse(message.url)
    }
    const req = new rcp.Request"""))
        catalog = main / 'ets/model/FilmCatalog.ets'
        catalog.write_text("import { downloadCover } from './DeviceFilms'\n" +
                           catalog.read_text().replace("import { downloadCover, FilmRequest", "import { FilmRequest"))
        query = components / 'DiscoveryParts.ets'
        source = "import { common } from '@kit.AbilityKit'\nimport { fillField } from './DeviceFiles'\n" + query.read_text()
        source = source.replace('export struct QueryField {', 'export struct QueryField {\n  private input = new TextInputController()')
        source = source.replace("TextInput({ text: this.currentText", "TextInput({ controller: this.input, text: this.currentText")
        source = source.replace("}).id(this.keyName)", "}).id(this.keyName).enableKeyboardOnFocus(false)")
        query.write_text(source.replace('      TextInput({ controller: this.input,', """        .id('fill-' + this.keyName).onClick((): void => {
          fillField(this.getUIContext().getHostContext() as common.UIAbilityContext, this.keyName, this.input, this.currentText.length)
        })
      TextInput({ controller: this.input,"""))
        settings = components / 'Settings.ets'
        source = "import { DeviceFiles } from './DeviceFiles'\n" + settings.read_text()
        settings.write_text(source.replace('this.syncSection()', 'DeviceFiles()\n            this.syncSection()'))
        parts = components / 'PanelParts.ets'
        source = "import { common } from '@kit.AbilityKit'\nimport { fillField } from './DeviceFiles'\n" + parts.read_text()
        source = source.replace('export struct SettingField {', 'export struct SettingField {\n  private input = new TextInputController()')
        source = source.replace('TextInput({ text: this.currentText,', 'Row() {\n      TextInput({ controller: this.input, text: this.currentText,')
        source = source.replace('}).id(this.keyName)', '}).enableKeyboardOnFocus(false).layoutWeight(1).id(this.keyName)')
        source = source.replace('=> this.update(text))', """=> this.update(text))
      Button('填入').height(34).id('fill-' + this.keyName).onClick((): void => {
        fillField(this.getUIContext().getHostContext() as common.UIAbilityContext, this.keyName, this.input, this.currentText.length)
      })
      }""")
        parts.write_text(source)
        journal = main / 'ets/model/Journal.ets'
        source = "import { testSource, testTarget } from '../components/DeviceFiles'\n" + journal.read_text()
        source = source.replace('await pickDocument(this.host)', 'await testSource(this.host)')
        source = source.replace('await chooseLocation(this.host, name)', 'await testTarget(this.host, name)')
        journal.write_text(source)
elif kind == 'benchmark':
    import sys

    for count in (1000, 5000):
        with (main / 'resources/rawfile' / f'{count}.json').open('wb') as stream:
            subprocess.run([sys.executable, core / 'scripts/make-test-library.py', str(count)], stdout=stream, check=True)
    shutil.copy2(root / 'probe/Benchmark.ets', main / 'ets/Benchmark.ets')

    def instrument(path, replacements):
        src = main / 'ets' / (path + '.ets')
        code = "import { bench } from '../Benchmark'\n" + src.read_text()
        for old, new in replacements:
            if code.count(old) != 1:
                raise ValueError(f'{path}: {old}')
            code = code.replace(old, new)
        src.write_text(code)

    instrument('entryability/EntryAbility', [
        ('inbox.open(this.context)', 'bench.setup(this.context, want)\n    inbox.open(this.context)'),
        ('setAppearance(this.context, prefs.getSync', """if (Number(want.parameters?.['seed']) > 0) { prefs.putSync('tickets', false); prefs.flush() }
      setAppearance(this.context, prefs.getSync"""),
        ("await stage.loadContent('pages/Index')",
         "await stage.loadContent('pages/Index')\n      if (this.mainWindow) { bench.observe(this.mainWindow) }")])
    instrument('model/Journal', [
        ('await this.publish(0)\n      this.matchMissing()', 'await this.publish(0)\n      bench.ready()\n      this.matchMissing()'),
        ('this.tickets = !this.tickets', "bench.start('toggle')\n    this.tickets = !this.tickets\n    bench.ready()"),
        ('this.shareID = id', "bench.start('annual')\n    this.shareID = id"),
        ('    this.detailSession++\n', "    bench.start('detailOpen')\n    this.detailSession++\n"),
        ('    this.push(name)\n  }', "    if (name === 'stats') { bench.start('statsOpen') }\n    this.push(name)\n  }")])
    instrument('components/StatsPage', [
        ('      if (this.pending === key) { this.stats = report }',
         '      if (this.pending === key) { this.stats = report; bench.ready(\'statsOpen\') }')])
    instrument('components/Detail', [
        ('  private finishEntry(): void {', "  private finishEntry(): void {\n    bench.finish('detailOpen')"),
        ('  private requestDismiss(): void {', "  private requestDismiss(): void {\n    bench.start('detailBack')"),
        ("      this.journal.routes.removeByName('detail')\n    }\n  }",
         "      this.journal.routes.removeByName('detail')\n    }\n    bench.ready()\n  }"),
        ("  private onPagePanEnd(velocityX: number): void {\n    if (this.gestureLock !== 'swipe') { return }",
         "  private onPagePanEnd(velocityX: number): void {\n    if (this.gestureLock !== 'swipe') { return }\n    bench.start('quickPage')"),
        ('        this.motion.pagePos = this.pageTo\n        this.pageAnimActive = false',
         '        this.motion.pagePos = this.pageTo\n        this.pageAnimActive = false\n        bench.finish(\'quickPage\')')])
    instrument('components/Home', [
        ('(): void => this.showRail()', "(): void => { bench.start(this.journal.tickets ? 'tickets' : 'posters'); this.showRail() }"),
        ('(): void => this.fadeRail()', '(): void => { bench.finish(this.journal.tickets ? \'tickets\' : \'posters\'); this.fadeRail() }')])
    instrument('components/SharePreview', [('this.preview = file', 'this.preview = file; bench.finish(\'annual\')')])
    instrument('components/SearchPage', [
        ("this.getUIContext().getFocusController().requestFocus('query')",
         'setTimeout((): void => { this.measureQuery() }, 500)'),
        ('  private refresh(reset:', """  private measureQuery(): void {
    this.term = '北京 万达'
    this.sortIndex = bench.query % 2
    bench.start('search')
    this.refresh(true, true)
  }

  private refresh(reset:"""),
        ('this.found = result', """this.found = result
      bench.finish(result.ids.length)
      bench.query++
      if (bench.query < 5) {
        setTimeout((): void => { this.measureQuery() }, 180)
      }""")])
elif kind == 'uitest':
    shutil.copy2(root / 'probe/ScrollFrames.ets', main / 'ets/ScrollFrames.ets')
    for path in ['entryability/EntryAbility', 'components/Home']:
        src = main / 'ets' / (path + '.ets')
        code = "import { frames } from '../ScrollFrames'\n" + src.read_text()
        code = code.replace("await stage.loadContent('pages/Index')",
                            "await stage.loadContent('pages/Index')\n    frames.observe(this.mainWindow, this.context.filesDir)")
        code = code.replace("(): void => this.showRail()", "(): void => { frames.start(); this.showRail() }")
        code = code.replace("(): void => this.fadeRail()", "(): void => { frames.stop(this.journal.tickets); this.fadeRail() }")
        src.write_text(code)
else:
    label = '影见验票' if kind == 'probe' else '影见样票'
    for strings in (out / 'AppScope/resources/base/element/string.json', main / 'resources/base/element/string.json'):
        data = json.loads(strings.read_text())
        for item in data['string']:
            if item['name'] in ['app_name', 'EntryAbility_label']:
                item['value'] = label
        write(strings, data)
    shutil.rmtree(main / 'ets')
    shutil.copytree(root / 'probe' / kind, main / 'ets')
    shutil.copy2(root / 'probe/TicketFile.ets', main / 'ets')
    shutil.rmtree(main / 'resources/rawfile/logos')
    shutil.copy2(core / 'docs/p1.1/controls/ticket.png', main / 'resources/rawfile/ticket.png')
    if kind == 'probe':
        config = main / 'module.json5'
        module = json.loads(config.read_text())
        module['module']['requestPermissions'] = [{'name': 'ohos.permission.INTERNET'}]
        write(config, module)
    else:
        config = main / 'module.json5'
        module = json.loads(config.read_text())
        module['module']['abilities'][0]['skills'] = module['module']['abilities'][0]['skills'][:1]
        module['module'].pop('requestPermissions', None)
        write(config, module)
        shutil.rmtree(out / 'entry/libs')
        write(out / 'entry/oh-package.json5', {'name': 'entry', 'version': '0.1.0', 'dependencies': {}})
subprocess.run(['ohpm', 'install'], cwd=out, check=True)
subprocess.run(['devecocli', 'build', '--build-mode', 'release' if args.release else 'debug'], cwd=out, check=True)

import { common } from '@kit.AbilityKit'
import { fileIo, picker } from '@kit.CoreFileKit'
import { chooseLocation, ImportPreview, readDocument } from '../model/Transfer'

// 设备测试用应用沙箱代替每次手工选文件。发布与回读按钮单独走系统选择器。
export async function testSource(host: common.UIAbilityContext): Promise<ImportPreview> {
  const csv = host.filesDir + '/input.csv'
  try { return readDocument(fileIo.accessSync(csv) ? csv : host.filesDir + '/input.json') }
  catch { throw new Error('无法读取测试文件。') }
}

export async function testTarget(host: common.UIAbilityContext, name: string): Promise<string> {
  return host.filesDir + (name.endsWith('.csv') ? '/output.csv' : '/output.json')
}

export function fillField(host: common.UIAbilityContext, key: string,
  controller: TextInputController | TextAreaController, length: number): void {
  try {
    const fields = JSON.parse(fileIo.readTextSync(host.filesDir + '/fields.json')) as Record<string, string>
    if (length > 0) { controller.deleteText({ start: 0, end: length }) }
    if (fields[key]) { controller.addText(fields[key]) }
  } catch {
    console.error('测试输入失败 ' + key)
  }
}

@ComponentV2
export struct DeviceFiles {
  @Local note: string = ''
  private host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext

  private async share(publish: boolean): Promise<void> {
    try {
      const location = publish ? await chooseLocation(this.host, 'YJ12-Android.json') :
        (await new picker.DocumentViewPicker(this.host).select({ maxSelectNumber: 1 }))[0]
      if (!location) { return }
      const handle = await fileIo.open(location, publish ?
        (fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC) : fileIo.OpenMode.READ_ONLY)
      try {
        if (publish) { await fileIo.copyFile(this.host.filesDir + '/input.json', handle.fd) }
        else { await fileIo.copyFile(handle.fd, this.host.filesDir + '/collected.json') }
      } finally {
        await fileIo.close(handle)
      }
      this.note = publish ? '样本已另存' : '文件已回读'
    } catch (e) {
      this.note = '测试文件传递失败 ' + (e as Error).message
    }
  }

  build() {
    Column() {
      Row() {
        Button('另存样本').id('testPublish').onClick((): void => { this.share(true) })
        Button('回读文件').id('testCollect').onClick((): void => { this.share(false) })
      }
      Text(this.note)
    }.margin({ top: 8 })
  }
}

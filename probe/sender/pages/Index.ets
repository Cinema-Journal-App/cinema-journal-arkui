import { fileIo } from '@kit.CoreFileKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { common } from '@kit.AbilityKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { image } from '@kit.ImageKit'
import { systemShare } from '@kit.ShareKit'
import { uniformTypeDescriptor } from '@kit.ArkData'
import { example } from '../TicketFile'

@Entry
@ComponentV2
struct Index {
  @Local message: string = '在分享面板选择「影见」或「影见验票」'

  private async copy(): Promise<void> {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext
      const bytes = await host.resourceManager.getRawFileContent('ticket.png')
      const source = image.createImageSource(bytes.buffer)
      try {
        const picture = await source.createPixelMap()
        const data = pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, picture)
        await pasteboard.getSystemPasteboard().setData(data)
        this.message = '已复制，请在「影见」点粘贴'
      } finally { await source.release() }
    } catch (error) {
      this.message = (error as Error).message
    }
  }

  private async share(): Promise<void> {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext
      const data = new systemShare.SharedData({
        utd: uniformTypeDescriptor.UniformDataType.PNG,
        uri: await example(host), title: '影见 · 测试票'
      })
      const sender = new systemShare.ShareController(data)
      await sender.show(host, {
        previewMode: systemShare.SharePreviewMode.DETAIL, selectionMode: systemShare.SelectionMode.SINGLE
      })
    } catch (error) {
      this.message = (error as Error).message
    }
  }

  private async saved(): Promise<void> {
    try {
      const picker = new photoAccessHelper.PhotoViewPicker()
      const found = await picker.select({ MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1 })
      if (!found.photoUris.length) { return }
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext
      const original = await fileIo.open(found.photoUris[0], fileIo.OpenMode.READ_ONLY)
      try {
        await fileIo.copyFile(original.fd, host.filesDir + '/saved.png')
        this.message = '已取回原图 saved.png'
      } finally { await fileIo.close(original) }
    } catch (error) {
      this.message = (error as Error).message
    }
  }

  build() {
    Column({ space: 22 }) {
      Image($rawfile('ticket.png')).width('100%').aspectRatio(1280 / 820).objectFit(ImageFit.Contain)
      Text(this.message).fontColor($r('app.color.ink'))
      Button('分享合成样票').backgroundColor($r('app.color.accent')).id('share').onClick((): void => {
        this.share()
      })
      Button('复制合成样票').backgroundColor($r('app.color.accent')).id('copy').onClick((): void => {
        this.copy()
      })
      Button('选回相册原图').backgroundColor($r('app.color.accent')).id('saved').onClick((): void => {
        this.saved()
      })
    }.width('100%').height('100%').padding(20).backgroundColor($r('app.color.paper'))
    .justifyContent(FlexAlign.Center)
  }
}

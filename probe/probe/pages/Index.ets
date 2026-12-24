import { common } from '@kit.AbilityKit'
import { ProbeModel, probe } from '../Probe'

@ComponentV2
struct StatusCard {
  @Require @Param labelText: string
  @Require @Param result: string

  build() {
    Column({ space: 6 }) {
      Text(this.labelText).fontSize(13).fontColor($r('app.color.accent'))
      Text(this.result).fontSize(15).fontColor($r('app.color.ink')).id(this.labelText)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(18)
    .backgroundColor($r('app.color.surface')).borderRadius(16)
  }
}

@Entry
@ComponentV2
struct Index {
  @Local model: ProbeModel = probe

  private host(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('影见 · 设备验证').fontSize(24).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        StatusCard({ labelText: '图片来源', result: this.model.inputLabel })
        StatusCard({ labelText: 'Scan Kit', result: this.model.barcodes })
        StatusCard({ labelText: 'Core Vision Kit', result: this.model.ocr })
        StatusCard({ labelText: 'Map Kit', result: this.model.maps })
        Button('读取合成样票').id('read').enabled(!this.model.working)
          .backgroundColor($r('app.color.accent')).onClick((): void => { this.model.sample(this.host()) })
        Button('查询北京影院（联网）').id('map')
          .backgroundColor($r('app.color.accent')).onClick((): void => { this.model.search(this.host()) })
      }.width('100%').padding(20).constraintSize({ maxWidth: 680 })
    }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
  }
}

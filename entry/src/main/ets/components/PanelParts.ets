import { Journal } from '../model/Journal'
import { localDay } from '../model/Library'
import { accent, BarAction, Chevron, iconColor, ink, line, muted, paper, RoundAction, surface, PageFocus } from './Design'

@ComponentV2
export struct FormSheet {
  @Require @Param journal: Journal
  @Param sideBySide: boolean = false
  @Param preview: boolean = false
  @Require @BuilderParam content: () => void
  @Param blockBack: boolean = false
  @Event shown: () => void = () => {}
  @Event leaving: () => void = () => {}
  private depth: number = 0

  aboutToAppear(): void {
    this.depth = ++this.journal.openForms
  }

  aboutToDisappear(): void { this.journal.openForms-- }

  @Computed
  get covered(): boolean { return this.depth < this.journal.openForms }

  @Computed
  get formTransition(): NavigationSystemTransitionType {
    if (this.journal.motionReduced) { return NavigationSystemTransitionType.NONE }
    return this.journal.largeWindow ? NavigationSystemTransitionType.FADE : NavigationSystemTransitionType.SLIDE_BOTTOM
  }

  build() {
    NavDestination() {
      Stack() {
        if (this.journal.largeWindow) {
          Column().width('100%').height('100%').backgroundColor(this.depth > 1 ? Color.Transparent : '#66000000')
            .hitTestBehavior(HitTestMode.Block)
        }
        Stack() {
          this.content()
          if (this.journal.largeWindow && this.covered && (this.sideBySide || this.preview)) {
            Column().width('100%').height('100%').backgroundColor('#66000000')
              .transition(TransitionEffect.OPACITY.animation({ duration: this.journal.motionReduced ? 0 : 160 }))
          }
        }.width(this.journal.largeWindow
          ? 'calc(100% - ' + (2 * Math.max(20, this.journal.insets.left, this.journal.insets.right)) + 'vp)' : '100%')
        .height(this.journal.largeWindow
          ? 'calc(100% - ' + (2 * Math.max(28, this.journal.insets.top, this.journal.insets.bottom)) + 'vp)' : '100%')
        .padding(this.journal.largeWindow ? 0 : this.journal.insets.topAndSides)
        .constraintSize({
          maxWidth: this.journal.largeWindow ? (this.sideBySide ? 1200 : 580) : '100%',
          maxHeight: this.journal.largeWindow ? (this.sideBySide || this.preview ? 880 : 680) : '100%'
        })
        .backgroundColor(paper).borderRadius(this.journal.largeWindow ? 30 : 0).clip(true)
      }.width('100%').height('100%')
    }.hideTitleBar(true).mode(NavDestinationMode.DIALOG)
    .systemTransition(this.formTransition)
    .attributeModifier(new PageFocus(this.covered))
    .onBackPressed((): boolean => this.blockBack)
    .onShown((): void => this.shown())
    .onWillDisappear((): void => this.leaving())
  }
}

@ComponentV2
export struct PanelBar {
  @Require @Param journal: Journal
  @Require @Param titleText: string
  @Param rightText: string = '保存'
  @Param allowSave: boolean = true
  @Param canReturn: boolean = true
  @Event done: () => void = () => {}

  build() {
    Row() {
      Row() {
        if (this.canReturn) {
          RoundAction({ symbolImage: $r('sys.symbol.chevron_backward'), labelText: '返回', diameter: 44, glyphSize: 22,
            act: (): void => this.journal.back() }).id('panelBack')
        }
      }.width(64)
      Text(this.titleText).fontSize(17).fontWeight(600).fontColor(ink)
        .layoutWeight(1).textAlign(TextAlign.Center).maxLines(2).minFontSize(13).maxFontSize(17)
      BarAction({ actionId: 'panelDone', caption: this.rightText, available: this.allowSave && !this.journal.busy,
        act: (): void => this.done() })
    }.constraintSize({ maxWidth: 720 }).width('100%').height(60).padding({ left: 14, right: 14 })
  }
}

@ComponentV2
export struct SettingRow {
  @Require @Param caption: string
  @Require @Param rowId: string
  @Param detailText: string = ''
  @Param glyph: Resource | undefined = undefined
  @Param arrow: boolean = false
  @Param canTap: boolean = true
  @Param danger: boolean = false
  @Event selectRow: () => void = () => {}

  build() {
    Row({ space: 10 }) {
      if (this.glyph) {
        Image(this.glyph).colorFilter(iconColor(this.getUIContext(), accent)).width(21).height(21)
          .objectFit(ImageFit.Contain)
      }
      Text(this.caption).fontSize(16).fontColor(this.danger ? $r('app.color.remove') : this.glyph ? accent : ink)
        .lineBreakStrategy(LineBreakStrategy.BALANCED).layoutWeight(1)
      if (this.detailText) {
        Text(this.detailText).fontSize(14).fontColor(muted).textAlign(TextAlign.End).constraintSize({ maxWidth: '45%' })
      }
      if (this.arrow) { Chevron().opacity(0.6) }
    }.width('100%').constraintSize({ minHeight: 51 })
    .padding({ left: 20, right: this.arrow || this.detailText ? 20 : 12, top: 10, bottom: 10 })
    .id(this.rowId).opacity(this.canTap ? 1 : 0.46).enabled(this.canTap)
    .onClick((): void => this.selectRow())
  }
}

@ComponentV2
export struct PanelHeading {
  @Require @Param caption: string

  build() {
    Text(this.caption).fontSize(15).fontColor(muted).fontWeight(FontWeight.Medium)
      .margin({ top: 16, bottom: 8, left: 20 })
  }
}

@ComponentV2
export struct PanelHint {
  @Require @Param caption: string
  @Param failed: boolean = false

  build() {
    Text(this.caption).fontColor(this.failed ? $r('app.color.remove') : muted).fontSize(12)
      .lineHeight(17).textAlign(TextAlign.Start).width('100%').padding({ top: 7, left: 20, right: 17 })
  }
}

@ComponentV2
export struct SettingLine {
  build() {
    Divider().color(line).strokeWidth(0.7).margin({ left: 20 })
  }
}

@ComponentV2
export struct SettingField {
  @Require @Param caption: string
  @Require @Param keyName: string
  @Require @Param currentText: string
  @Param secret: boolean = false
  @Param isAddress: boolean = false
  @Event update: (text: string) => void = () => {}

  build() {
    Column() {
      if (this.currentText.length > 0) {
        Text(this.caption).fontSize(12).fontColor(muted).margin({ top: 9 })
      }
      TextInput({ text: this.currentText, placeholder: this.caption }).id(this.keyName)
        .type(this.secret ? InputType.Password : (this.isAddress ? InputType.URL : InputType.Normal))
        .enableAutoFill(false).fontColor(ink).fontSize(16).placeholderColor(muted)
        .backgroundColor(Color.Transparent).padding(0).height(this.currentText.length ? 39 : 54)
        .onChange((text: string): void => this.update(text))
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 16, right: 16 })
  }
}

@ComponentV2
export struct PanelChoice {
  @Require @Param labels: string[]
  @Require @Param chosen: string
  @Require @Param idPrefix: string
  @Event selectOption: (name: string) => void = () => {}

  build() {
    Row() {
      ForEach(this.labels, (name: string) => {
        Text(name).layoutWeight(1).constraintSize({ minHeight: 40 }).textAlign(TextAlign.Center)
          .fontColor(ink).fontSize(14).fontWeight(this.chosen === name ? FontWeight.Bold : FontWeight.Normal)
          .borderRadius(24).backgroundColor(this.chosen === name ? surface : Color.Transparent)
          .id(this.idPrefix + name).accessibilityText(name + (this.chosen === name ? '，已选' : ''))
          .onClick((): void => this.selectOption(name))
      }, (name: string): string => name)
    }.padding(3).borderRadius(26).backgroundColor(line).width('100%')
  }
}

@ComponentV2
export struct SyncFeedback {
  @Require @Param journal: Journal

  private stamp(time: number): string {
    const date = new Date(time)
    return localDay(date) + '  ' + String(date.getHours()).padStart(2, '0') + ':' +
      String(date.getMinutes()).padStart(2, '0') + ':' + String(date.getSeconds()).padStart(2, '0')
  }

  build() {
    Column() {
      if (this.journal.syncError) { PanelHint({ caption: this.journal.syncError, failed: true }).id('syncError') }
      if (this.journal.syncedAt > 0) {
        PanelHint({ caption: '上次同步　' + this.stamp(this.journal.syncedAt) }).id('syncSuccess')
      }
      if (this.journal.pending && !this.journal.syncing) {
        PanelHint({ caption: '有本机更改待同步' }).id('syncPending')
      }
    }.width('100%')
  }
}

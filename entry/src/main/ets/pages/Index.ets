import { accessibility } from '@kit.AccessibilityKit'
import { KeyboardAvoidMode } from '@kit.ArkUI'
import { common } from '@kit.AbilityKit'
import { Journal } from '../model/Journal'
import { Home } from '../components/Home'
import { PosterChooser } from '../components/PosterChooser'
import { Titles, TitleRename } from '../components/Titles'
import { VenuePage } from '../components/Cinemas'
import { SearchPage } from '../components/SearchPage'
import { SharePreview } from '../components/SharePreview'
import { ScreeningPage } from '../components/ScreeningPage'
import { StatsPage, VisitsPage } from '../components/StatsPage'
import { Detail } from '../components/Detail'
import { Editor } from '../components/Editor'
import { ImportPanel, SettingsPanel, SyncPanel } from '../components/Settings'
import { KeysPanel, VisionPanel } from '../components/Services'
import { CreditsPanel, PrivacyPanel } from '../components/Privacy'
import { accent, ink, muted, onAccent, paper, paperTint } from '../components/Design'

@Entry
@ComponentV2
struct Index {
  @Local journal: Journal = new Journal(this.getUIContext().getHostContext() as common.UIAbilityContext)
  private ticker: number = -1

  private readerChanged = (reading: boolean): void => {
    this.journal.reading = reading
  }

  aboutToAppear(): void {
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE_WITH_CARET)
    this.journal.insets.attach(this.getUIContext())
    this.journal.reading = accessibility.isScreenReaderOpenSync()
    accessibility.on('screenReaderStateChange', this.readerChanged)
    this.journal.load()
  }

  onPageShow(): void {
    this.journal.foreground = true
    this.journal.onActive()
    this.journal.refresh()
    this.ticker = setInterval((): void => { this.journal.refresh() }, 60000)
  }

  onPageHide(): void {
    this.journal.foreground = false
    clearInterval(this.ticker)
  }

  aboutToDisappear(): void {
    this.journal.insets.detach()
    accessibility.off('screenReaderStateChange', this.readerChanged)
    this.journal.dispose()
    clearInterval(this.ticker)
  }

  @Monitor('journal.problem')
  showProblem(): void {
    if (!this.journal.loaded || !this.journal.problem) { return }
    this.getUIContext().showAlertDialog({
      title: '操作未完成', message: this.journal.problem,
      confirm: { value: '返回', action: (): void => { this.journal.problem = '' } },
      cancel: (): void => { this.journal.problem = '' }
    })
  }

  @Builder
  destination(name: string) {
    if (name === 'share') {
      SharePreview({ journal: this.journal })
    } else if (name === 'screening') {
      ScreeningPage({ journal: this.journal })
    } else if (name === 'stats') {
      StatsPage({ journal: this.journal })
    } else if (name === 'visits') {
      VisitsPage({ journal: this.journal })
    } else if (name === 'search') {
      SearchPage({ journal: this.journal })
    } else if (['cinema', 'cinemas', 'merges', 'changeCinema', 'footprints', 'location'].includes(name)) {
      VenuePage({ journal: this.journal, page: name })
    } else if (name === 'titles') {
      Titles({ journal: this.journal })
    } else if (name === 'rename') {
      TitleRename({ journal: this.journal })
    } else if (name === 'poster') {
      PosterChooser({ journal: this.journal })
    } else if (name === 'detail') {
      Detail({ journal: this.journal })
    } else if (name === 'editor') {
      Editor({ journal: this.journal })
    } else if (name === 'settings') {
      SettingsPanel({ journal: this.journal })
    } else if (name === 'sync') {
      SyncPanel({ journal: this.journal })
    } else if (name === 'keys') {
      KeysPanel({ journal: this.journal })
    } else if (name === 'vision') {
      VisionPanel({ journal: this.journal })
    } else if (name === 'import') {
      ImportPanel({ journal: this.journal })
    } else if (name === 'privacy') {
      PrivacyPanel({ journal: this.journal })
    } else if (name === 'credits') {
      CreditsPanel({ journal: this.journal })
    }
  }

  build() {
    Stack() {
      if (this.journal.loaded) {
        Home({ journal: this.journal, destination: this.destination })
        if (this.journal.insets.bottom > 0 && this.journal.reel.length === 0) {
          Row().width('100%').height(this.journal.insets.bottom + 16).position({ bottom: 0 })
            .linearGradient({ angle: 180, colors: [
              [paperTint(this.getUIContext(), '00'), 0], [paperTint(this.getUIContext(), 'BC'), 1]
            ] }).hitTestBehavior(HitTestMode.None)
        }
      } else if (this.journal.problem) {
        Column({ space: 18 }) {
          Text('暂时无法读取片库').fontSize(21).fontWeight(FontWeight.Bold).fontColor(ink)
          Text(this.journal.problem).fontSize(15).fontColor(muted)
          Button('重新读取').fontColor(onAccent).backgroundColor(accent).id('retry')
            .onClick((): void => { this.journal.load() })
        }.padding(32)
      } else {
        LoadingProgress().width(40).height(40).color(accent)
      }
    }.width('100%').height('100%').backgroundColor(paper)
  }
}

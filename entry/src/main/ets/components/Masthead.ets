import { Journal, themeNames } from '../model/Journal'
import { MonthMark } from '../model/HomeFeed'
import { YearBlock } from '../model/Library'
import { Chevron, iconColor, themeColor, accent, ink, line, mono, muted, onAccent, serif, surface, TitleMaterial } from './Design'
import { ReviewSwitch } from './StatsCharts'

interface PopupVisibleChange {
  isVisible: boolean
}

@ComponentV2
struct Wordmark {
  @Param small: boolean = false

  build() {
    Row({ space: this.small ? 6 : 12 }) {
      Text('影见').fontSize(this.small ? 22 : 38).fontWeight(FontWeight.Bolder).fontColor(ink)
        .letterSpacing(-1).maxLines(1)
      Divider().vertical(true).height(this.small ? 21 : 30).color(accent).strokeWidth(1.5)
      Text('CINEMA\nJOURNAL').fontWeight(FontWeight.Bold).fontSize(this.small ? 8 : 10)
        .fontColor(accent).lineHeight(this.small ? 11 : 14).letterSpacing(this.small ? 1.4 : 3)
    }
  }
}

@ComponentV2
export struct Toolbar {
  @Require @Param journal: Journal
  @Param showTitle: boolean = false
  @Param showWordmark: boolean = true
  @Event jump: (year: number) => void = () => {}
  @Local private moreOpen: boolean = false
  private lastMenuCloseMs: number = 0
  @Local private menuPage: string = 'main'

  aboutToDisappear(): void {
    this.journal.setOverlay('moreMenu', false)
  }

  private menuMax(): number {
    const h = this.journal.navHeightVp > 0 ? this.journal.navHeightVp : 760
    return Math.max(300, Math.min(540, h - 130))
  }

  private closeAnd(act: () => void): void {
    this.moreOpen = false
    act()
  }

  @Builder
  menuDivider() {
    Divider().color(line).strokeWidth(0.7).margin({ left: 16, right: 16, top: 4, bottom: 4 })
  }

  @Builder
  menuRow(glyph: Resource, label: string, tag: string, checked: boolean, arrow: boolean, act: () => void) {
    Row({ space: 12 }) {
      Image(glyph).width(20).height(20).objectFit(ImageFit.Contain)
        .colorFilter(iconColor(this.getUIContext(), ink)).accessibilityLevel('no')
      Text(label).fontSize(15).fontColor(ink).fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(1)
      if (checked) {
        Image($r('app.media.action_check')).width(18).height(18).objectFit(ImageFit.Contain)
          .colorFilter(iconColor(this.getUIContext(), accent)).id('check-' + tag).accessibilityLevel('no')
      } else if (arrow) {
        Chevron({ tint: muted }).accessibilityLevel('no')
      }
    }.width('100%').height(46).padding({ left: 16, right: 16 })
    .id(tag).accessibilitySelected(checked).onClick((): void => act())
  }

  @Builder
  yearsPanel() {
    Row({ space: 8 }) {
      Image($r('sys.media.ohos_ic_public_arrow_left')).width(20).height(20)
        .colorFilter(iconColor(this.getUIContext(), ink)).accessibilityLevel('no')
      Text('返回').fontSize(15).fontColor(ink).fontWeight(FontWeight.Medium)
    }.height(46).padding({ left: 16, right: 16 }).id('yearMenuBack')
    .onClick((): void => { this.menuPage = 'main' })
    this.menuDivider()
    this.menuRow($r('sys.media.ohos_ic_public_arrow_up'), '回到顶部', 'menuTop', false, false, (): void => {
      this.closeAnd((): void => this.jump(0))
    })
    ForEach(this.journal.library.sections, (y: YearBlock) => {
      this.menuRow($r('app.media.calendar'), y.year + ' 年   ·   ' + y.count + ' 部', 'menuYear-' + y.year, false, false, (): void => {
        this.closeAnd((): void => this.jump(y.year))
      })
    }, (y: YearBlock): string => String(y.year))
  }

  @Builder
  mainMenu() {
    this.menuRow($r('app.media.grid'), '海报墙', 'layout-wall', !this.journal.tickets, false, (): void => {
      const change = this.journal.tickets
      this.closeAnd((): void => { if (change) { this.journal.toggleLayout() } })
    })
    this.menuRow($r('app.media.ticket'), '票根卡片', 'layout-tickets', this.journal.tickets, false, (): void => {
      const change = !this.journal.tickets
      this.closeAnd((): void => { if (change) { this.journal.toggleLayout() } })
    })
    this.menuDivider()
    this.menuRow($r('app.media.calendar'), '跳转年份', 'jumpYear', false, true, (): void => {
      this.menuPage = 'years'
    })
    if (this.journal.library.items.length > 0) {
      this.menuDivider()
      this.menuRow($r('app.media.action_screen'), '全部放映', 'playAll', false, false, (): void => {
        this.closeAnd((): void => this.journal.play())
      })
      this.menuRow($r('app.media.shuffle'), '随机放映', 'playRandom', false, false, (): void => {
        this.closeAnd((): void => this.journal.play(0, '', true))
      })
      this.menuRow($r('app.media.stats'), '观影统计', 'statsEntry', false, false, (): void => {
        this.closeAnd((): void => this.journal.panel('stats'))
      })
    }
    this.menuDivider()
    Text('主题').fontSize(12).fontColor(muted).fontWeight(FontWeight.Medium).width('100%')
      .padding({ left: 18, right: 18, top: 4, bottom: 6 })
    Row() {
      ReviewSwitch({ labels: themeNames, choice: themeNames.indexOf(this.journal.appearance), tag: 'menuTheme',
        select: (idx: number): void => {
          this.closeAnd((): void => this.journal.changeTheme(themeNames[idx]))
        } })
    }.width('100%').justifyContent(FlexAlign.Center).padding({ bottom: 4 })
    this.menuRow($r('app.media.action_film'), '减少动态效果', 'reduceMotion', this.journal.reduced, false, (): void => {
      this.closeAnd((): void => this.journal.toggleMotion())
    })
    this.menuDivider()
    this.menuRow($r('app.media.action_sort'), '设置', 'menuSettings', false, false, (): void => {
      this.closeAnd((): void => this.journal.panel('settings'))
    })
    this.menuRow($r('sys.media.ohos_ic_public_add'), '新增记录', 'menuAdd', false, false, (): void => {
      this.closeAnd((): void => this.journal.edit())
    })
  }

  @Builder
  moreMenu() {
    Scroll() {
      Column() {
        if (this.menuPage === 'years') {
          this.yearsPanel()
        } else {
          this.mainMenu()
        }
      }.width('100%').padding({ top: 8, bottom: 8 })
    }.width('100%').height(this.menuMax())
    .align(Alignment.Top).scrollBar(BarState.Off)
    .backgroundColor(surface).borderRadius(26).clip(true)
    .border({ width: 0.7, color: line })
  }

  private syncLabel(): string {
    if (!this.journal.keys.sync) { return '设置同步' }
    if (this.journal.syncing) { return '正在同步' }
    if (this.journal.syncError) { return '同步未完成，查看原因' }
    return this.journal.pending ? '本机更改待同步' : '立即同步'
  }

  @Builder
  syncAction() {
    Stack() {
      if (this.journal.syncing) {
        LoadingProgress().width(21).height(21).color(accent)
      } else {
        Image($r('app.media.refresh')).colorFilter(iconColor(this.getUIContext(), ink)).width(21).height(21)
          .draggable(false)
        if (this.journal.syncError) {
          Text('!').fontSize(11).fontWeight(FontWeight.Bold).fontColor(Color.White).textAlign(TextAlign.Center)
            .backgroundColor('#BE3530').width(14).height(14).borderRadius(7).offset({ x: 9, y: -7 })
        } else if (this.journal.pending) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(accent).offset({ x: 9, y: -7 })
        }
      }
    }.width(44).height(44).id('homeSync').accessibilityText(this.syncLabel())
    .onClick((): void => {
      if (!this.journal.keys.sync || this.journal.syncError || this.journal.syncing) { this.journal.panel('sync') }
      else { this.journal.syncNow() }
    })
    .priorityGesture(LongPressGesture({ duration: 500, repeat: false }).onAction((): void => this.journal.panel('sync')))
  }

  build() {
    Row() {
      if (this.journal.library.items.length > 0) {
        Row() {
          Image($r('app.media.stats')).colorFilter(iconColor(this.getUIContext(), ink)).width(44).height(44).padding(10)
            .objectFit(ImageFit.Contain).id('stats').accessibilityText('观影统计').onClick((): void => this.journal.panel('stats'))
        }.backgroundColor(surface).borderRadius(24).border({ color: line, width: 0.8 })
        .shadow({ radius: 10, offsetY: 3, color: '#14000000' })
        .attributeModifier(new TitleMaterial(this.journal.motionReduced))
      }
      Blank()
      if (this.showTitle && this.showWordmark) { Wordmark({ small: true }) }
      Blank()
      Row() {
        if (this.journal.library.items.length > 0) {
          Image($r('app.media.search')).colorFilter(iconColor(this.getUIContext(), ink)).width(44).height(44)
            .padding(10).objectFit(ImageFit.Contain).id('search').accessibilityText('搜索与筛选')
            .onClick((): void => this.journal.panel('search'))
        }
        this.syncAction()
        Image($r('app.media.more')).colorFilter(iconColor(this.getUIContext(), ink)).width(44).height(44).padding(10).objectFit(ImageFit.Contain)
          .id('more').accessibilityText('更多')
          .onClick((): void => {
            // 点击菜单外锚点会先触发 autoCancel 关闭，再派发锚点 onClick：短时间内的本次关闭不重新打开。
            if (!this.moreOpen && Date.now() - this.lastMenuCloseMs < 220) { return }
            this.moreOpen = !this.moreOpen
          })
          .bindPopup(this.moreOpen, {
            builder: (): void => this.moreMenu(),
            placement: Placement.BottomRight,
            popupColor: Color.Transparent,
            backgroundBlurStyle: BlurStyle.NONE,
            enableArrow: false,
            autoCancel: true,
            targetSpace: 8,
            width: 276,
            radius: 26,
            shadow: { radius: 20, offsetY: 6, color: '#26000000' },
            onStateChange: (e: PopupVisibleChange): void => {
              this.moreOpen = e.isVisible
              if (e.isVisible) { this.menuPage = 'main' } else { this.lastMenuCloseMs = Date.now() }
              this.journal.setOverlay('moreMenu', e.isVisible)
            }
          })
      }.backgroundColor(surface).borderRadius(24).border({ color: line, width: 0.8 })
      .shadow({ radius: 10, offsetY: 3, color: '#14000000' })
      .attributeModifier(new TitleMaterial(this.journal.motionReduced))
    }.padding({ left: 14, right: 14 }).height(60).width('100%')
  }
}

@ComponentV2
export struct EmptyLibrary {
  @Require @Param journal: Journal

  build() {
    Column() {
      Image($r('app.media.film')).width(56).height(56).colorFilter(iconColor(this.getUIContext(), muted))
      Text('还没有观影记录').fontColor(ink).fontWeight(FontWeight.Bold).fontSize(22).margin({ top: 19 })
      Text('记下第一场电影，或设置同步，取回其他设备上的记录')
        .fontSize(15).fontColor(muted).margin({ top: 8 }).textAlign(TextAlign.Center).constraintSize({ maxWidth: 285 })
      Button('新增记录').backgroundColor(accent).fontColor(onAccent).fontSize(16)
        .margin({ top: 24 }).id('emptyAdd').onClick((): void => this.journal.edit())
      Button(this.journal.keys.sync ? '同步设置' : '设置同步').backgroundColor(Color.Transparent)
        .fontColor(accent).fontSize(16).margin({ top: 6 }).id('emptySync')
        .onClick((): void => this.journal.panel('sync'))
    }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 20, bottom: 60 })
  }
}

@ComponentV2
struct Total {
  @Require @Param total: number
  @Require @Param unit: string

  build() {
    Column({ space: 2 }) {
      Text(this.total.toString()).fontFamily(serif).maxLines(1).maxFontSize(30).minFontSize(19).fontColor(ink)
      Row({ space: 4 }) {
        Text(this.unit).fontSize(11).fontColor(muted)
        Image($r('app.media.chevron')).colorFilter(iconColor(this.getUIContext(), accent)).width(8).height(9)
      }
    }.alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct Masthead {
  @Require @Param journal: Journal
  @Param wide: boolean = false

  @Builder
  totals() {
    Row({ space: 10 }) {
      Total({ total: this.journal.library.items.length, unit: '部电影' }).layoutWeight(1)
        .id('titles').accessibilityGroup(true).accessibilityText(this.journal.library.items.length + '部电影，片名纠错').onClick((): void => this.journal.panel('titles'))
      Total({ total: this.journal.library.cinemaCount, unit: '家影院' }).layoutWeight(1)
        .id('cinemas').accessibilityGroup(true).accessibilityText(this.journal.library.cinemaCount + '家影院，影院总览').onClick((): void => this.journal.panel('cinemas'))
      Total({ total: this.journal.library.regionCount, unit: '座城市' }).layoutWeight(1)
        .id('cities').accessibilityGroup(true).accessibilityText(this.journal.library.regionCount + '座城市，观影地图').onClick((): void => this.journal.panel('footprints'))
    }.width(this.wide ? 300 : '100%').id('counts')
  }

  build() {
    if (this.wide) {
      Row() {
        Wordmark()
        Blank()
        this.totals()
      }.padding({ left: 24, right: 24, top: 18, bottom: 22 }).width('100%')
    } else {
      Column({ space: 16 }) {
        Wordmark()
        this.totals()
      }.alignItems(HorizontalAlign.Start).width('100%')
      .padding({ left: 20, right: 20, top: 7, bottom: 18 })
    }
  }
}

@ComponentV2
export struct YearHeading {
  @Require @Param journal: Journal
  @Require @Param section: YearBlock
  @Require @Param marks: MonthMark[]
  @Event jump: (index: number) => void = () => {}
  @Param wide: boolean = false

  private months(): MenuElement[] {
    return this.marks.filter((m: MonthMark): boolean => m.year === this.section.year)
      .map((m: MonthMark): MenuElement => {
        return { value: m.year + ' 年 ' + m.month + ' 月', action: (): void => this.jump(m.row) }
      })
  }

  build() {
    Column() {
      Row() {
        Row() {
          Text(this.section.year.toString()).fontFamily(serif).fontSize(46).maxFontScale(this.wide ? 1.45 : 1.1)
            .fontWeight(FontWeight.Normal).fontColor(ink)
          Text('▾').fontSize(15).fontColor(muted).width(16).textAlign(TextAlign.Center)
        }.id('months-' + this.section.year).accessibilityGroup(true)
        .accessibilityText(this.section.year + '年，跳转月份').bindMenu(this.months())
        Stack() {
          Row({ space: 5 }) {
            Image($r('app.media.play')).fillColor(accent).width(12).height(12)
            Text('放映').fontSize(11).fontWeight(FontWeight.Medium).fontColor(accent)
          }.padding({ left: 8, right: 10, top: 4, bottom: 4 }).borderRadius(22)
          .border({ width: 1, color: 0x73000000 + (themeColor(this.getUIContext(), accent) & 0xFFFFFF) })
        }.padding({ left: 4, right: 8, top: 15, bottom: 5 })
        .id('play-' + this.section.year).accessibilityGroup(true).accessibilityText('放映 ' + this.section.year + ' 年')
        .onClick((): void => this.journal.play(this.section.year))
        Column({ space: 5 }) {
          Text(this.section.count + ' 部').fontSize(13).fontColor(ink).fontWeight(FontWeight.Medium)
          Text(this.section.spendLabel).fontFamily(mono).maxLines(1).maxFontSize(11).minFontSize(8).fontColor(muted)
        }.alignItems(HorizontalAlign.End).layoutWeight(1)
      }.width('100%').margin({ bottom: 10 })
      Divider().color(line)
    }.padding({ top: 30, bottom: 16, left: this.wide ? 24 : 20, right: this.wide ? 24 : 20 })
    .id('year-' + this.section.year)
  }
}

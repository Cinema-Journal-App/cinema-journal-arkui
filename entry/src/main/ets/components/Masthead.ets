import { SymbolGlyphModifier, uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { Journal, themeNames } from '../model/Journal'
import { MonthMark, TileLayout } from '../model/HomeFeed'
import { YearBlock } from '../model/Library'
import { iconColor, themeColor, accent, ink, line, mono, muted, onAccent, paperTint, serif, TitleMaterial } from './Design'

@ComponentV2
export struct Wordmark {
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
export struct HomeShade {
  @Require @Param journal: Journal

  build() {
    Row().height(this.journal.insets.top + 68).width('100%')
      .linearGradient({ angle: 180, colors: [
        [paperTint(this.getUIContext(), 'FF'), 0], [paperTint(this.getUIContext(), 'F2'), .4],
        [paperTint(this.getUIContext(), this.journal.tickets ? 'ED' : 'CA'), .70],
        [paperTint(this.getUIContext(), '00'), 1]
      ] }).hitTestBehavior(HitTestMode.None)
  }
}

export type HomeSlot = 'stats' | 'search' | 'sync' | 'more'

@ComponentV2
export struct HomeGlyph {
  @Require @Param journal: Journal
  @Require @Param slot: HomeSlot

  build() {
    Stack() {
      if (this.slot === 'stats' || this.slot === 'search') {
        SymbolGlyph(this.slot === 'stats' ? $r('sys.symbol.histogram') : $r('sys.symbol.magnifyingglass'))
          .fontSize(22).fontColor([ink])
      } else if (this.slot === 'more') {
        Text('⋯').fontSize(24).fontWeight(FontWeight.Bold).maxFontScale(1).maxLines(1).fontColor(ink)
      } else if (this.journal.syncing) {
        LoadingProgress().width(21).height(21).color(accent)
      } else {
        SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(20).fontColor([ink])
          .accessibilityLevel('no')
        if (this.journal.syncError) {
          Text('!').fontSize(11).fontWeight(FontWeight.Bold).fontColor(Color.White).textAlign(TextAlign.Center)
            .backgroundColor('#BE3530').width(14).height(14).borderRadius(7).offset({ x: 9, y: -7 })
        } else if (this.journal.pending) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(accent).offset({ x: 9, y: -7 })
        }
      }
    }.width(44).height(44).accessibilityLevel('no-hide-descendants')
  }
}

@ComponentV2
export struct Toolbar {
  @Require @Param journal: Journal
  @Require @Param grid: TileLayout
  @Event jump: (year: number) => void = () => {}

  aboutToDisappear(): void {
    this.journal.setOverlay('moreMenu', false)
  }

  @Computed
  get columnOptions(): number[] {
    const counts = this.grid.wide ? [0, 3, 4, 5, 6, 7, 8] : [0, 2, 3, 4]
    return counts.filter((n: number): boolean => n <= this.grid.limit || n === this.grid.preferred)
  }

  private columnLabel(n: number): string {
    if (!n) { return '自动 · ' + this.grid.automatic + ' 列' }
    return n + ' 列' + (n > this.grid.limit ? ' · 当前 ' + this.grid.limit + ' 列' : '')
  }

  @Builder
  columnsPanel() {
    Menu() {
      ForEach(this.columnOptions, (n: number) => {
        MenuItem({ content: this.columnLabel(n) }).id('posterColumns-' + n)
          .selected(this.grid.preferred === n).selectIcon(true)
          .onChange((): void => {
            if (n !== this.grid.preferred) { this.journal.changePosterColumns(this.grid.wide, n) }
          })
      }, (n: number): string => n.toString())
    }
  }

  @Builder
  yearsPanel() {
    Menu() {
      MenuItem({ content: '回到顶部', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_up')) })
        .id('menuTop').onChange((): void => this.jump(0))
      ForEach(this.journal.library.sections, (y: YearBlock) => {
        MenuItem({ content: y.year + ' 年', labelInfo: y.count + ' 部' })
          .id('menuYear-' + y.year).onChange((): void => this.jump(y.year))
      }, (y: YearBlock): string => String(y.year))
    }
  }

  @Builder
  themePanel() {
    Menu() {
      ForEach(themeNames, (name: string, index: number) => {
        MenuItem({ content: name }).id('menuTheme-' + index)
          .selected(this.journal.appearance === name).selectIcon(true)
          .onChange((): void => {
            if (name !== this.journal.appearance) { this.journal.changeTheme(name) }
          })
      }, (name: string): string => name)
    }
  }

  @Builder
  moreMenu() {
    Menu() {
      MenuItemGroup() {
        MenuItem({ content: '海报墙', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_grid_2x2')),
          symbolEndIcon: this.journal.tickets ? undefined : new SymbolGlyphModifier($r('sys.symbol.checkmark')) })
          .id('layout-wall').selected(!this.journal.tickets)
          .onChange((): void => { if (this.journal.tickets) { this.journal.toggleLayout() } })
        MenuItem({ content: '票根卡片', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.rectangle_grid_1x2')),
          symbolEndIcon: this.journal.tickets ? new SymbolGlyphModifier($r('sys.symbol.checkmark')) : undefined })
          .id('layout-tickets').selected(this.journal.tickets)
          .onChange((): void => { if (!this.journal.tickets) { this.journal.toggleLayout() } })
        if (!this.journal.tickets && this.journal.library.items.length > 0) {
          MenuItem({ content: this.grid.wide ? '宽屏海报列数' : '窄屏海报列数',
            symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.rectangle_split_3x1')),
            labelInfo: this.grid.preferred ? this.grid.columns + ' 列' : '自动', builder: this.columnsPanel })
            .id('posterColumns')
        }
        MenuItem({ content: '跳转年份', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.calendar')),
          builder: this.yearsPanel }).id('jumpYear')
      }
      if (this.journal.library.items.length > 0) {
        MenuItemGroup() {
          MenuItem({ content: '全部放映', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.play_square')) })
            .id('playAll').onChange((): void => this.journal.play())
          MenuItem({ content: '随机放映', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.shuffle')) })
            .id('playRandom').onChange((): void => this.journal.play(0, '', true))
          MenuItem({ content: '观影统计', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.histogram')) })
            .id('statsEntry').onChange((): void => this.journal.panel('stats'))
        }
      }
      MenuItemGroup() {
        MenuItem({ content: '主题', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.circle_lefthalf_inset_filled')),
          labelInfo: this.journal.appearance, builder: this.themePanel }).id('menuTheme')
        MenuItem({ content: '设置', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.gearshape')) })
          .id('menuSettings').onChange((): void => this.journal.panel('settings'))
        MenuItem({ content: '新增记录', symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.plus')) })
          .id('menuAdd').onChange((): void => this.journal.edit())
      }
    }.width(252).subMenuExpandingMode(SubMenuExpandingMode.STACK_EXPAND)
  }

  private menuOptions(): MenuOptions {
    const options: MenuOptions = {
      placement: Placement.BottomRight,
      onWillAppear: (): void => this.journal.setOverlay('moreMenu', true),
      onDidDisappear: (): void => this.journal.setOverlay('moreMenu', false)
    }
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (uiMaterial.isImmersiveMaterialSupported()) {
        options.systemMaterial = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THICK, lightEffect: this.journal.motionReduced ? null : {}
        })
      }
    }
    return options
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
      HomeGlyph({ journal: this.journal, slot: 'sync' })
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
          HomeGlyph({ journal: this.journal, slot: 'stats' })
        }.width(44).height(44).justifyContent(FlexAlign.Center).borderRadius(22)
        .attributeModifier(new TitleMaterial(this.journal.motionReduced))
        .id('stats').accessibilityText('观影统计').onClick((): void => this.journal.panel('stats'))
      }
      Blank()
      if (this.journal.homeTitleVisible) { Wordmark({ small: true }) }
      Blank()
      Row() {
        if (this.journal.library.items.length > 0) {
          Stack() {
            HomeGlyph({ journal: this.journal, slot: 'search' })
          }.width(44).height(44).id('search').accessibilityText('搜索与筛选')
            .onClick((): void => this.journal.panel('search'))
        }
        this.syncAction()
        Button({ type: ButtonType.Circle }) {
          HomeGlyph({ journal: this.journal, slot: 'more' })
        }.width(44).height(44).backgroundColor(Color.Transparent)
          .id('more').accessibilityText('更多').bindMenu(this.moreMenu, this.menuOptions())
      }.borderRadius(22).attributeModifier(new TitleMaterial(this.journal.motionReduced))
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

import { Journal } from '../model/Journal'
import { CinemaPoint, Coordinate, Footprint, fromMap, Venue, VenueDesk } from '../model/Venues'
import { accent, Chevron, iconColor, ink, line, muted, onAccent, paper, paperTint, serif, surface } from './Design'
import { MapCanvas, MapPin } from './MapCanvas'
import { QueryField, ToolHeader } from './DiscoveryParts'
import { SettingField } from './PanelParts'
import { VenueMark } from './VenueMark'

@ComponentV2
export struct Footprints {
  @Require @Param journal: Journal
  @Require @Param desk: VenueDesk
  @Require @Param byKey: Map<string, Venue>
  @Require @Param cityName: string
  @Require @Param fitRequest: number
  @Require @Param full: boolean
  @Event setFull: (value: boolean) => void = () => {}
  @Event enter: (city: string) => void = () => {}
  @Event registerStep: (fn?: () => boolean) => void = () => {}
  @Local private selected: string = ''
  @Local private panel: number = 1
  @Local private reset: number = 0
  @Local private center?: Coordinate
  @Local private found: Map<string, CinemaPoint> = new Map<string, CinemaPoint>()
  @Local private hints: Map<string, string> = new Map<string, string>()
  private scroller: Scroller = new Scroller()
  private request: number = 0

  @Computed
  get city(): Footprint | undefined {
    return this.desk.cities.find((c: Footprint): boolean => c.name === this.cityName)
  }

  @Computed
  get rows(): Venue[] {
    return (this.city?.keys ?? []).filter((k: string): boolean => this.byKey.has(k)).map((k: string): Venue => this.byKey.get(k)!)
  }

  private anchor(c: Footprint): Coordinate | undefined {
    if (c.center) { return c.center }
    for (const key of c.keys) {
      const venue = this.byKey.get(key)
      if (venue?.correction) { return venue.correction }
    }
    return undefined
  }

  private point(v: Venue): CinemaPoint | undefined {
    return v.correction ?? this.found.get(v.key)
  }

  @Computed
  get pins(): MapPin[] {
    const marks: MapPin[] = []
    if (this.city) {
      for (const v of this.rows) {
        const pos = this.point(v)
        if (pos) { marks.push({ key: v.key, label: v.chain || v.name, count: v.ids.length, point: pos }) }
      }
    } else {
      for (const c of this.desk.cities) {
        const pos = this.anchor(c)
        if (pos) { marks.push({ key: c.name, label: c.name, count: c.visits, point: pos }) }
      }
    }
    return marks
  }

  @Computed
  get target(): Coordinate | undefined {
    if (!this.city) { return undefined }
    return this.pins.find((p: MapPin): boolean => p.key === this.selected)?.point ??
      this.anchor(this.city) ?? this.center ?? this.pins[0]?.point
  }

  @Computed
  get total(): number {
    return this.city?.visits ?? this.desk.cities.reduce((sum: number, c: Footprint): number => sum + c.visits, 0)
  }

  @Computed
  get panelHeight(): Length {
    if (this.panel === 0) { return this.journal.insets.bottom + 68 }
    const controls = this.target ? 110 : 80
    return this.panel === 1 ? '46%' : 'calc(100% - ' + (this.journal.insets.top + controls) + 'vp)'
  }

  private panelStep = (): boolean => {
    if (this.panel !== 2) { return false }
    this.panel = 1
    return true
  }

  aboutToAppear(): void {
    this.registerStep(this.panelStep)
    if (this.city) { this.resolve() }
  }

  aboutToDisappear(): void {
    this.registerStep(undefined)
    this.request++
  }

  @Monitor('fitRequest')
  fitAll(): void {
    this.selected = ''
    this.reset++
  }

  @Monitor('cityName')
  changedCity(): void {
    this.selected = ''
    this.setFull(false)
    this.panel = 1
    this.center = undefined
    this.scroller.scrollEdge(Edge.Top)
    this.resolve()
  }

  @Monitor('journal.locator.service', 'journal.locator.huaweiDenied')
  providerChanged(): void {
    this.found.clear()
    this.hints.clear()
    this.resolve()
  }

  @Monitor('desk')
  async resolve(): Promise<void> {
    const seq = ++this.request
    const c = this.city
    if (!c) { return }
    // 进入城市时读一次缓存。后续匹配只新增标记，已选影院的坐标对象保持不变。
    for (const v of this.rows) {
      if (this.point(v)) { continue }
      const saved = this.journal.locator.cached(v.key)
      if (saved) { this.found.set(v.key, saved) }
    }
    if (!this.journal.locator.canSearch) { return }
    if (!this.anchor(c)) {
      try {
        const choices = await this.journal.locator.query(c.name, undefined, true)
        if (seq !== this.request) { return }
        const hits = choices.filter((p: CinemaPoint): boolean => p.name.replace(/市$/, '') === c.name.replace(/市$/, ''))
        if (hits.length === 1) { this.center = hits[0] }
      } catch {}
    }
    for (const v of this.rows) {
      if (seq !== this.request || !this.journal.locator.canSearch) { return }
      if (this.point(v)) { continue }
      this.hints.set(v.key, '正在查找…')
      try {
        const hit = await this.journal.locator.resolve(v, c.center ?? this.center ?? null)
        if (seq !== this.request) { return }
        if (hit) { this.found.set(v.key, hit) }
        else { this.hints.set(v.key, '需要确认位置') }
      } catch {
        if (seq === this.request) { this.hints.set(v.key, '地点服务暂不可用') }
      }
    }
  }

  private select(key: string): void {
    this.selected = key
    this.reset++
    this.setFull(false)
    this.panel = 1
    const index = this.rows.findIndex((v: Venue): boolean => v.key === key)
    if (index >= 0 && this.panel > 0) { this.scroller.scrollToIndex(index, true, ScrollAlign.START) }
  }

  private hint(v: Venue): string {
    if (v.correction) { return '已校正' }
    if (this.point(v)) { return '自动匹配' }
    if (this.journal.locator.huaweiDenied) { return '切换地图可查找影院' }
    if (this.journal.locator.service === 'offline') { return '可手动标记位置' }
    return this.hints.get(v.key) ?? '等待定位'
  }

  @Builder
  handle() {
    Column({ space: 6 }) {
      Row().width(40).height(5).borderRadius(3).backgroundColor(muted).opacity(.4)
      Row() {
        Text(this.city ? this.rows.length + ' 家影院' : this.desk.cities.length + ' 座城市')
          .fontColor(ink).fontWeight(FontWeight.Bold).fontSize(19).layoutWeight(1)
        if (this.city && this.journal.locator.canSearch && this.pins.length < this.rows.length) {
          Button('重试定位').fontColor(accent).fontSize(14).backgroundColor(Color.Transparent).id('retryPlaces')
            .onClick((): void => { this.resolve() })
        }
        Text(this.total + ' 场').fontColor(ink).fontSize(15)
      }.layoutWeight(1).width('100%')
    }.width('100%').height(68).padding({ top: 9, left: 20, right: 20 }).id('mapPanel')
      .onClick((): void => { this.panel = (this.panel + 1) % 3 })
      .gesture(PanGesture({ direction: PanDirection.Vertical, distance: 12 }).onActionEnd((e: GestureEvent): void => {
        this.panel = Math.max(0, Math.min(2, this.panel + (e.offsetY > 0 ? -1 : 1)))
      }))
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      MapCanvas({ points: this.pins, center: this.target, selected: this.selected, reset: this.reset,
        locator: this.journal.locator, localMap: !!this.city, cityLabel: this.city?.center ? this.cityName : '',
        insets: this.journal.insets, bottomInset: this.full ? this.journal.insets.bottom : 0,
        pick: (pin: MapPin): void => {
          if (this.city) { this.select(pin.key) } else { this.enter(pin.key) }
        } }).height(this.full ? '100%' : (this.panel === 0 ? 'calc(100% - ' + this.panelHeight + 'vp)' : '54%')).width('100%')
      Row().height(this.journal.insets.top + 28).width('100%').hitTestBehavior(HitTestMode.None)
        .linearGradient({ angle: 180, colors: [
          [paperTint(this.getUIContext(), 'ED'), 0], [paperTint(this.getUIContext(), '00'), 1]
        ] })
      Column() {
        this.handle()
        if (this.panel > 0) {
          List({ scroller: this.scroller }) {
            if (this.city) {
              Repeat<Venue>(this.rows).each((v: RepeatItem<Venue>) => {
                ListItem() {
                  Row({ space: 10 }) {
                    VenueMark({ venue: v.item })
                    Column({ space: 5 }) {
                      Text(v.item.name).fontColor(ink).fontWeight(FontWeight.Bold).fontSize(15)
                      Text(v.item.ids.length + ' 场 · ' + this.hint(v.item)).fontSize(12).fontColor(this.selected === v.item.key ? accent : muted)
                      if (this.selected === v.item.key && this.point(v.item)) {
                        Text(this.point(v.item)?.address || this.point(v.item)?.name || '').fontSize(12).fontColor(muted)
                      }
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                    Button('详情 ›').backgroundColor(Color.Transparent).fontColor(accent).fontSize(14).id('visit-' + v.item.ids[0])
                      .onClick((): void => this.journal.cinema(v.item.key))
                  }.width('100%').padding(10).borderRadius(14).backgroundColor(this.selected === v.item.key ? '#20B45309' : Color.Transparent)
                    .id('mapVenue-' + v.item.ids[0]).onClick((): void => this.select(v.item.key))
                }
              })
            } else {
              if (!this.desk.cities.length) {
                ListItem() { Text('为影院填上所在城市，就能在地图上看到足迹。').fontSize(15).fontColor(muted) }
              }
              Repeat<Footprint>(this.desk.cities).each((c: RepeatItem<Footprint>) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Image($r('app.media.action_pin')).colorFilter(iconColor(this.getUIContext(), paper))
                      .width(23).height(23).padding(4).borderRadius(12).backgroundColor(accent)
                    Column({ space: 3 }) {
                      Text(c.item.name).fontWeight(FontWeight.Bold).fontSize(16).fontColor(ink)
                      Text(c.item.keys.length + ' 家影院' + (this.anchor(c.item) ? '' : ' · 待定位')).fontSize(12).fontColor(muted)
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                    Text(c.item.visits.toString()).fontColor(ink).fontFamily(serif).fontSize(25)
                    Text('场').fontColor(muted).fontSize(13)
                    Chevron().opacity(0.65)
                  }.width('100%').padding({ top: 12, bottom: 12 }).id('map-' + c.item.name).onClick((): void => this.enter(c.item.name))
                }
              })
              if (this.desk.unassigned) {
                ListItem() { Text('另有 ' + this.desk.unassigned + ' 家影院没填城市').fontSize(14).fontColor(muted).padding(16) }
              }
            }
          }.layoutWeight(1).width('100%').padding({ left: 18, right: 18 }).contentEndOffset(this.journal.insets.bottom + 12).id('mapList').divider({ strokeWidth: 1, color: line })
        }
      }.width('100%').height(this.panelHeight)
        .padding({ left: this.journal.insets.left, right: this.journal.insets.right,
          bottom: this.panel === 0 ? this.journal.insets.bottom : 0 })
        .backgroundColor(paper).borderRadius({ topLeft: 24, topRight: 24 })
        .position({ bottom: 0, left: 0 }).shadow({ radius: 10, color: '#20000000' })
        .visibility(this.full ? Visibility.Hidden : Visibility.Visible)
    }.width('100%').height('100%').backgroundColor(paper)
  }
}

@ComponentV2
export struct LocationPage {
  @Require @Param journal: Journal
  @Require @Param venue: Venue
  @Require @Param desk: VenueDesk
  @Local private lat: string = ''
  @Local private lon: string = ''
  @Local private address: string = ''
  @Local private name: string = ''
  @Local private gcj: boolean = false
  @Local private focus?: Coordinate
  @Local private query: string = ''
  @Local private choices: CinemaPoint[] = []
  @Local private hint: string = ''
  private scroller: Scroller = new Scroller()
  private request: number = 0

  @Computed
  get city(): Coordinate | undefined {
    return this.desk.cities.find((c: Footprint): boolean => c.name === this.venue.region)?.center ?? undefined
  }

  @Computed
  get original(): Coordinate | undefined {
    const y = Number(this.lat)
    const x = Number(this.lon)
    if (!this.lat.trim() || !this.lon.trim() || !Number.isFinite(y) || !Number.isFinite(x) ||
      Math.abs(y) > 90 || Math.abs(x) > 180) { return undefined }
    return { latitude: y, longitude: x }
  }

  @Computed
  get adjusted(): Coordinate | undefined { return this.original ? fromMap(this.original) : undefined }

  @Computed
  get point(): CinemaPoint | undefined {
    const p = this.gcj ? this.adjusted : this.original
    if (!p) { return undefined }
    return { name: this.name || this.venue.name, address: this.address.trim(), latitude: p.latitude, longitude: p.longitude }
  }

  @Computed
  get pins(): MapPin[] {
    const markers: MapPin[] = []
    if (this.point) { markers.push({ key: this.venue.key, label: '', count: 0, point: this.point }) }
    return markers
  }

  @Computed
  get changed(): boolean {
    const p = this.point
    const old = this.venue.correction
    return !!p && (!old || p.name !== old.name || p.address !== old.address ||
      p.latitude !== old.latitude || p.longitude !== old.longitude)
  }

  aboutToAppear(): void {
    this.query = this.venue.region + ' ' + this.venue.name
    const saved = this.venue.correction ?? this.journal.locator.cached(this.venue.key)
    if (saved) { this.choose(saved, saved.name, saved.address, false) }
    else { this.search() }
  }

  aboutToDisappear(): void { this.request++ }

  private setPoint(p: Coordinate, name: string, address: string): void {
    this.lat = p.latitude.toString()
    this.lon = p.longitude.toString()
    this.name = name
    this.address = address
    this.gcj = false
  }

  private choose(p: Coordinate, name: string, address: string, scroll: boolean = true): void {
    this.setPoint(p, name, address)
    this.focus = p
    if (scroll) {
      this.getUIContext().getFocusController().clearFocus()
      this.scroller.scrollEdge(Edge.Top)
    }
  }

  // 在图上微调时只移动标记，保留用户的缩放级别和所看的街区。
  private dropPin(p: Coordinate): void {
    this.setPoint({ latitude: Number(p.latitude.toFixed(7)), longitude: Number(p.longitude.toFixed(7)) },
      this.venue.name, '')
    this.getUIContext().getFocusController().clearFocus()
  }

  @Monitor('journal.locator.service', 'journal.locator.huaweiDenied')
  private async search(): Promise<void> {
    const seq = ++this.request
    this.choices = []
    if (!this.journal.locator.canSearch) {
      this.hint = ''
      return
    }
    this.hint = '查找中…'
    try {
      const points = await this.journal.locator.query(this.query, this.city)
      if (seq !== this.request) { return }
      this.choices = points
      this.hint = points.length ? '选择地址' : '没有找到地址，可修改关键词或手动落点。'
    } catch {
      if (seq === this.request) { this.hint = '地点服务暂不可用，可重试或手动落点。' }
    }
  }

  private reset(): void {
    this.getUIContext().showAlertDialog({
      title: '恢复自动匹配？', message: '将清除这家影院的手动校正，并同步到其他设备。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '确认恢复', action: (): void => { this.journal.correctLocation(this.venue, null) } }
    })
  }

  @Builder
  coordinates() {
    Column({ space: 9 }) {
      Text('点按地图落点，或输入 WGS‑84 坐标。').fontSize(12).fontColor(muted)
      Row({ space: 9 }) {
        // 地图落点会回填输入框，只在用户编辑坐标时移动相机。
        SettingField({ caption: '纬度', currentText: this.lat, keyName: 'latitude',
          update: (s: string): void => {
            if (s !== this.lat) { this.lat = s; this.focus = this.point }
          } }).layoutWeight(1).backgroundColor(surface).borderRadius(12)
        SettingField({ caption: '经度', currentText: this.lon, keyName: 'longitude',
          update: (s: string): void => {
            if (s !== this.lon) { this.lon = s; this.focus = this.point }
          } }).layoutWeight(1).backgroundColor(surface).borderRadius(12)
      }.width('100%')
      if (this.original && this.adjusted && this.original.longitude !== this.adjusted.longitude) {
        Row({ space: 9 }) {
          Text(this.gcj ? '◉' : '○').fontSize(22).fontColor(accent)
          Text('坐标来自大陆地图（GCJ-02）').fontSize(14).fontColor(ink)
        }.height(40).width('100%').id('gcj').onClick((): void => { this.gcj = !this.gcj; this.focus = this.point })
        if (this.gcj && this.point) {
          Text('将保存至 ' + this.point.latitude.toFixed(7) + ', ' + this.point.longitude.toFixed(7)).fontColor(accent).fontSize(12)
        }
      }
      SettingField({ caption: '地址（可选）', currentText: this.address, keyName: 'venueAddress',
        update: (s: string): void => { this.address = s } }).backgroundColor(surface).borderRadius(12)
    }.alignItems(HorizontalAlign.Start).padding({ left: 18, right: 18, top: 10, bottom: 10 }).width('100%')
  }

  build() {
    Column() {
      ToolHeader({ journal: this.journal, caption: '校正影院位置' })
      Scroll(this.scroller) {
        Column() {
          Text(this.venue.name).fontColor(ink).fontSize(19).fontWeight(FontWeight.Bold)
            .width('100%').padding({ left: 18, right: 18, bottom: 10 })
          MapCanvas({ points: this.pins, center: this.focus ?? this.city, selected: this.point ? this.venue.key : '',
            locator: this.journal.locator, localMap: true,
            locate: (p: Coordinate): void => this.dropPin(p) }).width('100%').height(248)
          this.coordinates()
          if (this.journal.locator.service === 'osm') {
            Text('Photon 地点搜索 · © OpenStreetMap contributors').fontSize(12).fontColor(muted)
              .width('100%').padding({ left: 18, right: 18, bottom: 8 })
          }
          if (this.journal.locator.canSearch) {
            QueryField({ currentText: this.query, prompt: '搜索影院或街道', keyName: 'placeQuery', submitButton: true,
              update: (s: string): void => { this.query = s }, submit: (): void => { this.search() } })
          } else {
            Text('轮廓图仅供参考。在地图右上角切换到街道图后，可搜索影院或街道。')
              .fontColor(muted).fontSize(14).width('100%').padding({ left: 18, right: 18, bottom: 10 })
          }
          if (this.hint) {
            Text(this.hint).fontColor(muted).fontSize(14).width('100%').padding({ left: 18, right: 18, top: 10, bottom: 10 })
          }
          Repeat<CinemaPoint>(this.choices).each((p: RepeatItem<CinemaPoint>) => {
            Column({ space: 4 }) {
              Text(p.item.name).fontColor(ink).fontWeight(FontWeight.Bold).fontSize(16)
              Text(p.item.address).fontColor(muted).fontSize(13)
            }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 10 }).alignItems(HorizontalAlign.Start)
              .id('pickPlace-' + p.index).onClick((): void => this.choose(p.item, p.item.name, p.item.address))
          }).key((p: CinemaPoint, index: number): string => p.name + p.latitude + ',' + p.longitude + '-' + index)
        }.width('100%')
      }.layoutWeight(1).align(Alignment.Top).width('100%').id('locationForm')
      Row({ space: 10 }) {
        if (this.venue.correction) {
          Button('恢复自动').fontColor(accent).backgroundColor(Color.Transparent).id('resetPlace').onClick((): void => this.reset())
        }
        Button('保存位置').height(46).layoutWeight(1).fontSize(16).backgroundColor(accent).fontColor(onAccent)
          .enabled(!this.journal.busy && this.changed).id('savePlace').onClick((): void => {
            if (this.point) { this.journal.correctLocation(this.venue, this.point) }
          })
      }.width('100%').padding({ left: 14, right: 14, top: 14, bottom: this.journal.insets.bottom + 14 })
    }.width('100%').height('100%')
  }
}

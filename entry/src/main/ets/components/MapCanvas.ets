import { util } from '@kit.ArkTS'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { WindowInsets } from '../model/WindowLayout'
import { map, mapCommon, MapComponent } from '@kit.MapKit'
import { Coordinate, fromMap, mapPosition } from '../model/Venues'
import { MapService, PlaceSearch } from '../model/PlaceSearch'
import { MapViewport, OpenStreetMap } from './OpenStreetMap'
import { accent, amber, FloatingMaterial, ink, isDark, muted, surface } from './Design'

export const mapTitleHeight: number = 60

export interface MapPin {
  key: string
  label: string
  count: number
  point: Coordinate
}

interface Pixel {
  x: number
  y: number
}

@ObservedV2
class PlacedPin {
  @Trace pin: MapPin
  @Trace x: number
  @Trace y: number

  constructor(pin: MapPin, x: number, y: number) {
    this.pin = pin
    this.x = x
    this.y = y
  }
}

interface Earth {
  land: string
  lakes: string
  rivers: string
}

const world: number = 65536
const margin: number = 112

function project(p: Coordinate): Pixel {
  const radians = Math.min(85.051128, Math.max(-85.051128, p.latitude)) * Math.PI / 180
  return { x: (p.longitude + 180) / 360 * world, y: (1 - Math.asinh(Math.tan(radians)) / Math.PI) * world / 2 }
}

function geographic(x: number, y: number): Coordinate {
  return { longitude: x / world * 360 - 180, latitude: Math.atan(Math.sinh(Math.PI * (1 - 2 * y / world))) * 180 / Math.PI }
}

class Outlines {
  land: Path2D
  lakes: Path2D
  rivers: Path2D
  constructor(earth: Earth) {
    this.land = new Path2D(earth.land)
    this.lakes = new Path2D(earth.lakes)
    this.rivers = new Path2D(earth.rivers)
  }
}

let basemap: Outlines | undefined

@ComponentV2
struct PaperMap {
  @Param streets: boolean = false
  @Param cityLabel: string = ''
  @Event failed: () => void = () => {}
  @Param topInset: number = 0
  @Param leftInset: number = 0
  @Param rightInset: number = 0
  @Param bottomInset: number = 0
  @Require @Param points: MapPin[]
  @Param center: Coordinate | undefined = undefined
  @Param selected: string = ''
  @Param reset: number = 0
  @Event pick: (pin: MapPin) => void = () => {}
  @Event locate: (point: Coordinate) => void = () => {}
  @Local private visible: PlacedPin[] = []
  @Local private viewport?: MapViewport
  @Local private shiftX: number = 0
  @Local private shiftY: number = 0
  @Local private mapScale: number = 1
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private land?: Path2D
  private lakes?: Path2D
  private rivers?: Path2D
  private ready: boolean = false
  private span: number = 0
  private tall: number = 0
  private x: number = 0
  private y: number = 0
  private zoom: number = 1
  private oldX: number = 0
  private oldY: number = 0
  private oldZoom: number = 1
  private pinchX: number = 0
  private pinchY: number = 0
  private drawnX: number = 0
  private drawnY: number = 0
  private drawnZoom: number = 1

  aboutToAppear(): void {
    if (!this.streets) { this.loadOutlines() }
  }

  private async loadOutlines(): Promise<void> {
    if (!basemap) {
      try {
        const bytes = await this.getUIContext().getHostContext()!.resourceManager.getRawFileContent('maps/earth.json')
        basemap = new Outlines(JSON.parse(util.TextDecoder.create('utf-8').decodeToString(bytes)) as Earth)
      } catch { return }
    }
    this.land = basemap.land
    this.lakes = basemap.lakes
    this.rivers = basemap.rivers
    this.paint()
  }

  @Monitor('points')
  updatePoints(): void {
    // 城市内的影院依次定位。新标记不应打断用户已经移动过的地图。
    if (this.center || this.streets || this.selected) { this.paint() } else { this.fit() }
  }

  @Monitor('streets')
  changeLayer(): void {
    if (!this.streets && !this.land) { this.loadOutlines() }
    this.fit()
  }

  @Monitor('center', 'reset', 'topInset', 'leftInset', 'rightInset', 'bottomInset')
  fit(): void {
    if (!this.ready || !this.span || !this.tall) { return }
    const xy = this.center ? [project(this.center)] : this.points.map((p: MapPin): Pixel => project(p.point))
    if (xy.length > 0) {
      let x0 = world
      let x1 = 0
      let y0 = world
      let y1 = 0
      for (const p of xy) {
        x0 = Math.min(x0, p.x)
        y0 = Math.min(y0, p.y)
        x1 = Math.max(x1, p.x)
        y1 = Math.max(y1, p.y)
      }
      // 底图铺满窗口，城市在标题栏和下方面板之间居中。
      const top = this.topInset ? this.topInset + 28 : 70
      const bottom = this.topInset ? this.bottomInset + 48 : 70
      this.zoom = Math.max(.003, Math.min(2.5,
        (this.span - this.leftInset - this.rightInset - 96) / Math.max(1, x1 - x0),
        (this.tall - top - bottom) / Math.max(1, y1 - y0)))
      if (this.center && this.streets) { this.zoom = this.selected ? 128 : Math.sqrt(32) }
      if (this.center && !this.streets && !this.points.length && this.cityLabel) { this.zoom = 0.19 }
      this.x = (x0 + x1) / 2 + (this.rightInset - this.leftInset) / (2 * this.zoom)
      this.y = (y0 + y1) / 2 + (bottom - top) / (2 * this.zoom)
    } else {
      const c = project({ latitude: 31, longitude: 107 })
      this.x = c.x
      this.y = c.y
      this.zoom = .027
    }
    this.paint()
  }

  private pins(): void {
    const placed: PlacedPin[] = []
    const previous = new Map<string, PlacedPin>()
    this.visible.forEach((p: PlacedPin): void => { previous.set(p.pin.key, p) })
    const left = this.leftInset + 38
    const right = this.span - this.rightInset - 38
    const top = this.topInset + 22
    const bottom = this.tall - this.bottomInset - 41
    // 地图来源始终保留在右下角。
    const limitY = (x: number, y: number): number =>
      Math.max(top, Math.min(y, x > right - (this.streets ? 158 : 84) ? bottom - 26 : bottom))
    const order = this.points.slice()
    const chosen = this.selected ? order.findIndex((p: MapPin): boolean => p.key === this.selected) : -1
    if (chosen > 0) { order.unshift(order.splice(chosen, 1)[0]) }
    for (const pin of order) {
      const location = project(pin.point)
      const sx = this.span / 2 + (location.x - this.x) * this.zoom
      const sy = this.tall / 2 + (location.y - this.y) * this.zoom
      if (sx < 0 || sx > this.span || sy < 0 || sy > this.tall) { continue }
      // 拖到系统栏或标题栏下方时，保留真实落点，用引线连接可点按的标记。
      const anchorX = Math.max(left, Math.min(sx, right))
      const anchorY = limitY(anchorX, sy)
      let x = anchorX
      let y = anchorY
      for (let i = 0; i < 96; i++) {
        const radius = Math.sqrt(i) * 21
        const cx = Math.max(left, Math.min(right, anchorX + radius * Math.cos(i * 2.4)))
        const cy = limitY(cx, anchorY + radius * Math.sin(i * 2.4))
        if (this.center && cx > right - 110 && cy < top + 44) { continue }
        if (!placed.some((item: PlacedPin): boolean => Math.abs(item.x - cx) < 47 && Math.abs(item.y - cy) < 58)) {
          x = cx
          y = cy
          break
        }
      }
      if (x !== sx || y !== sy) {
        this.ctx.lineWidth = 1.2
        this.ctx.strokeStyle = '#B45309'
        this.ctx.beginPath()
        this.ctx.moveTo(sx, sy)
        this.ctx.lineTo(x, y)
        this.ctx.stroke()
        this.ctx.fillStyle = '#B45309'
        this.ctx.beginPath()
        this.ctx.arc(sx, sy, 2.5, 0, 2 * Math.PI)
        this.ctx.fill()
      }
      const item = previous.get(pin.key)
      if (item) {
        item.pin = pin
        item.x = x
        item.y = y
        placed.push(item)
      } else {
        placed.push(new PlacedPin(pin, x, y))
      }
    }
    this.visible = placed.reverse()
  }

  private grid(dark: boolean): void {
    if (this.zoom < .4) { return }
    const ctx = this.ctx
    const mid = geographic(this.x, this.y)
    const dx = Math.pow(2, Math.round(Math.log2(120 * 360 / (world * this.zoom))))
    const km = Math.cos(mid.latitude * Math.PI / 180) * 40075 / (world * this.zoom)
    ctx.lineWidth = 1
    ctx.strokeStyle = dark ? '#465C51' : '#D1DEC6'
    ctx.fillStyle = dark ? '#ABC3B6' : '#718267'
    ctx.font = '10vp sans-serif'
    ctx.beginPath()
    for (let n = -12; n <= 12; n++) {
      const longitude = dx * (Math.round(mid.longitude / dx) + n)
      const latitude = dx * (Math.round(mid.latitude / dx) + n)
      const px = project({ latitude: latitude, longitude: longitude })
      const x = (px.x - this.x) * this.zoom + this.span / 2
      const y = (px.y - this.y) * this.zoom + this.tall / 2
      if (x > 0 && x < this.span) {
        ctx.moveTo(x, 0)
        ctx.lineTo(x, this.tall)
        ctx.fillText(longitude.toFixed(2) + '°', x + 4, this.tall - 28)
      }
      if (y > 0 && y < this.tall) {
        ctx.moveTo(0, y)
        ctx.lineTo(this.span, y)
        ctx.fillText(latitude.toFixed(2) + '°', 5, y - 4)
      }
    }
    ctx.stroke()
    const scale = Math.pow(2, Math.floor(Math.log2(90 * km)))
    ctx.fillRect(12, this.tall - 44, scale / km, 2)
    ctx.fillText(scale + ' km', 12, this.tall - 49)
  }

  private paint(): void {
    if (!this.ready || !this.span || !this.tall) { return }
    const ctx = this.ctx
    this.drawnX = this.x
    this.drawnY = this.y
    this.drawnZoom = this.zoom
    this.shiftX = 0
    this.shiftY = 0
    this.mapScale = 1
    ctx.save()
    ctx.translate(margin, margin)
    if (this.streets) {
      const side = world * this.zoom
      const x = this.x / world - this.span / (2 * side)
      const y = this.y / world - this.tall / (2 * side)
      const view = this.viewport
      if (!view || view.x !== x || view.y !== y || view.side !== side || view.width !== this.span || view.height !== this.tall) {
        this.viewport = { x: x, y: y, width: this.span, height: this.tall, side: side }
      }
      ctx.clearRect(-margin, -margin, this.span + margin * 2, this.tall + margin * 2)
    } else {
      this.viewport = undefined
      this.outlines(isDark(this.getUIContext()))
    }
    this.pins()
    if (this.center && this.cityLabel && !this.points.length && !this.streets) {
      const p = project(this.center)
      const x = this.span / 2 + (p.x - this.x) * this.zoom
      const y = this.tall / 2 + (p.y - this.y) * this.zoom
      ctx.fillStyle = isDark(this.getUIContext()) ? '#FFFFFF' : '#384534'
      ctx.font = 'bold 14vp sans-serif'
      ctx.textAlign = 'center'
      ctx.fillText(this.cityLabel + ' · 市中心', x, y)
    }
    ctx.restore()
  }

  private outlines(dark: boolean): void {
    const ctx = this.ctx
    const water = dark ? '#152737' : '#B9DAE9'
    ctx.fillStyle = water
    ctx.fillRect(-margin, -margin, this.span + margin * 2, this.tall + margin * 2)
    if (this.land && this.lakes && this.rivers) {
      ctx.save()
      ctx.translate(this.span / 2 - this.x * this.zoom, this.tall / 2 - this.y * this.zoom)
      // SVG 路径坐标按 px 解释，地图视口和锚点按 vp 计算。
      const scale = this.getUIContext().vp2px(this.zoom)
      ctx.scale(scale, scale)
      ctx.fillStyle = dark ? '#374438' : '#E6ECD7'
      ctx.fill(this.land)
      ctx.strokeStyle = dark ? '#4D6354' : '#BBCDAA'
      ctx.lineWidth = .8 / scale
      ctx.stroke(this.land)
      ctx.fillStyle = water
      ctx.fill(this.lakes)
      ctx.strokeStyle = water
      ctx.stroke(this.rivers)
      ctx.restore()
      this.grid(dark)
    }
  }

  private start(cx: number = 0, cy: number = 0): void {
    this.oldX = this.x
    this.oldY = this.y
    this.oldZoom = this.zoom
    this.pinchX = cx - this.span / 2
    this.pinchY = cy - this.tall / 2
  }

  private move(x: number, y: number): void {
    this.x = Math.min(world, Math.max(0, x))
    this.y = Math.min(world, Math.max(0, y))
    const scale = this.zoom / this.drawnZoom
    const dx = (this.drawnX - this.x) * this.zoom
    const dy = (this.drawnY - this.y) * this.zoom
    // 手指移动期间只平移与缩放已经绘制的图层，越过预留边界或松手后再投影。
    const buffer = this.streets ? 48 : margin
    if (scale > 1.75 || Math.abs(dx) + this.span / 2 > (this.span / 2 + buffer) * scale ||
      Math.abs(dy) + this.tall / 2 > (this.tall / 2 + buffer) * scale) {
      this.paint()
      return
    }
    this.shiftX = dx
    this.shiftY = dy
    this.mapScale = scale
  }

  private zoomAt(cx: number, cy: number, factor: number): void {
    this.zoom = Math.min(this.streets ? 2048 : 16, Math.max(.004, this.oldZoom * factor))
    this.move(this.oldX + this.pinchX / this.oldZoom - (cx - this.span / 2) / this.zoom,
      this.oldY + this.pinchY / this.oldZoom - (cy - this.tall / 2) / this.zoom)
  }

  @Builder
  chart() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.viewport) {
        OpenStreetMap({ view: this.viewport, unavailable: this.failed })
      }
      Canvas(this.ctx).width('calc(100% + ' + margin * 2 + 'vp)').height('calc(100% + ' + margin * 2 + 'vp)')
        .position({ x: -margin, y: -margin }).hitTestBehavior(HitTestMode.None)
        .onReady((): void => { this.ready = true; this.fit() })
      Repeat<PlacedPin>(this.visible).each((p: RepeatItem<PlacedPin>) => {
        Column({ space: 2 }) {
          Text(p.item.pin.count ? p.item.pin.count.toString() : '●').textAlign(TextAlign.Center)
            .fontWeight(FontWeight.Bold).fontSize(p.item.pin.count > 99 ? 12 : 15)
            .fontColor(p.item.pin.key === this.selected ? Color.Black : Color.White)
            .width(40).height(40).borderRadius(20).border({ width: 2, color: Color.White })
            .backgroundColor(p.item.pin.key === this.selected ? amber : '#9A440B')
            .shadow({ radius: 5, offsetY: 2, color: '#28000000' })
            .id('pin-' + p.item.pin.key).accessibilityText(p.item.pin.label + ' ' + p.item.pin.count + ' 场')
            .onClick((): void => this.pick(p.item.pin))
          if (p.item.pin.label) {
            Text(p.item.pin.label).fontSize(11).fontColor(ink).backgroundColor(surface).borderRadius(10)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .hitTestBehavior(HitTestMode.None)
          }
        }.width(76).position({ x: p.item.x - 38, y: p.item.y - 20 }).hitTestBehavior(HitTestMode.Transparent)
      }).key((v: PlacedPin): string => v.pin.key)
    }.width('100%').height('100%')
    .scale({ x: this.mapScale, y: this.mapScale }).translate({ x: this.shiftX, y: this.shiftY })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.chart()
      if (this.streets) {
        Text('© OpenStreetMap contributors').fontSize(10).fontColor(ink).padding(5).id('osmCredit')
          .borderRadius(10).backgroundColor(surface).position({ right: this.rightInset + 5, bottom: this.bottomInset + 5 })
          .onClick((): void => {
            const host = this.getUIContext().getHostContext() as common.UIAbilityContext
            host.openLink('https://www.openstreetmap.org/copyright').catch((): void => {})
          })
      } else {
        Text('Natural Earth').fontSize(10).fontColor(muted).padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(12).backgroundColor(surface).position({ right: this.rightInset + 5, bottom: this.bottomInset + 5 })
          .hitTestBehavior(HitTestMode.None)
      }
    }.width('100%').height('100%').clip(true)
    .onSizeChange((_old: SizeOptions, size: SizeOptions): void => {
      this.span = Number(size.width)
      this.tall = Number(size.height)
      this.fit()
    })
    .gesture(GestureGroup(GestureMode.Exclusive,
      PinchGesture().onActionStart((e: GestureEvent): void => this.start(e.pinchCenterX, e.pinchCenterY))
        .onActionUpdate((e: GestureEvent): void => this.zoomAt(e.pinchCenterX, e.pinchCenterY, e.scale))
        .onActionEnd((): void => this.paint()).onActionCancel((): void => this.paint()),
      PanGesture().onActionStart((): void => this.start()).onActionUpdate((e: GestureEvent): void => {
        this.move(this.oldX - e.offsetX / this.zoom, this.oldY - e.offsetY / this.zoom)
      }).onActionEnd((): void => this.paint()).onActionCancel((): void => this.paint()),
      TapGesture({ count: 2 }).onAction((e: GestureEvent): void => {
        const p = e.fingerList[0]
        if (!p) { return }
        this.start(p.localX, p.localY)
        this.zoomAt(p.localX, p.localY, 2)
        this.paint()
      })
    ))
    .onClick((e: ClickEvent): void => {
      const p = geographic(this.x + (e.x - this.span / 2) / this.zoom, this.y + (e.y - this.tall / 2) / this.zoom)
      if (Math.abs(p.longitude) <= 180) { this.locate(p) }
    })
  }
}

@ComponentV2
struct Streets {
  @Require @Param points: MapPin[]
  @Require @Param center: Coordinate
  @Param selected: string = ''
  @Param reset: number = 0
  @Event failed: () => void = () => {}
  @Event loaded: () => void = () => {}
  @Event pick: (pin: MapPin) => void = () => {}
  @Event locate: (point: Coordinate) => void = () => {}
  private controller?: map.MapComponentController
  private markers: Map<string, map.Marker> = new Map<string, map.Marker>()
  private pending: Set<string> = new Set<string>()
  private alive: boolean = false
  private timer: number = -1

  private cameraPosition(): mapCommon.CameraPosition {
    const p = mapPosition(this.center)
    return { target: { latitude: p.latitude, longitude: p.longitude }, zoom: this.selected ? 16 : 11.5 }
  }

  private options(): mapCommon.MapOptions {
    return { position: this.cameraPosition(), tiltGesturesEnabled: false, rotateGesturesEnabled: false,
      myLocationControlsEnabled: false, zoomControlsEnabled: false }
  }

  private tap = (point: mapCommon.LatLng): void => this.locate(fromMap({ latitude: point.latitude, longitude: point.longitude }))
  private mark = (marker: map.Marker): void => {
    const id = marker.getId()
    const pin = this.points.find((v: MapPin): boolean => this.markers.get(v.key)?.getId() === id)
    if (pin) { this.pick(pin) }
  }

  private ready = (): void => {
    clearTimeout(this.timer)
    if (this.alive) { this.loaded() }
  }

  private fail = (): void => {
    clearTimeout(this.timer)
    if (this.alive) { this.failed() }
  }

  private initialized = (error: BusinessError, controller: map.MapComponentController): void => {
    if (!this.alive) { return }
    if (error || !controller) { this.fail(); return }
    this.controller = controller
    const events = controller.getEventManager()
    events.on('mapClick', this.tap)
    events.on('markerClick', this.mark)
    events.on('mapLoad', this.ready)
    events.on('error', this.fail)
    this.refresh()
  }

  aboutToAppear(): void {
    this.alive = true
    this.timer = setTimeout(this.fail, 6000)
  }

  aboutToDisappear(): void {
    this.alive = false
    clearTimeout(this.timer)
    const events = this.controller?.getEventManager()
    events?.off('mapClick')
    events?.off('markerClick')
    events?.off('mapLoad')
    events?.off('error')
    this.controller = undefined
  }

  @Monitor('center', 'reset')
  move(): void { this.controller?.moveCamera(map.newCameraPosition(this.cameraPosition())) }

  private async add(controller: map.MapComponentController, pin: MapPin): Promise<void> {
    this.pending.add(pin.key)
    try {
      const p = mapPosition(pin.point)
      const marker = await controller.addMarker({ position: { latitude: p.latitude, longitude: p.longitude },
        clickable: true, title: pin.label, snippet: pin.count ? pin.count + ' 场' : '' })
      if (!this.alive) { return }
      const current = this.points.find((item: MapPin): boolean => item.key === pin.key)
      if (!current) { marker.remove(); return }
      this.markers.set(pin.key, marker)
      if (current !== pin) { this.updateMarker(marker, current) }
    } catch {
      this.fail()
    } finally {
      this.pending.delete(pin.key)
    }
  }

  private updateMarker(marker: map.Marker, pin: MapPin): void {
    const p = mapPosition(pin.point)
    marker.setPosition({ latitude: p.latitude, longitude: p.longitude })
    marker.setTitle(pin.label)
    marker.setSnippet(pin.count ? pin.count + ' 场' : '')
  }

  @Monitor('points')
  refresh(): void {
    const controller = this.controller
    if (!controller) { return }
    const next = new Map<string, MapPin>()
    this.points.forEach((pin: MapPin): void => { next.set(pin.key, pin) })
    this.markers.forEach((marker: map.Marker, key: string): void => {
      if (!next.has(key)) {
        marker.remove()
        this.markers.delete(key)
      }
    })
    for (const pin of this.points) {
      const marker = this.markers.get(pin.key)
      if (!marker && !this.pending.has(pin.key)) { this.add(controller, pin) }
      else if (marker) {
        const prev = this.previous.get(pin.key)
        if (!prev || prev.label !== pin.label || prev.count !== pin.count ||
          prev.point.latitude !== pin.point.latitude || prev.point.longitude !== pin.point.longitude) {
          this.updateMarker(marker, pin)
        }
      }
    }
    this.previous = next
  }

  private previous: Map<string, MapPin> = new Map<string, MapPin>()

  build() {
    MapComponent({ mapOptions: this.options(), mapCallback: this.initialized }).width('100%').height('100%').id('streetMap')
  }
}

@ComponentV2
export struct MapCanvas {
  @Param insets: WindowInsets | undefined = undefined
  @Param bottomInset: number = 0
  @Require @Param points: MapPin[]
  @Param center: Coordinate | undefined = undefined
  @Param selected: string = ''
  @Param reset: number = 0
  @Event pick: (pin: MapPin) => void = () => {}
  @Event locate: (point: Coordinate) => void = () => {}
  @Require @Param locator: PlaceSearch
  @Param localMap: boolean = false
  @Param cityLabel: string = ''
  @Local private loaded: boolean = false
  @Local private nativeFailed: boolean = false
  @Local private osmUnavailable: boolean = false

  @Computed
  get nativeStreet(): boolean {
    return !!this.center && this.locator.service === 'huawei' && !this.locator.huaweiDenied && !this.nativeFailed
  }

  @Computed
  get osmStreet(): boolean {
    return this.localMap && this.locator.service === 'osm' && !this.osmUnavailable
  }

  @Monitor('locator.service', 'localMap')
  changeService(): void {
    this.loaded = false
    this.nativeFailed = false
    this.osmUnavailable = false
  }

  private use(service: MapService): void {
    if (this.locator.service === service) {
      if (this.nativeStreet || this.osmStreet) { return }
      this.changeService()
    }
    this.locator.select(service)
  }

  private selectOpenMap(): void {
    if (this.locator.service === 'osm') { this.use('osm'); return }
    this.getUIContext().showAlertDialog({
      title: '使用 OpenStreetMap 和 Photon？',
      message: 'OpenStreetMap 将接收当前地图范围，Photon 将接收城市、影院名、附近坐标和搜索词，用于查找影院。选择仅保存在本机，可随时切换地图。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '使用并记住', action: (): void => this.use('osm') }
    })
  }

  private choices(): MenuElement[] {
    return [
      { value: this.locator.huaweiDenied || this.nativeFailed ? '重试华为地图' : '华为地图', action: (): void => this.use('huawei') },
      { value: 'OpenStreetMap · Photon', action: (): void => this.selectOpenMap() },
      { value: '离线轮廓图', action: (): void => this.use('offline') }
    ]
  }

  private label(): string {
    if (this.locator.service === 'offline') { return '离线轮廓图' }
    if (this.locator.service === 'osm') { return this.osmUnavailable ? '街道图不可用 · 切换' : 'OpenStreetMap' }
    if (this.locator.huaweiDenied) { return '华为地图未授权 · 切换' }
    return this.nativeFailed ? '华为地图不可用 · 切换' : '华为地图'
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.nativeStreet && this.center) {
        Streets({ points: this.points, center: this.center, selected: this.selected, reset: this.reset,
          pick: this.pick, locate: this.locate, loaded: (): void => { this.loaded = true },
          failed: (): void => { this.nativeFailed = true; this.loaded = false } })
      }
      if (!this.nativeStreet || !this.loaded) {
        PaperMap({ points: this.points, center: this.center, selected: this.selected, reset: this.reset,
          topInset: this.insets ? this.insets.top + mapTitleHeight : 0, leftInset: this.insets?.left ?? 0,
          rightInset: this.insets?.right ?? 0, bottomInset: this.bottomInset, cityLabel: this.cityLabel,
          pick: this.pick, locate: this.locate, streets: this.osmStreet, failed: (): void => { this.osmUnavailable = true } })
      }
      if (this.localMap) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 5 }) {
            Text(this.label()).fontColor(accent).fontSize(13).maxLines(1)
            SymbolGlyph($r('sys.symbol.chevron_down')).fontColor([accent]).fontSize(12)
          }.padding({ left: 13, right: 13 })
        }
          .height(40).attributeModifier(new FloatingMaterial()).id('switchMap')
          .margin({ top: this.insets ? this.insets.top + mapTitleHeight : 9, right: (this.insets?.right ?? 0) + 9 })
          .accessibilityText('选择地图，当前' + this.label()).bindMenu(this.choices())
      }
    }.width('100%').height('100%').clip(true).id('mapCanvas')
  }
}

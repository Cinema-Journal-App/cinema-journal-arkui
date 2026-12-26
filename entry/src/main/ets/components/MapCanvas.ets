import { util } from '@kit.ArkTS'
import { BusinessError } from '@kit.BasicServicesKit'
import { WindowInsets } from '../model/WindowLayout'
import { map, mapCommon, MapComponent } from '@kit.MapKit'
import { Coordinate, fromMap, mapPosition } from '../model/Venues'
import { accent, amber, FloatingMaterial, ink, isDark, muted, surface, themeColor } from './Design'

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

interface PlacedPin extends Pixel {
  pin: MapPin
}

interface Earth {
  land: string
  lakes: string
  rivers: string
}

const world: number = 65536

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

  async aboutToAppear(): Promise<void> {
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

  @Monitor('points', 'center', 'reset', 'topInset', 'leftInset', 'rightInset', 'bottomInset')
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
    const left = this.leftInset + 38
    const right = this.span - this.rightInset - 38
    const top = this.topInset + 22
    const bottom = this.tall - this.bottomInset - 41
    // 右下角留给 Natural Earth 署名，其余位置可以用到地图底边。
    const limitY = (x: number, y: number): number =>
      Math.max(top, Math.min(y, x > right - 84 ? bottom - 24 : bottom))
    const order = this.points.slice().sort((a: MapPin, b: MapPin): number => Number(b.key === this.selected) - Number(a.key === this.selected))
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
        if (this.center && cx > right - 102 && cy < top + 42) { continue }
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
      placed.push({ pin: pin, x: x, y: y })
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
    const dark = isDark(this.getUIContext())
    const water = dark ? '#152737' : '#B9DAE9'
    const ctx = this.ctx
    ctx.fillStyle = water
    ctx.fillRect(0, 0, this.span, this.tall)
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
    this.pins()
  }

  private start(): void {
    this.oldX = this.x
    this.oldY = this.y
    this.oldZoom = this.zoom
  }

  private pan(x: number, y: number): void {
    this.x = Math.min(world, Math.max(0, this.oldX - x / this.zoom))
    this.y = Math.min(world, Math.max(0, this.oldY - y / this.zoom))
    this.paint()
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Canvas(this.ctx).width('100%').height('100%')
        .onReady((): void => { this.ready = true; this.fit() })
        .onAreaChange((old: Area, area: Area): void => {
          this.span = Number(area.width)
          this.tall = Number(area.height)
          this.fit()
        })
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
      })
      Text('Natural Earth').fontSize(10).fontColor(muted).padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .borderRadius(12).backgroundColor(surface).position({ right: this.rightInset + 5, bottom: this.bottomInset + 5 })
        .hitTestBehavior(HitTestMode.None)
    }.width('100%').height('100%').clip(true)
    .gesture(GestureGroup(GestureMode.Exclusive,
      PinchGesture().onActionStart((): void => this.start()).onActionUpdate((e: GestureEvent): void => {
        this.zoom = Math.min(6, Math.max(.004, this.oldZoom * e.scale))
        this.pan((e.pinchCenterX - this.span / 2) * (1 - this.zoom / this.oldZoom),
          (e.pinchCenterY - this.tall / 2) * (1 - this.zoom / this.oldZoom))
      }),
      PanGesture().onActionStart((): void => this.start()).onActionUpdate((e: GestureEvent): void => this.pan(e.offsetX, e.offsetY))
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
  @Event pick: (pin: MapPin) => void = () => {}
  @Event locate: (point: Coordinate) => void = () => {}
  private controller?: map.MapComponentController
  private markers: Map<string, MapPin> = new Map<string, MapPin>()
  private revision: number = 0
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
    const pin = this.markers.get(marker.getId())
    if (pin) { this.pick(pin) }
  }

  private initialized = (error: BusinessError, controller: map.MapComponentController): void => {
    if (error || !controller) { this.failed(); return }
    this.controller = controller
    const events = controller.getEventManager()
    events.on('mapClick', this.tap)
    events.on('markerClick', this.mark)
    events.on('mapLoad', (): void => clearTimeout(this.timer))
    events.on('error', (): void => this.failed())
    this.refresh()
  }

  aboutToAppear(): void { this.timer = setTimeout((): void => this.failed(), 6000) }

  aboutToDisappear(): void {
    clearTimeout(this.timer)
    this.revision++
    const events = this.controller?.getEventManager()
    events?.off('mapClick', (): void => {})
    events?.off('markerClick', (): void => {})
    events?.off('mapLoad', (): void => {})
    events?.off('error', (): void => {})
    this.controller = undefined
  }

  @Monitor('center', 'selected', 'reset')
  move(): void { this.controller?.moveCamera(map.newCameraPosition(this.cameraPosition())) }

  @Monitor('points')
  async refresh(): Promise<void> {
    const controller = this.controller
    if (!controller) { return }
    const seq = ++this.revision
    try {
      controller.clear()
      this.markers.clear()
      for (const pin of this.points) {
        const p = mapPosition(pin.point)
        const marker = await controller.addMarker({ position: { latitude: p.latitude, longitude: p.longitude },
          clickable: true, title: pin.label, snippet: pin.count ? pin.count + ' 场' : '' })
        if (seq !== this.revision) { marker.remove(); return }
        this.markers.set(marker.getId(), pin)
      }
    } catch {
      if (seq === this.revision) { this.failed() }
    }
  }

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
  @Local private street: boolean = true
  @Local private unavailable: boolean = false

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.center && this.street) {
        Streets({ points: this.points, center: this.center, selected: this.selected, reset: this.reset,
          pick: this.pick, locate: this.locate, failed: (): void => { this.unavailable = true; this.street = false } })
      } else {
        PaperMap({ points: this.points, center: this.center, selected: this.selected, reset: this.reset,
          topInset: this.insets ? this.insets.top + mapTitleHeight : 0, leftInset: this.insets?.left ?? 0,
          rightInset: this.insets?.right ?? 0, bottomInset: this.bottomInset,
          pick: this.pick, locate: this.locate })
      }
      if (this.center) {
        Button(this.street ? '轮廓图' : (this.unavailable ? '重试街道图' : '街道图'), { type: ButtonType.Capsule })
          .fontColor(accent).fontSize(13).height(44).attributeModifier(new FloatingMaterial()).id('switchMap')
          .margin({ top: this.insets ? this.insets.top + mapTitleHeight : 9, right: (this.insets?.right ?? 0) + 9 })
          .onClick((): void => { this.street = !this.street; this.unavailable = false })
        if (this.unavailable) {
          Text('街道图暂不可用').fontSize(12).fontColor(muted).backgroundColor(surface).borderRadius(14)
            .padding({ left: 7, right: 7, top: 3, bottom: 3 }).position({ left: (this.insets?.left ?? 0) + 7, bottom: this.bottomInset + 6 })
        }
      }
    }.width('100%').height('100%').clip(true).id('mapCanvas')
  }
}

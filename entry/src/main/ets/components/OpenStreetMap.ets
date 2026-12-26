import { http } from '@kit.NetworkKit'
import { image } from '@kit.ImageKit'
import { util } from '@kit.ArkTS'
import { mapAgent } from '../model/PlaceSearch'
import { accent, surface } from './Design'

// x、y 是视口左上角占整张墨卡托地图的比例，side 是该比例尺下的世界宽度。
export interface MapViewport {
  x: number
  y: number
  side: number
  width: number
  height: number
}

let tileCache: http.HttpResponseCache | undefined
// 共用最近两个视口的图块，市内浏览和校正页不重复解码。256 × 256 的 RGBA 图块最多占用 6 MiB。
const recentTiles = new util.LRUCache<string, image.PixelMap>(24)

@ObservedV2
class Tile {
  key: string
  count: number
  col: number
  row: number
  @Trace pixels?: image.PixelMap
  @Trace failed: boolean = false

  constructor(z: number, col: number, row: number) {
    this.key = z + '/' + col + '/' + row
    this.count = 2 ** z
    this.col = col
    this.row = row
  }
}

@ComponentV2
export struct OpenStreetMap {
  @Require @Param view: MapViewport
  @Event unavailable: () => void = () => {}
  @Local private tiles: Tile[] = []
  @Local private previous: Tile[] = []
  private jobs: Map<Tile, http.HttpRequest> = new Map<Tile, http.HttpRequest>()
  private active: boolean = false

  aboutToAppear(): void {
    if (!tileCache) { tileCache = http.createHttpResponseCache() }
    this.active = true
    this.layoutTiles()
  }

  aboutToDisappear(): void {
    this.active = false
    this.jobs.forEach((request: http.HttpRequest): void => request.destroy())
    this.jobs.clear()
    tileCache?.flush().catch((): void => console.warn('街道图缓存暂不可写'))
  }

  @Monitor('view')
  layoutTiles(): void {
    const v = this.view
    const z = Math.max(0, Math.min(19, Math.round(Math.log2(v.side / 256))))
    const n = 2 ** z
    const x0 = Math.max(0, Math.floor(v.x * n))
    const y0 = Math.max(0, Math.floor(v.y * n))
    const x1 = Math.min(n, Math.ceil((v.x + v.width / v.side) * n))
    const y1 = Math.min(n, Math.ceil((v.y + v.height / v.side) * n))
    const next: Tile[] = []
    const last = this.tiles
    if (last.length && last[0].count !== n) {
      // 缩放换级时沿用已经显示的街道，等新一级可见图块就绪再交接。
      const ready = last.filter((tile: Tile): boolean => !!tile.pixels)
      if (ready.length) { this.previous = ready }
    }
    for (let row = y0; row < y1; row++) {
      for (let col = x0; col < x1; col++) {
        const existing = last.find((t: Tile): boolean => t.count === n && t.col === col && t.row === row)
        const tile = existing ?? new Tile(z, col, row)
        if (!existing) { tile.pixels = recentTiles.get(tile.key) }
        next.push(tile)
      }
    }
    this.tiles = next
    this.jobs.forEach((request: http.HttpRequest, tile: Tile): void => {
      if (!next.includes(tile)) {
        this.jobs.delete(tile)
        request.destroy()
      }
    })
    this.fill()
  }

  private fill(): void {
    if (!this.active) { return }
    for (const tile of this.tiles) {
      if (this.jobs.size >= 4) { return }
      if (!tile.pixels && !tile.failed && !this.jobs.has(tile)) {
        const request = http.createHttp()
        this.jobs.set(tile, request)
        this.fetchTile(tile, request)
      }
    }
    if (this.jobs.size === 0 && this.tiles.length) {
      if (this.tiles.every((t: Tile): boolean => t.failed)) { this.unavailable() }
      else if (!this.tiles.some((t: Tile): boolean => t.failed)) { this.previous = [] }
    }
  }

  private async fetchTile(tile: Tile, request: http.HttpRequest): Promise<void> {
    try {
      const result = await request.request('https://tile.openstreetmap.org/' + tile.key + '.png', {
        header: { 'User-Agent': mapAgent }, usingCache: true, connectTimeout: 4000, readTimeout: 7000,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      })
      if (!this.active || !this.tiles.includes(tile)) { return }
      if (result.responseCode === 403 || result.responseCode === 429) {
        this.active = false
        this.unavailable()
        return
      }
      if (result.responseCode !== 200) { throw new Error('街道图暂不可用') }
      const source = image.createImageSource(result.result as ArrayBuffer)
      try {
        const pixels = await source.createPixelMap()
        recentTiles.put(tile.key, pixels)
        tile.pixels = pixels
      } finally {
        await source.release()
      }
    } catch {
      tile.failed = true
    } finally {
      if (this.jobs.delete(tile)) { request.destroy() }
      this.fill()
    }
  }

  @Builder
  layer(previous: boolean) {
    ForEach(previous ? this.previous : this.tiles, (tile: Tile) => {
      if (tile.pixels) {
        Image(tile.pixels).objectFit(ImageFit.Fill).draggable(false)
          .width(this.view.side / tile.count + 0.3).height(this.view.side / tile.count + 0.3)
          .position({ x: (tile.col / tile.count - this.view.x) * this.view.side,
            y: (tile.row / tile.count - this.view.y) * this.view.side })
          .accessibilityLevel('no').id('osm-' + tile.key)
      }
    }, (tile: Tile): string => tile.key)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.layer(true)
      this.layer(false)
      if (this.tiles.some((t: Tile): boolean => t.failed) && this.tiles.some((t: Tile): boolean => !!t.pixels)) {
        Text('重试缺失的街道图').fontSize(12).fontColor(accent).backgroundColor(surface).padding(6).borderRadius(12)
          .position({ bottom: 8, left: 8 }).onClick((): void => {
            this.tiles.forEach((t: Tile): void => { t.failed = false })
            this.fill()
          })
      }
    }.width('100%').height('100%').backgroundColor('#F2EFE9').id('openStreetMap')
  }
}

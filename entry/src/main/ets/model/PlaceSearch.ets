import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { BusinessError } from '@kit.BasicServicesKit'
import { site } from '@kit.MapKit'
import { core } from './Core'
import { RemoteTransport } from './RemoteTransport'
import { CinemaPoint, Coordinate, fromMap, mapPosition, Venue } from './Venues'

export type MapService = 'huawei' | 'osm' | 'offline'
export const mapAgent = 'YingJian-HarmonyOS (app.yingjian.harmony; https://github.com/Cinema-Journal-App/cinema-journal-arkui)'

interface PlaceRequest {
  headers: Record<string, string>
  timeoutSeconds: number
}

@ObservedV2
export class PlaceSearch {
  @Trace service: MapService = 'huawei'
  @Trace huaweiDenied: boolean = false
  private cache?: preferences.Preferences
  private host: common.UIAbilityContext
  private nextSearch: number = 0
  private queue: Promise<void> = Promise.resolve()

  constructor(host: common.UIAbilityContext) {
    this.host = host
    try {
      this.cache = preferences.getPreferencesSync(host, { name: 'automatic-places' })
      this.service = this.cache.getSync('mapService', 'huawei') as MapService
    } catch {}
  }

  select(service: MapService): void {
    this.service = service
    this.huaweiDenied = false
    try {
      this.cache?.putSync('mapService', service)
      this.cache?.flush().catch((): void => console.warn('地图选择未保存'))
    } catch { console.warn('地图选择未保存') }
  }

  @Computed
  get canSearch(): boolean { return this.service !== 'offline' && !this.huaweiDenied }

  cached(key: string): CinemaPoint | undefined {
    try {
      const name = this.service === 'osm' ? 'osm:' + key : key
      let data = this.cache?.getSync(name, '')
      if (!data && this.service === 'offline') { data = this.cache?.getSync('osm:' + key, '') }
      return data ? JSON.parse(data as string) as CinemaPoint : undefined
    } catch { return undefined }
  }

  async query(text: string, center?: Coordinate | null, city: boolean = false): Promise<CinemaPoint[]> {
    if (!this.canSearch || !text.trim()) { return [] }
    if (this.service === 'osm') {
      // 与 Android 相同，Photon 串行检索，相邻请求至少相隔 1.1 秒。
      const result = this.queue.then((): Promise<CinemaPoint[]> => this.photon(text, center, city))
      this.queue = result.then((): void => {}, (): void => {})
      return result
    }
    return this.huawei(text, center)
  }

  private async photon(text: string, center: Coordinate | null | undefined, city: boolean): Promise<CinemaPoint[]> {
    const wait = this.nextSearch - Date.now()
    if (wait > 0) { await new Promise<void>((resolve) => { setTimeout(resolve, wait) }) }
    if (this.service !== 'osm') { return [] }
    this.nextSearch = Date.now() + 1100
    const client = new RemoteTransport()
    try {
      const query = JSON.stringify({ action: 'places', query: text.trim(), center: center, citiesOnly: city })
      const reply = await core.serviceRequest(query, (raw: string): Promise<string> => {
        const request = JSON.parse(raw) as PlaceRequest
        request.headers['User-Agent'] = mapAgent
        request.timeoutSeconds = 8
        return client.send(JSON.stringify(request))
      })
      return JSON.parse(reply) as CinemaPoint[]
    } finally {
      client.close()
    }
  }

  private async huawei(text: string, center?: Coordinate | null): Promise<CinemaPoint[]> {
    const request: site.SearchByTextParams = { query: text.trim(), language: 'zh', pageSize: 8 }
    if (center) {
      const point = mapPosition(center)
      request.location = { latitude: point.latitude, longitude: point.longitude }
      request.radius = 50000
    }
    let reply: site.SearchByTextResult
    try {
      reply = await site.searchByText(this.host, request)
    } catch (error) {
      const code = (error as BusinessError).code
      if (code === 1002603001) { return [] }
      if ((code === 1002600003 || code === 1002600004) && this.service === 'huawei') {
        this.huaweiDenied = true
      }
      throw new Error('地点服务暂不可用')
    }
    const places: CinemaPoint[] = []
    reply.sites?.forEach((candidate: site.Site): void => {
      if (!candidate.location || !candidate.name) { return }
      const p = fromMap({ latitude: candidate.location.latitude, longitude: candidate.location.longitude })
      places.push({ name: candidate.name, address: candidate.formatAddress ?? '', latitude: p.latitude, longitude: p.longitude })
    })
    return places
  }

  async resolve(v: Venue, center: Coordinate | null): Promise<CinemaPoint | null> {
    const cached = this.cached(v.key)
    if (cached) { return cached }
    const key = this.service === 'osm' ? 'osm:' + v.key : v.key
    const options = await this.query(v.region + ' ' + v.name, center)
    const match = JSON.parse(core.matchCinemaLocation(v.region, v.name, JSON.stringify(options))) as CinemaPoint | null
    if (match && this.cache) {
      try {
        this.cache.putSync(key, JSON.stringify(match))
        await this.cache.flush()
      } catch {
        return match
      }
    }
    return match
  }
}

import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { site } from '@kit.MapKit'
import { core } from './Core'
import { CinemaPoint, Coordinate, fromMap, mapPosition, Venue } from './Venues'

export class PlaceSearch {
  private cache?: preferences.Preferences
  private host: common.UIAbilityContext

  constructor(host: common.UIAbilityContext) {
    this.host = host
    try { this.cache = preferences.getPreferencesSync(host, { name: 'automatic-places' }) } catch {}
  }

  cached(key: string): CinemaPoint | undefined {
    try {
      const data = this.cache?.getSync(key, '') as string
      return data ? JSON.parse(data) as CinemaPoint : undefined
    } catch { return undefined }
  }

  async query(text: string, center?: Coordinate | null): Promise<CinemaPoint[]> {
    const request: site.SearchByTextParams = { query: text.trim(), language: 'zh', pageSize: 8 }
    if (center) {
      const point = mapPosition(center)
      request.location = { latitude: point.latitude, longitude: point.longitude }
      request.radius = 50000
    }
    let reply: site.SearchByTextResult
    try {
      reply = await site.searchByText(this.host, request)
    } catch { throw new Error('地点服务暂不可用') }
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
    const options = await this.query(v.region + ' ' + v.name, center)
    const match = JSON.parse(core.matchCinemaLocation(v.region, v.name, JSON.stringify(options))) as CinemaPoint | null
    if (match && this.cache) {
      try {
        this.cache.putSync(v.key, JSON.stringify(match))
        await this.cache.flush()
      } catch {
        return match
      }
    }
    return match
  }
}

import { taskpool } from '@kit.ArkTS'
import { core } from './Core'
import { FilmChange } from './Discovery'

export interface VenueFilter {
  query?: string
  region?: string
  chain?: string
  sort?: string
}

export interface SoundMark {
  logo: string
  tint: string
}

export interface Frequency {
  label: string
  count: number
  logo: string | null
  caption: string | null
  tint: string | null
  sounds: SoundMark[]
}

export interface Coordinate {
  latitude: number
  longitude: number
}

export interface CinemaPoint extends Coordinate {
  name: string
  address: string
}

export interface Venue {
  key: string
  name: string
  region: string
  unknown: boolean
  chain: string
  ids: string[]
  firstDate: string
  lastDate: string
  spend: string
  specials: Frequency[]
  formats: Frequency[]
  halls: Frequency[]
  logo: string | null
  correction: CinemaPoint | null
}

export interface VenueGroup {
  label: string
  visits: number
  keys: string[]
}

export interface Footprint {
  name: string
  visits: number
  keys: string[]
  center: Coordinate | null
}

export interface Proposal {
  id: string
  region: string
  names: string[]
  reason: string
}

export interface VenueDesk {
  venues: Venue[]
  count: number
  cities: Footprint[]
  unassigned: number
  chainCount: number
  chains: Frequency[]
  groups: VenueGroup[]
  proposals: Proposal[]
}

export interface VenueTask {
  change: string
  venue: Venue
  names: string[]
}

export interface CinemaEdit extends FilmChange {
  names: string[]
  city: string
  region: string
  target: string
}

export interface CinemaPreview {
  key: string
  target: string
  region: string
  ids: string[]
  existing: number
  total: number
  movesLocation: boolean
  keepsLocation: boolean
}

@Concurrent
function readVenues(input: string, filter: string): VenueDesk {
  return JSON.parse(core.cinemaDesk(input, filter)) as VenueDesk
}

@Concurrent
function preview(input: string, edit: string): CinemaPreview {
  return JSON.parse(core.previewCinemaChange(input, edit)) as CinemaPreview
}

@Concurrent
function updateLocation(input: string, city: string, cinema: string, location: string): string {
  return core.correctCinemaLocation(input, city, cinema, location, Date.now())
}

export async function venueList(input: string, filter: VenueFilter): Promise<VenueDesk> {
  try {
    return await taskpool.execute(readVenues, input, JSON.stringify(filter)) as VenueDesk
  } catch { throw new Error('无法读取影院。') }
}

export async function previewCinema(input: string, edit: CinemaEdit): Promise<CinemaPreview> {
  try {
    return await taskpool.execute(preview, input, JSON.stringify(edit)) as CinemaPreview
  } catch { throw new Error('无法预览影院变更。') }
}

export async function applyLocation(input: string, venue: Venue, point: CinemaPoint | null): Promise<string> {
  try {
    return await taskpool.execute(updateLocation, input, venue.region, venue.name, JSON.stringify(point)) as string
  } catch { throw new Error('无法保存位置。') }
}

// 自动匹配、手选地点和同步均存 WGS-84。只在进入或离开 Map Kit 时转换。
export function mapPosition(wgs: Coordinate): Coordinate {
  return JSON.parse(core.wgs84ToGcj02(wgs.latitude, wgs.longitude)) as Coordinate
}

export function fromMap(position: Coordinate): Coordinate {
  return JSON.parse(core.gcj02ToWgs84(position.latitude, position.longitude)) as Coordinate
}

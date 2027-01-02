import { fileIo } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { Film } from './Library'
import { archivePath, discardFile, pickupCachePath } from './TicketPhotos'
import { detectBarcodeResults } from './TicketRecognition'

export interface PickupBox {
  left: number
  top: number
  right: number
  bottom: number
  twoD: boolean
  displayText?: string
}

export interface PickupReady {
  film: Film
  codes: PickupBox[]
}

interface PickupCacheItem {
  l: number
  t: number
  r: number
  b: number
  twoD?: boolean
  text?: string
}

interface PickupCachePayload {
  size: number
  mtime: number
  codes: PickupCacheItem[]
}

const twoDFormats: Set<scanCore.ScanType> = new Set<scanCore.ScanType>([
  scanCore.ScanType.QR_CODE,
  scanCore.ScanType.AZTEC_CODE,
  scanCore.ScanType.DATAMATRIX_CODE,
  scanCore.ScanType.PDF417_CODE
])

const oneDFormats: Set<scanCore.ScanType> = new Set<scanCore.ScanType>([
  scanCore.ScanType.CODE128_CODE,
  scanCore.ScanType.CODE39_CODE,
  scanCore.ScanType.CODE93_CODE,
  scanCore.ScanType.CODABAR_CODE,
  scanCore.ScanType.ITF14_CODE,
  scanCore.ScanType.EAN13_CODE,
  scanCore.ScanType.EAN8_CODE,
  scanCore.ScanType.UPC_A_CODE,
  scanCore.ScanType.UPC_E_CODE
])

// 仅在解码内容像人类可读的纯取票码时回显文字，避免把长链接或加密载荷直接印出来。
export function readablePickupText(raw?: string): string | undefined {
  const trimmed = (raw ?? '').trim()
  if (trimmed.length < 4 || trimmed.length > 24) { return undefined }
  if (trimmed.includes('://') || trimmed.toLowerCase().startsWith('http')) { return undefined }
  if (!/^[A-Za-z0-9\- ]+$/.test(trimmed)) { return undefined }
  return trimmed
}

function clampInt(value: number, low: number, high: number): number {
  return Math.max(low, Math.min(high, Math.round(value)))
}

function pickupArea(box: PickupBox): number {
  return Math.max(0, box.right - box.left) * Math.max(0, box.bottom - box.top)
}

export function rankPickupCodes(candidates: PickupBox[], imageWidth: number, imageHeight: number): PickupBox[] {
  if (imageWidth <= 0 || imageHeight <= 0) { return [] }
  const minSide = Math.max(12, Math.min(32, Math.floor(Math.min(imageWidth, imageHeight) / 8)))
  const valid: PickupBox[] = []
  for (const box of candidates) {
    const l = clampInt(box.left, 0, imageWidth)
    const t = clampInt(box.top, 0, imageHeight)
    const r = clampInt(box.right, 0, imageWidth)
    const b = clampInt(box.bottom, 0, imageHeight)
    if (r - l >= minSide && b - t >= minSide) {
      valid.push({ left: l, top: t, right: r, bottom: b, twoD: box.twoD, displayText: box.displayText })
    }
  }
  if (valid.length === 0) { return [] }
  // 优先展示二维码等二维取票码；同类型下把尺寸更大的主取票码排在最前（过滤页脚极小推广码时也能保持主码优先）。
  const twoDCodes = valid.filter((box: PickupBox): boolean => box.twoD)
  const primary = twoDCodes.length > 0 ? twoDCodes : valid
  let biggest = 0
  for (const box of primary) {
    const area = pickupArea(box)
    if (area > biggest) { biggest = area }
  }
  const kept = primary.filter((box: PickupBox): boolean => pickupArea(box) * 5 >= biggest)
  kept.sort((a: PickupBox, b: PickupBox): number => {
    const areaDiff = pickupArea(b) - pickupArea(a)
    if (areaDiff !== 0) { return areaDiff }
    if (a.top !== b.top) { return a.top - b.top }
    return a.left - b.left
  })
  return kept
}

export function pickupPlaceSummary(film: Film): string {
  const parts: string[] = [film.record.cinema, film.record.hall, film.record.seat]
    .map((part: string): string => part.trim())
    .filter((part: string): boolean => part.length > 0 && part !== '?' && part !== '？')
  return parts.join(' · ')
}

async function readImageSize(photoPath: string): Promise<image.Size | undefined> {
  let handle: fileIo.File | undefined
  let source: image.ImageSource | undefined
  try {
    handle = await fileIo.open(photoPath, fileIo.OpenMode.READ_ONLY)
    source = image.createImageSource(handle.fd)
    const info = await source.getImageInfo()
    return info.size
  } catch {
    return undefined
  } finally {
    try { await source?.release() } catch {}
    if (handle) {
      try { await fileIo.close(handle) } catch {}
    }
  }
}

export async function detectPickupCodes(photoPath: string, imageWidth: number, imageHeight: number): Promise<PickupBox[]> {
  try {
    const results = await detectBarcodeResults(photoPath)
    const candidates: PickupBox[] = []
    for (const code of results) {
      const isTwoD = twoDFormats.has(code.scanType)
      if (!isTwoD && !oneDFormats.has(code.scanType)) { continue }
      let left = 0
      let top = 0
      let right = 0
      let bottom = 0
      const rect = code.scanCodeRect
      if (rect && rect.right > rect.left && rect.bottom > rect.top) {
        left = Math.round(rect.left)
        top = Math.round(rect.top)
        right = Math.round(rect.right)
        bottom = Math.round(rect.bottom)
      } else if (code.cornerPoints && code.cornerPoints.length > 0) {
        const xs = code.cornerPoints.map((p: scanBarcode.Point): number => p.x)
        const ys = code.cornerPoints.map((p: scanBarcode.Point): number => p.y)
        left = Math.round(Math.min(...xs))
        top = Math.round(Math.min(...ys))
        right = Math.round(Math.max(...xs))
        bottom = Math.round(Math.max(...ys))
      } else {
        continue
      }
      candidates.push({
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        twoD: isTwoD,
        displayText: readablePickupText(code.originalValue)
      })
    }
    return rankPickupCodes(candidates, imageWidth, imageHeight)
  } catch {
    return []
  }
}

export async function cropPickupCode(source: image.PixelMap, box: PickupBox): Promise<image.PixelMap> {
  const bounds = (await source.getImageInfo()).size
  const srcW = bounds.width
  const srcH = bounds.height
  const boxW = Math.max(0, box.right - box.left)
  const boxH = Math.max(0, box.bottom - box.top)
  const pad = Math.max(4, Math.ceil(Math.max(boxW, boxH) * 0.06))
  const l = Math.max(0, Math.min(srcW - 1, Math.floor(box.left - pad)))
  const t = Math.max(0, Math.min(srcH - 1, Math.floor(box.top - pad)))
  const r = Math.max(l + 1, Math.min(srcW, Math.ceil(box.right + pad)))
  const b = Math.max(t + 1, Math.min(srcH, Math.ceil(box.bottom + pad)))
  let cropped: image.PixelMap | undefined
  try {
    cropped = await source.clone()
    await cropped.crop({ x: l, y: t, size: { width: r - l, height: b - t } })
    return cropped
  } catch (error) {
    if (cropped) {
      try { await cropped.release() } catch {}
    }
    throw error instanceof Error ? error : new Error('裁剪取票码失败')
  }
}

const inFlightScans: Map<string, Promise<PickupBox[]>> = new Map<string, Promise<PickupBox[]>>()
const memoryPickupCache: Map<string, PickupBox[]> = new Map<string, PickupBox[]>()

export function peekPickupCodes(directory: string, id: string): PickupBox[] | undefined {
  if (!id) { return [] }
  const photo = archivePath(directory, id)
  try {
    const stat = fileIo.statSync(photo)
    if (!stat.isFile()) { return [] }
    const key = photo + '\n' + stat.size + '\n' + stat.mtime
    return memoryPickupCache.get(key)
  } catch {
    return []
  }
}

async function writePickupCache(cacheFile: string, size: number, mtime: number, codes: PickupBox[]): Promise<void> {
  const temp = cacheFile + '.part'
  let handle: fileIo.File | undefined
  try {
    const items: PickupCacheItem[] = codes.map((item: PickupBox): PickupCacheItem => ({
      l: item.left,
      t: item.top,
      r: item.right,
      b: item.bottom,
      twoD: item.twoD,
      text: item.displayText ?? ''
    }))
    const payload: PickupCachePayload = { size: size, mtime: mtime, codes: items }
    handle = await fileIo.open(temp, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
    await fileIo.write(handle.fd, JSON.stringify(payload))
    await fileIo.close(handle)
    handle = undefined
    await fileIo.rename(temp, cacheFile)
  } catch {
    if (handle) {
      try { await fileIo.close(handle) } catch {}
    }
    await discardFile(temp)
  }
}

async function scanAndCache(photo: string, cache: string, size: number, mtime: number): Promise<PickupBox[]> {
  const bounds = await readImageSize(photo)
  if (!bounds || bounds.width <= 0 || bounds.height <= 0) { return [] }
  const detected = await detectPickupCodes(photo, bounds.width, bounds.height)
  await writePickupCache(cache, size, mtime, detected)
  return detected
}

export async function loadPickupCodes(directory: string, id: string): Promise<PickupBox[]> {
  if (!id) { return [] }
  const photo = archivePath(directory, id)
  let stat: fileIo.Stat
  try {
    stat = await fileIo.stat(photo)
    if (!stat.isFile()) { return [] }
  } catch {
    return []
  }
  const size = stat.size
  const mtime = stat.mtime
  const key = photo + '\n' + size + '\n' + mtime
  const cachedMem = memoryPickupCache.get(key)
  if (cachedMem !== undefined) { return cachedMem }
  const cache = pickupCachePath(directory, id)
  try {
    if (await fileIo.access(cache)) {
      const parsed = JSON.parse(await fileIo.readText(cache)) as PickupCachePayload
      if (parsed.size === size && parsed.mtime === mtime && Array.isArray(parsed.codes)) {
        const boxes = parsed.codes.map((item: PickupCacheItem): PickupBox => ({
          left: item.l,
          top: item.t,
          right: item.r,
          bottom: item.b,
          twoD: item.twoD !== false,
          displayText: item.text && item.text.length > 0 ? item.text : undefined
        }))
        memoryPickupCache.set(key, boxes)
        return boxes
      }
    }
  } catch {
    // 缓存不可读时重新识码。
  }
  const existing = inFlightScans.get(key)
  if (existing) { return existing }
  const work = scanAndCache(photo, cache, size, mtime)
  inFlightScans.set(key, work)
  try {
    const boxes = await work
    memoryPickupCache.set(key, boxes)
    return boxes
  } finally {
    if (inFlightScans.get(key) === work) { inFlightScans.delete(key) }
  }
}

// 仅扫描待看且本机有原图留档的场次，按观影日期由近到远排序。
export async function upcomingPickupFilms(films: Film[], directory: string): Promise<PickupReady[]> {
  const upcoming = films.filter((film: Film): boolean => film.upcoming)
  if (upcoming.length === 0) { return [] }
  upcoming.sort((a: Film, b: Film): number => {
    if (a.record.date !== b.record.date) { return a.record.date < b.record.date ? -1 : 1 }
    return a.ordinal - b.ordinal
  })
  const ready: PickupReady[] = []
  for (const film of upcoming) {
    const codes = await loadPickupCodes(directory, film.record.id)
    if (codes.length > 0) { ready.push({ film: film, codes: codes }) }
  }
  return ready
}

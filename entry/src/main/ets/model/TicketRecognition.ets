import { textRecognition } from '@kit.CoreVisionKit'
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit'
import { image } from '@kit.ImageKit'
import { fileUri } from '@kit.CoreFileKit'
import { discardFile, scanFile } from './TicketPhotos'

export interface TicketBox {
  x: number
  y: number
  width: number
  height: number
  text?: string
}

function bounds(xs: number[], ys: number[]): TicketBox {
  const left = Math.min(...xs)
  const top = Math.min(...ys)
  return { x: left, y: top, width: Math.max(...xs) - left, height: Math.max(...ys) - top }
}

export async function findCodes(pixels: image.PixelMap, cache: string): Promise<TicketBox[]> {
  const path = await scanFile(pixels, cache)
  try {
    const results = await detectBarcode.decode({ uri: fileUri.getUriFromPath(path) },
      { scanTypes: [scanCore.ScanType.ALL], enableMultiMode: true })
    const boxes: TicketBox[] = []
    for (const code of results) {
      const r = code.scanCodeRect
      if (r && r.right > r.left && r.bottom > r.top) {
        boxes.push({ x: r.left, y: r.top, width: r.right - r.left, height: r.bottom - r.top })
      } else if (code.cornerPoints?.length) {
        boxes.push(bounds(code.cornerPoints.map((p: scanBarcode.Point): number => p.x),
          code.cornerPoints.map((p: scanBarcode.Point): number => p.y)))
      } else { throw new Error('无法确定票码位置') }
    }
    return boxes
  } catch {
    throw new Error('未能检测票码')
  } finally { await discardFile(path) }
}

export async function coverCodes(pixels: image.PixelMap, boxes: TicketBox[], black: boolean): Promise<void> {
  const size = (await pixels.getImageInfo()).size
  for (const box of boxes) {
    if (box.width <= 0 || box.height <= 0 || box.x >= size.width || box.y >= size.height ||
      box.x + box.width <= 0 || box.y + box.height <= 0) { throw new Error('票码位置无效') }
    const pad = Math.ceil(Math.max(box.width, box.height) * 0.08)
    const left = Math.max(0, Math.floor(box.x) - pad)
    const top = Math.max(0, Math.floor(box.y) - pad)
    const w = Math.min(size.width, Math.ceil(box.x + box.width) + pad) - left
    const h = Math.min(size.height, Math.ceil(box.y + box.height) + pad) - top
    const patch = new Uint32Array(w * h)
    patch.fill(black ? 0xff000000 : 0xffffffff)
    await pixels.writePixels({ pixels: patch.buffer, offset: 0, stride: w * 4,
      region: { size: { width: w, height: h }, x: left, y: top } })
  }
}

async function recognize(pixels: image.PixelMap): Promise<TicketBox[]> {
  let ready: boolean = false
  try {
    ready = await textRecognition.init()
    if (!ready) { throw new Error('本机文字识别未就绪') }
    const result = await textRecognition.recognizeText({ pixelMap: pixels })
    const lines: TicketBox[] = []
    for (const block of result.blocks) {
      for (const line of block.lines) {
        const box = bounds(line.cornerPoints.map((p: textRecognition.PixelPoint): number => p.x),
          line.cornerPoints.map((p: textRecognition.PixelPoint): number => p.y))
        box.text = line.value
        lines.push(box)
      }
    }
    return lines
  } catch {
    throw new Error('本机文字识别暂不可用')
  } finally {
    if (ready) { await textRecognition.release() }
  }
}

// Core Vision 共用一个识别器，取消后的下一张等待上一张释放。
let recognition: Promise<void> = Promise.resolve()
export function readLines(pixels: image.PixelMap): Promise<TicketBox[]> {
  const job = recognition.then((): Promise<TicketBox[]> => recognize(pixels))
  recognition = job.then((): void => {}).catch((): void => {})
  return job
}

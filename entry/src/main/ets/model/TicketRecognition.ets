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
    const results = await detectBarcodeResults(path)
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

export async function detectBarcodeResults(path: string): Promise<scanBarcode.ScanResult[]> {
  try {
    return await detectBarcode.decode({ uri: fileUri.getUriFromPath(path) },
      { scanTypes: [scanCore.ScanType.ALL], enableMultiMode: true })
  } catch (error) {
    throw error instanceof Error ? error : new Error('未能检测票码')
  }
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

export interface TicketReading {
  aligned: TicketBox[]
  original: string[]
}

function textBoxes(result: textRecognition.TextRecognitionResult): TicketBox[] {
  const lines: TicketBox[] = []
  for (const block of result.blocks) {
    for (const line of block.lines) {
      const text = line.value.trim()
      if (!text || line.cornerPoints.length < 2) { continue }
      const box = bounds(line.cornerPoints.map((p: textRecognition.PixelPoint): number => p.x),
        line.cornerPoints.map((p: textRecognition.PixelPoint): number => p.y))
      box.text = text
      lines.push(box)
    }
  }
  return lines
}

// 取长行上边缘倾角的中位数，避免副券的竖排小字左右整张票的方向。
function textAngle(result: textRecognition.TextRecognitionResult): number {
  const angles: number[] = []
  for (const block of result.blocks) {
    for (const line of block.lines) {
      if (line.value.trim().length < 4 || line.cornerPoints.length < 2) { continue }
      const start = line.cornerPoints[0]
      const end = line.cornerPoints[1]
      angles.push(Math.atan2(end.y - start.y, end.x - start.x) * 180 / Math.PI)
    }
  }
  if (angles.length < 3) { return 0 }
  angles.sort((a: number, b: number): number => a - b)
  return angles[Math.floor(angles.length / 2)]
}

async function recognize(pixels: image.PixelMap): Promise<TicketReading> {
  let ready: boolean = false
  try {
    ready = await textRecognition.init()
    if (!ready) { throw new Error('本机文字识别未就绪') }
    const result = await textRecognition.recognizeText({ pixelMap: pixels })
    const lines = textBoxes(result)
    const angle = textAngle(result)
    if (Math.abs(angle) > 4) {
      let upright: image.PixelMap | undefined
      try {
        // 只转动识别用的副本，上传遮码和原图留档仍用原坐标。
        upright = await pixels.clone()
        await upright.rotate(-angle)
        const aligned = textBoxes(await textRecognition.recognizeText({ pixelMap: upright }))
        if (aligned.length) {
          return { aligned: aligned, original: lines.map((line: TicketBox): string => line.text ?? '') }
        }
      } catch {
        // 重读失败时继续使用原图的文字。
      } finally { await upright?.release() }
    }
    return { aligned: lines, original: [] }
  } catch {
    throw new Error('本机文字识别暂不可用')
  } finally {
    if (ready) { await textRecognition.release() }
  }
}

// Core Vision 共用一个识别器，取消后的下一张等待上一张释放。
let recognition: Promise<void> = Promise.resolve()
export function readLines(pixels: image.PixelMap): Promise<TicketReading> {
  const job = recognition.then((): Promise<TicketReading> => recognize(pixels))
  recognition = job.then((): void => {}).catch((): void => {})
  return job
}

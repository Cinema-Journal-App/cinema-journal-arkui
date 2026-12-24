import { fileIo } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { TicketBox, findCodes } from './TicketRecognition'

// 模拟器不提供 Core Vision 的行识别服务。使用与相册样票对应的行框，保留 Scan Kit 识码和实际遮盖。
export async function ticketLines(cache: string): Promise<TicketBox[]> {
  try { return JSON.parse(await fileIo.readText(cache + '/lines.json')) as TicketBox[] }
  catch { throw new Error('没有样票行框') }
}

export async function ticketCodes(pixels: image.PixelMap, cache: string): Promise<TicketBox[]> {
  let failure: string = ''
  try { failure = await fileIo.readText(cache + '/failure') } catch {}
  if (failure === 'detect') { throw new Error('测试检测失败') }
  if (failure === 'bounds') { return [{ x: 0, y: 0, width: 0, height: 10 }] }
  return findCodes(pixels, cache)
}

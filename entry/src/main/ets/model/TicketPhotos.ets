import { common } from '@kit.AbilityKit'
import { drawing } from '@kit.ArkGraphics2D'
import { util } from '@kit.ArkTS'
import { pasteboard } from '@kit.BasicServicesKit'
import { camera, cameraPicker } from '@kit.CameraKit'
import { fileIo, fileUri } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'

export function archivePath(directory: string, id: string): string {
  return directory + '/TicketPhotos/' + encodeURIComponent(id) + '.jpg'
}

export function pickupCachePath(directory: string, id: string): string {
  return directory + '/TicketPhotos/' + encodeURIComponent(id) + '.codes.json'
}

export async function photoSummary(directory: string): Promise<string> {
  try {
    const root = directory + '/TicketPhotos'
    if (!await fileIo.access(root)) { return '暂无' }
    const names = (await fileIo.listFile(root)).filter((s: string): boolean => s.endsWith('.jpg'))
    if (!names.length) { return '暂无' }
    let bytes: number = 0
    for (const name of names) { bytes += (await fileIo.stat(root + '/' + name)).size }
    const space = bytes >= 1000000 ? (bytes / 1000000).toFixed(1) + ' MB' : Math.ceil(bytes / 1000) + ' KB'
    return names.length + ' 张 · ' + space
  } catch { return '暂时无法读取' }
}

async function jpegFile(pixels: image.PixelMap, path: string, quality: number): Promise<void> {
  try {
    const handle = await fileIo.open(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC)
    const packer = image.createImagePacker()
    try {
      await packer.packToFile(pixels, handle.fd, { format: 'image/jpeg', quality: quality, needsPackProperties: false })
    } finally {
      await fileIo.close(handle)
      await packer.release()
    }
  } catch { throw new Error('图片编码失败') }
}

export function tempPhoto(cache: string): string {
  return cache + '/' + util.generateRandomUUID() + '.jpg'
}

export async function discardFile(path: string): Promise<void> {
  try { await fileIo.unlink(path) } catch {}
}

export async function scanFile(pixels: image.PixelMap, cache: string): Promise<string> {
  const path = tempPhoto(cache)
  try {
    await jpegFile(pixels, path, 98)
    return path
  } catch {
    await discardFile(path)
    throw new Error('无法生成识码图片')
  }
}

export async function fitTicket(pixels: image.PixelMap, limit: number): Promise<void> {
  const bounds = (await pixels.getImageInfo()).size
  const factor = limit / Math.max(bounds.width, bounds.height)
  if (factor < 1) { await pixels.scale(factor, factor) }
}

export async function savePhoto(directory: string, id: string, original?: image.PixelMap): Promise<void> {
  const path = archivePath(directory, id)
  const temp = path + '.part'
  try {
    if (!original) {
      await discardFile(pickupCachePath(directory, id))
      if (await fileIo.access(path)) { await fileIo.unlink(path) }
      return
    }
    const root = directory + '/TicketPhotos'
    if (!await fileIo.access(root)) { await fileIo.mkdir(root) }
    const pixels = await original.clone()
    try {
      await fitTicket(pixels, 2000)
      await jpegFile(pixels, temp, 82)
    } finally { await pixels.release() }
    await fileIo.rename(temp, path)
    await discardFile(pickupCachePath(directory, id))
  } catch {
    await discardFile(temp)
    throw new Error('无法写入票根原图')
  }
}

async function orient(pixels: image.PixelMap, value: string): Promise<void> {
  const labels: string[] = ['top-left', 'top-right', 'bottom-right', 'bottom-left', 'left-top', 'right-top', 'right-bottom', 'left-bottom']
  const mode = Number(value) || labels.indexOf(value.toLowerCase()) + 1
  if (mode === 2 || mode === 5 || mode === 7) { await pixels.flip(true, false) }
  if (mode === 4) { await pixels.flip(false, true) }
  if (mode === 3) { await pixels.rotate(180) }
  if (mode === 6 || mode === 7) { await pixels.rotate(90) }
  if (mode === 5 || mode === 8) { await pixels.rotate(270) }
  new drawing.Canvas(pixels).drawColor(255, 255, 255, 255, drawing.BlendMode.DST_OVER)
}

async function decodeTicket(source: image.ImageSource): Promise<image.PixelMap> {
  try {
    const bounds = (await source.getImageInfo()).size
    const ratio = Math.min(1, 3000 / Math.max(bounds.width, bounds.height))
    let direction: string = ''
    try { direction = await source.getImageProperty(image.PropertyKey.ORIENTATION) } catch {}
    const pixels = await source.createPixelMap({
      desiredSize: { width: Math.max(1, Math.round(bounds.width * ratio)), height: Math.max(1, Math.round(bounds.height * ratio)) },
      editable: true, desiredPixelFormat: image.PixelMapFormat.RGBA_8888
    })
    await orient(pixels, direction)
    return pixels
  } finally { await source.release() }
}

export async function loadTicket(uri: string): Promise<image.PixelMap> {
  try {
    const handle = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY)
    try { return await decodeTicket(image.createImageSource(handle.fd)) }
    finally { await fileIo.close(handle) }
  } catch { throw new Error('无法读取图片') }
}

export async function selectTicket(): Promise<image.PixelMap | undefined> {
  try {
    const picker = new photoAccessHelper.PhotoViewPicker()
    const result = await picker.select({ MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1 })
    return result.photoUris.length ? loadTicket(result.photoUris[0]) : undefined
  } catch { throw new Error('无法打开相册') }
}

export async function captureTicket(host: common.UIAbilityContext): Promise<image.PixelMap | undefined> {
  const path = tempPhoto(host.cacheDir)
  try {
    const handle = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE)
    await fileIo.close(handle)
    const result = await cameraPicker.pick(host, [cameraPicker.PickerMediaType.PHOTO], {
      cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK, saveUri: fileUri.getUriFromPath(path)
    })
    if (result.resultCode !== 0 || !result.resultUri) { return undefined }
    return await loadTicket(result.resultUri)
  } catch {
    throw new Error('暂时无法拍摄，请从相册选择或手动填写。')
  } finally { await discardFile(path) }
}

export async function pasteTicket(): Promise<image.PixelMap> {
  try {
    const data = await pasteboard.getSystemPasteboard().getData()
    const picture = data.getPrimaryPixelMap()
    if (!picture) {
      const uri = data.getPrimaryUri()
      if (!uri) { throw new Error('无图片') }
      return await loadTicket(uri)
    }
    const packer = image.createImagePacker()
    try {
      const content = await packer.packToData(picture, { format: 'image/png', quality: 100 })
      return await decodeTicket(image.createImageSource(content))
    } finally { await packer.release() }
  } catch { throw new Error('剪贴板里没有可读取的图片。') }
}

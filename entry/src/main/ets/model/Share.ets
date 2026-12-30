import { common } from '@kit.AbilityKit'
import { taskpool } from '@kit.ArkTS'
import { uniformTypeDescriptor } from '@kit.ArkData'
import { fileIo, fileUri } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { systemShare } from '@kit.ShareKit'
import { Film, Library, localDay, RecordCustomField, RecordOptions } from './Library'
import { amount, CinemaRank, FilmStatistics, Spend } from './Statistics'
import { coverImage } from './FilmCatalog'
import { ArtPhoto, CardArt, cover, picture, CardLayout, ReportArt, ShareImage } from './ShareArt'

export function annualPosters(library: Library, year: number): string[] {
  const candidates = library.items.filter((f: Film): boolean => f.viewingYear === year)
    .sort((a: Film, b: Film): number => a.record.date === b.record.date ?
      a.record.title.localeCompare(b.record.title) : b.record.date.localeCompare(a.record.date))
  const seen = new Set<string>()
  const paths: string[] = []
  for (const film of candidates) {
    const title = film.record.title.trim()
    if (!title || seen.has(title)) { continue }
    seen.add(title)
    const path = film.poster?.poster
    if (path) { paths.push(path) }
    if (paths.length === 8) { break }
  }
  return paths
}

export async function artwork(dir: string, library: Library, options: RecordOptions, film?: Film,
  stats?: FilmStatistics): Promise<ReportArt> {
  if (!film && !stats) { throw new Error('这场电影已不在片库中') }
  const paths = stats ? annualPosters(library, stats.selectedYear!) : film?.poster?.poster ? [film.poster.poster] : []
  const photos = await Promise.all(paths.map(async (path: string): Promise<string> => {
    let local: string = ''
    const show = (src: string): void => { local = src }
    await coverImage(dir, path, stats ? 342 : 500, show)
    if (!local) { await coverImage(dir, path, stats ? 154 : 342, show) }
    return local
  }))
  const costs = stats ? stats.spending.map((c: Spend): string => amount(c, options)) : []
  return { film: film, stats: stats, costs: costs, today: localDay(), photos: photos.filter((p: string): boolean => !!p) }
}

@Concurrent
async function drawPng(json: string, badges: ArrayBuffer[], variant: CardLayout, dark: boolean, path: string): Promise<number> {
  const content = JSON.parse(json) as ReportArt
  const posters: ArtPhoto[] = []
  const logos: (ArtPhoto | undefined)[] = []
  try {
    for (const uri of content.photos) {
      const photo = await cover(uri)
      if (photo) { posters.push(photo) }
    }
    for (const raw of badges) {
      try {
        logos.push(raw.byteLength ? await picture(image.createImageSource(raw), 100) : undefined)
      } catch { logos.push(undefined) }
    }
    const art = new CardArt(content, dark, posters, logos)
    const pixels = art.render(variant)
    const packer = image.createImagePacker()
    try {
      const file = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC)
      try {
        await packer.packToFile(pixels, file.fd, { format: 'image/png', quality: 100, needsPackProperties: false })
      } finally { await fileIo.close(file) }
      return art.height
    } catch {
      throw new Error('无法编码 PNG')
    } finally {
      await pixels.release()
      await packer.release()
    }
  } finally {
    for (const photo of posters) { await photo.image.release() }
    for (const logo of logos) { if (logo) { await logo.image.release() } }
  }
}

export async function renderPng(host: common.UIAbilityContext, content: ReportArt, variant: CardLayout,
  dark: boolean, fields: RecordCustomField[] = []): Promise<ShareImage> {
  const names = content.stats ? content.stats.topCinemas.slice(0, 3).map((c: CinemaRank): string => c.logo ?? '') :
    [content.film?.print.chainLogo ?? '']
  const badges: ArrayBuffer[] = []
  for (const name of names) {
    let bytes = new ArrayBuffer(0)
    if (name) {
      for (const ext of ['.png', '.svg']) {
        try {
          const resource = await host.resourceManager.getRawFileContent('logos/' + name + ext)
          bytes = resource.buffer as ArrayBuffer
          break
        } catch { continue }
      }
    }
    badges.push(bytes)
  }
  try {
    const dir = host.cacheDir + '/Cards'
    if (!await fileIo.access(dir)) { await fileIo.mkdir(dir, true) }
    const now = Date.now()
    for (const old of await fileIo.listFile(dir)) {
      const created = Number(old.split('-').pop()?.split('.')[0])
      if (created < now - 86400000) { await fileIo.unlink(dir + '/' + old) }
    }
    const path = dir + '/yingjian-' + (content.stats?.selectedYear ?? content.film?.ticketNumber) + '-' + now + '.png'
    const art: ReportArt = {
      film: content.film, stats: content.stats, costs: content.costs, today: content.today, photos: content.photos, fields: fields
    }
    const height = await taskpool.execute(drawPng, JSON.stringify(art), badges, variant, dark, path) as number
    return { path: path, height: height, variant: variant }
  } catch {
    throw new Error('图片生成未完成，请检查可用空间')
  }
}

export async function savePng(host: common.UIAbilityContext, file: ShareImage): Promise<void> {
  try {
    const helper = photoAccessHelper.getPhotoAccessHelper(host)
    try {
      const uri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'png')
      const output = await fileIo.open(uri, fileIo.OpenMode.WRITE_ONLY)
      try { await fileIo.copyFile(file.path, output.fd) }
      finally { await fileIo.close(output) }
    } finally { await helper.release() }
  } catch { throw new Error('保存未完成，请检查相册和可用空间') }
}

export async function sendPng(host: common.UIAbilityContext, file: ShareImage, title: string): Promise<void> {
  const payload = new systemShare.SharedData({
    utd: uniformTypeDescriptor.UniformDataType.PNG, uri: fileUri.getUriFromPath(file.path), title: title
  })
  const sender = new systemShare.ShareController(payload)
  try {
    await sender.show(host, {
      previewMode: systemShare.SharePreviewMode.DETAIL, selectionMode: systemShare.SelectionMode.SINGLE
    })
  } catch { throw new Error('暂时无法打开分享面板') }
}
